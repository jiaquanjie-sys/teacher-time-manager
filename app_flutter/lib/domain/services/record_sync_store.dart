import 'dart:convert';
import 'package:sqlite3/sqlite3.dart';
import 'dart:math';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/services/salary_write_guard.dart';
import 'package:teacher_time_manager/domain/services/sync_progress_guard.dart';
import 'package:teacher_time_manager/domain/services/sync_schema_view.dart';

/// The journal is written by SQLite triggers in the business write transaction.
/// Network work never owns that transaction or replaces the open database.
class RecordSyncStore {
  RecordSyncStore(this.db);
  final Database db;
  static const localPreferences = {
    'llm_settings_json', 'network_clock_offset_ms', 'network_clock_synced_at',
    'holiday_calendar_checked_date', 'holiday_calendar_synced_at',
    'home_sidebar_collapsed',
  };
  Map<String,List<String>> keys = {};
  final Set<String> _freshPending = {};
  final Set<String> _frozenPending = {};
  /// Columns captured per synced table: what the server declared, or the
  /// oldest schema when it declared nothing. A server is never sent a table or
  /// column it would reject, and rebuilt triggers stay safe for older clients.
  Map<String,List<String>> columns = {};
  static void saveResource(Database db,String content) {
    final bytes=utf8.encode(content);
    final envelope=jsonEncode({'base64':base64Encode(bytes),'sha256':sha256.convert(bytes).toString()});
    db.execute('INSERT INTO sync_resources VALUES(?,?) ON CONFLICT(name) DO UPDATE SET content=excluded.content',['lesson-feedback-curriculum.json',envelope]);
  }
  static String? readResource(Database db) {
    if(db.select("SELECT 1 FROM sqlite_master WHERE name='sync_resources'").isEmpty) return null;
    final rows=db.select("SELECT content FROM sync_resources WHERE name='lesson-feedback-curriculum.json'");
    if(rows.isEmpty) return null;
    final file=jsonDecode(rows.first['content'] as String) as Map;
    return utf8.decode(base64Decode(file['base64'] as String));
  }
  void materializeResource(String directory) {
    final file=File('$directory/lesson-feedback-curriculum.json');
    final content=readResource(db);
    if(content!=null) {
      if(!file.existsSync()||file.readAsStringSync()!=content) {
        final temp=File('${file.path}.sync-tmp');
        temp.writeAsStringSync(content,flush:true);temp.renameSync(file.path);
      }
    } else if(db.select("SELECT 1 FROM sync_base WHERE table_name='sync_resources' AND payload IS NULL").isNotEmpty && file.existsSync()) {
      file.deleteSync();
    }
  }
  void seedResource(String directory) {
    final file=File('$directory/lesson-feedback-curriculum.json');
    if(file.existsSync() && db.select('SELECT 1 FROM sync_resources').isEmpty && generation==null) {
      db.execute('UPDATE sync_meta SET capture=0 WHERE id=1');
      try {saveResource(db,file.readAsStringSync());}
      finally {db.execute('UPDATE sync_meta SET capture=1 WHERE id=1');}
    }
  }
  void install(Map<String,dynamic> keyMap,{Map<String,dynamic>? serverColumns}) {
    final oldest=SyncSchemaView(null);
    final declared=serverColumns?.map((k,v)=>MapEntry(k,Set<String>.from(v as List)));
    keys = {};
    columns = {};
    db.execute('''
      CREATE TABLE IF NOT EXISTS sync_meta(id INTEGER PRIMARY KEY CHECK(id=1),generation TEXT,cursor INTEGER NOT NULL DEFAULT 0,capture INTEGER NOT NULL DEFAULT 1);
      INSERT OR IGNORE INTO sync_meta(id) VALUES(1);
      CREATE TABLE IF NOT EXISTS sync_base(table_name TEXT NOT NULL,record_key TEXT NOT NULL,version INTEGER NOT NULL,payload TEXT,PRIMARY KEY(table_name,record_key));
      CREATE TABLE IF NOT EXISTS sync_journal(seq INTEGER PRIMARY KEY AUTOINCREMENT,table_name TEXT NOT NULL,record_key TEXT NOT NULL,payload TEXT,batch_id TEXT);
      CREATE TABLE IF NOT EXISTS sync_pending(id TEXT PRIMARY KEY,body TEXT NOT NULL,max_seq INTEGER NOT NULL,blocked INTEGER NOT NULL DEFAULT 0);
      CREATE TABLE IF NOT EXISTS sync_conflicts(table_name TEXT NOT NULL,record_key TEXT NOT NULL,version INTEGER NOT NULL,payload TEXT,PRIMARY KEY(table_name,record_key));
      CREATE TABLE IF NOT EXISTS editing_drafts(editor_key TEXT PRIMARY KEY,payload TEXT NOT NULL,updated INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS sync_resources(name TEXT PRIMARY KEY,content TEXT NOT NULL);
    ''');
    SyncProgressGuard(db).install();
    if (!db.select('PRAGMA table_info(sync_meta)').any((row) => row['name'] == 'writer_id')) {
      db.execute('ALTER TABLE sync_meta ADD COLUMN writer_id TEXT');
    }
    if (!db.select('PRAGMA table_info(sync_meta)').any((row) => row['name'] == 'payroll_primary')) {
      db.execute('ALTER TABLE sync_meta ADD COLUMN payroll_primary INTEGER NOT NULL DEFAULT 0');
    }
    if (!db.select('PRAGMA table_info(sync_journal)').any((row) => row['name'] == 'edited_at')) {
      db.execute('ALTER TABLE sync_journal ADD COLUMN edited_at INTEGER');
    }
    if (!db.select('PRAGMA table_info(sync_pending)').any((row) => row['name'] == 'operation_kind')) {
      db.execute('ALTER TABLE sync_pending ADD COLUMN operation_kind TEXT');
    }
    if (!db.select('PRAGMA table_info(sync_pending)').any((row) => row['name'] == 'route')) {
      db.execute('ALTER TABLE sync_pending ADD COLUMN route TEXT');
    }
    if (!db.select('PRAGMA table_info(sync_journal)').any((row) => row['name'] == 'transaction_group_id')) {
      db.execute('ALTER TABLE sync_journal ADD COLUMN transaction_group_id TEXT');
    }
    db.execute('''
      CREATE TABLE IF NOT EXISTS sync_group_holds(
        group_id TEXT PRIMARY KEY,
        reason TEXT NOT NULL
      )
    ''');
    // The row JSON is frozen into each trigger, so a trigger built before a
    // column was added would never capture it. SQLite stores trigger text
    // without IF NOT EXISTS, so identical text means the column set is current.
    atomic(() {
      for (final entry in keyMap.entries) {
        final table=entry.key;
        if (!RegExp(r'^[a-z_]+$').hasMatch(table)) throw StateError('Invalid table');
        if (declared==null ? !oldest.knowsTable(table) : !declared.containsKey(table)) continue;
        final pk=List<String>.from(entry.value as List);
        final local=db.select('PRAGMA table_info("$table")').map((r)=>r['name'] as String).toList();
        final captured=local.where((c)=>(table!='user_preferences'||!localPreferences.contains(c))
          && (declared==null ? oldest.knowsColumn(table,c) : declared[table]!.contains(c))).toList();
        if (captured.isEmpty || !pk.every(captured.contains)) throw StateError('Unsupported schema');
        keys[table]=pk;
        columns[table]=captured;
        String key(String ref)=>'json_array(${pk.map((c)=>'$ref."$c"').join(',')})';
        String row(String ref)=>'json_object(${captured.map((c)=>"'$c', $ref.\"$c\"").join(',')})';
        for (final event in ['INSERT','UPDATE','DELETE']) {
          final ref=event=='DELETE'?'OLD':'NEW';
          final name='sync_${table}_${event.toLowerCase()}';
          final condition=event=='UPDATE'?' AND ${row('OLD')} IS NOT ${row('NEW')}':'';
          final sql='''CREATE TRIGGER $name
          AFTER $event ON "$table" WHEN (SELECT capture FROM sync_meta WHERE id=1)=1 $condition
          BEGIN
            SELECT CASE WHEN EXISTS(SELECT 1 FROM sync_conflicts WHERE table_name='$table' AND record_key=${key(ref)})
              THEN RAISE(ABORT,'此记录存在同步冲突，请先选择保留版本') END;
            INSERT INTO sync_journal(table_name,record_key,payload,edited_at,transaction_group_id) VALUES('$table',${key(ref)},${event=='DELETE'?'NULL':row(ref)},CAST(strftime('%s','now') AS INTEGER)*1000,${_groupSql(table, ref, captured, key(ref), event: event)});
          END''';
          final existing=db.select("SELECT sql FROM sqlite_master WHERE type='trigger' AND name=?",[name]);
          if (existing.isNotEmpty && existing.first['sql']==sql) continue;
          db.execute('DROP TRIGGER IF EXISTS $name');
          db.execute(sql);
        }
      }
      // A table this server does not sync must stop queueing rows it rejects.
      for (final trigger in db.select("SELECT name,tbl_name FROM sqlite_master WHERE type='trigger'")) {
        final table=trigger['tbl_name'] as String, name=trigger['name'] as String;
        if (!keys.containsKey(table) && ['insert','update','delete'].any((e)=>name=='sync_${table}_$e')) {
          db.execute('DROP TRIGGER "$name"');
        }
      }
    });
  }
  String? get generation => db.select('SELECT generation FROM sync_meta WHERE id=1').first['generation'] as String?;
  int get cursor => db.select('SELECT cursor FROM sync_meta WHERE id=1').first['cursor'] as int;
  String get writerId => _writerId();
  bool get payrollPrimary {
    final rows = db.select('SELECT payroll_primary FROM sync_meta WHERE id=1');
    return rows.isNotEmpty && rows.first['payroll_primary'] == 1;
  }
  void setPayrollPrimary(bool value) {
    db.execute('UPDATE sync_meta SET payroll_primary=? WHERE id=1', [value ? 1 : 0]);
    if (value) {
      db.execute("DELETE FROM sync_group_holds WHERE reason='waiting_primary'");
      if (pauseReason == 'waiting_primary') reevaluateBlocked();
    }
  }
  int get pendingCount => db.select('SELECT count(*) n FROM sync_journal').first['n'] as int;
  List<Map<String,dynamic>> get conflicts => db.select('SELECT * FROM sync_conflicts').map((r)=>Map<String,dynamic>.from(r)).toList();
  SyncProgressGuard get progress => SyncProgressGuard(db);
  bool get uploadPaused => progress.paused;
  String? get pauseReason => progress.reason;
  static const _payrollTables = {
    'salary_ledger_entries',
    'salary_period_records',
    'salary_obligations',
    'salary_obligation_events',
    'salary_adjustment_suggestions',
  };

  String _groupSql(
      String table, String ref, List<String> captured, String keyExpr,
      {String event = 'INSERT'}) {
    if (table == 'tutoring_sessions') {
      if (captured.contains('linked_schedule_id')) {
        if (event == 'UPDATE') {
          return "CASE WHEN $ref.\"linked_schedule_id\" IS NOT NULL AND TRIM($ref.\"linked_schedule_id\")<>'' THEN 'schedule:' || $ref.\"linked_schedule_id\" WHEN OLD.\"linked_schedule_id\" IS NOT NULL AND TRIM(OLD.\"linked_schedule_id\")<>'' THEN 'schedule:' || OLD.\"linked_schedule_id\" ELSE 'session:' || $ref.\"id\" END";
        }
        return "CASE WHEN $ref.\"linked_schedule_id\" IS NOT NULL AND TRIM($ref.\"linked_schedule_id\")<>'' THEN 'schedule:' || $ref.\"linked_schedule_id\" ELSE 'session:' || $ref.\"id\" END";
      }
      return "'session:' || $ref.\"id\"";
    }
    if (captured.contains('session_id')) {
      return "CASE WHEN $ref.\"session_id\" IS NOT NULL AND TRIM($ref.\"session_id\")<>'' THEN 'session:' || $ref.\"session_id\" ELSE '$table:' || $keyExpr END";
    }
    if (captured.contains('source_session_id')) {
      return "CASE WHEN $ref.\"source_session_id\" IS NOT NULL AND TRIM($ref.\"source_session_id\")<>'' THEN 'session:' || $ref.\"source_session_id\" ELSE '$table:' || $keyExpr END";
    }
    if (table == 'salary_ledger_entries' &&
        captured.contains('source_type') &&
        captured.contains('source_id')) {
      return "CASE WHEN $ref.\"source_type\"='session' THEN 'session:' || $ref.\"source_id\" ELSE 'payroll' END";
    }
    if (table == 'tutoring_schedules') return "'schedule:' || $ref.\"id\"";
    if (table == 'tutoring_schedule_dates' && captured.contains('schedule_id')) {
      return "'schedule:' || $ref.\"schedule_id\"";
    }
    if (_payrollTables.contains(table)) {
      return "'payroll'";
    }
    return "'$table:' || $keyExpr";
  }

  String groupIdFor(String table, String key, String? payload) {
    Map<String, dynamic>? row;
    if (payload != null) {
      final decoded = jsonDecode(payload);
      if (decoded is Map) row = Map<String, dynamic>.from(decoded);
    }
    final id = (jsonDecode(key) as List).first;
    if (table == 'tutoring_sessions') {
      final linked = row?['linked_schedule_id'];
      if (linked is String && linked.trim().isNotEmpty) return 'schedule:$linked';
      return 'session:$id';
    }
    final sessionId = row?['session_id'] ?? row?['source_session_id'];
    if (sessionId is String && sessionId.trim().isNotEmpty) {
      return 'session:$sessionId';
    }
    if (table == 'salary_ledger_entries' && row?['source_type'] == 'session') {
      return 'session:${row?['source_id']}';
    }
    if (table == 'tutoring_schedules') return 'schedule:$id';
    final scheduleId = row?['schedule_id'];
    if (table == 'tutoring_schedule_dates' &&
        scheduleId is String &&
        scheduleId.isNotEmpty) {
      return 'schedule:$scheduleId';
    }
    if (_payrollTables.contains(table)) {
      return 'payroll';
    }
    return '$table:$key';
  }

  void _insertJournal(String table, String key, String? payload,
      {int? editedAt, String? groupId}) {
    db.execute(
        'INSERT INTO sync_journal(table_name,record_key,payload,edited_at,transaction_group_id) VALUES(?,?,?,?,?)',
        [
          table,
          key,
          payload,
          editedAt,
          groupId ?? groupIdFor(table, key, payload)
        ]);
  }

  bool get _legacyQueue => db
      .select(
          "SELECT 1 FROM sync_journal WHERE batch_id IS NULL AND (transaction_group_id IS NULL OR transaction_group_id='') LIMIT 1")
      .isNotEmpty;

  bool _groupHeld(String group) => db
      .select('SELECT 1 FROM sync_group_holds WHERE group_id=?', [group])
      .isNotEmpty;

  bool _groupHasConflict(String group) => db.select('''
        SELECT 1 FROM sync_conflicts c
        JOIN sync_journal j ON j.table_name=c.table_name AND j.record_key=c.record_key
        WHERE j.transaction_group_id=? LIMIT 1
      ''', [group]).isNotEmpty ||
      db.select('''
        SELECT 1 FROM sync_conflicts c
        WHERE (? = c.table_name || ':' || c.record_key) LIMIT 1
      ''', [group]).isNotEmpty;

  bool _payrollGroup(String group) {
    if (group == 'payroll') return true;
    final names = _payrollTables.map((name) => "'$name'").join(',');
    return db.select(
        'SELECT 1 FROM sync_journal WHERE transaction_group_id=? AND table_name IN ($names) LIMIT 1',
        [group]).isNotEmpty;
  }

  bool _groupHasBusinessRows(String group) {
    final names = _payrollTables.map((name) => "'$name'").join(',');
    return db.select(
        'SELECT 1 FROM sync_journal WHERE batch_id IS NULL AND transaction_group_id=? AND table_name NOT IN ($names) LIMIT 1',
        [group]).isNotEmpty;
  }

  bool _skipPayrollUpload(String table) =>
      !payrollPrimary && _payrollTables.contains(table);

  bool _groupUploadable(String group) {
    if (_groupHeld(group) || _groupHasConflict(group)) return false;
    if (!payrollPrimary &&
        _payrollGroup(group) &&
        !_groupHasBusinessRows(group)) {
      return false;
    }
    return true;
  }

  void holdGroup(String group, String reason) {
    db.execute(
        'INSERT INTO sync_group_holds(group_id,reason) VALUES(?,?) ON CONFLICT(group_id) DO UPDATE SET reason=excluded.reason',
        [group, reason]);
  }

  void holdRecord(String table, String key, String reason) {
    final rows = db.select(
        'SELECT payload, transaction_group_id FROM sync_journal WHERE table_name=? AND record_key=? ORDER BY seq DESC LIMIT 1',
        [table, key]);
    final group = rows.isEmpty
        ? groupIdFor(table, key, null)
        : (rows.first['transaction_group_id'] as String?) ??
            groupIdFor(table, key, rows.first['payload'] as String?);
    holdGroup(group, reason);
  }

  bool get hasUploadableWork {
    for (final pending
        in db.select('SELECT body FROM sync_pending WHERE blocked=0')) {
      final body =
          Map<String, dynamic>.from(jsonDecode(pending['body'] as String) as Map);
      final records = body['records'] as List? ?? const [];
      if (records.isEmpty) return true;
      final uploadable = records.every((raw) {
        final record = Map<String, dynamic>.from(raw as Map);
        final group = groupIdFor(record['table'] as String, record['key'] as String,
            record['row'] == null ? null : jsonEncode(record['row']));
        return _legacyQueue || _groupUploadable(group);
      });
      if (uploadable) return true;
    }
    if (_legacyQueue) {
      return db.select('''
        SELECT 1 FROM sync_journal j
        WHERE j.batch_id IS NULL
        AND NOT EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.table_name=j.table_name AND c.record_key=j.record_key)
        LIMIT 1
      ''').isNotEmpty;
    }
    for (final row in db.select(
        "SELECT DISTINCT transaction_group_id g FROM sync_journal WHERE batch_id IS NULL AND transaction_group_id IS NOT NULL")) {
      if (_groupUploadable(row['g'] as String)) return true;
    }
    return false;
  }
  String? _sendingId;

  String blockedKeys() {
    final keys = <String>{
      for (final row in db.select(
          'SELECT table_name, record_key FROM sync_journal'))
        '${row['table_name']}:${row['record_key']}',
      for (final row in conflicts) '${row['table_name']}:${row['record_key']}',
    }.toList()
      ..sort();
    return jsonEncode(keys);
  }

  String progressFingerprint() {
    final records = <String>[];
    final values = <String>[];
    final versions = <String>[];
    final types = <String>[];
    for (final row in db.select(
        'SELECT table_name, record_key, payload FROM sync_journal ORDER BY table_name, record_key, seq')) {
      records.add('${row['table_name']}:${row['record_key']}');
      values.add('${row['payload']}');
    }
    for (final row in conflicts) {
      types.add('${row['table_name']}:${row['record_key']}:${row['version']}');
      versions.add('${row['version']}');
    }
    if (pauseReason != null) types.add(pauseReason!);
    return progress.fingerprint(
      recordIds: records,
      businessValues: values,
      remoteVersions: versions,
      conflictTypes: types,
    );
  }

  bool _blockedRecordsChanged() {
    final stored = progress.state['blocked_keys'] as String?;
    if (stored == null || stored.isEmpty) return false;
    final blocked = {
      for (final key in jsonDecode(stored) as List) key as String,
    };
    final currentKeys = {
      for (final key in jsonDecode(blockedKeys()) as List) key as String,
    };
    return blocked.any((key) => !currentKeys.contains(key));
  }

  bool noteSyncAttempt({required bool progressed}) => progress.noteAttempt(
        fingerprint: progressFingerprint(),
        progressed: progressed,
        generation: generation,
        reason: pauseReason,
        blockedKeys: blockedKeys(),
      );

  void pauseUpload(String reason) {
    progress.pause(reason,
        generation: generation, blockedKeys: blockedKeys());
  }

  void resumeUpload({bool userResolved = false}) {
    progress.resumeIfProgress(
      fingerprint: progressFingerprint(),
      userResolved: userResolved,
      relevant: userResolved || _blockedRecordsChanged(),
    );
  }

  void reevaluateBlocked() {
    if (progress.paused) resumeUpload();
  }

  void retirePauseAfterGenerationReplace() => progress.retirePause();

  bool beginSend(String operationId) {
    if (_sendingId != null) return false;
    _sendingId = operationId;
    return true;
  }

  void endSend(String operationId) {
    if (_sendingId == operationId) _sendingId = null;
  }

  /// Applying server-confirmed records may rewrite guarded salary history.
  T atomic<T>(T Function() action) {
    db.execute('SAVEPOINT record_sync');
    db.execute('PRAGMA defer_foreign_keys=ON');
    try { final result=SalaryWriteGuard.maintenance(db,action); db.execute('RELEASE record_sync'); return result; }
    catch (_) {db.execute('ROLLBACK TO record_sync');db.execute('RELEASE record_sync');rethrow;}
  }
  void initialize(Map<String,dynamic> bootstrap) => atomic(() {
    if (generation!=null && generation!=bootstrap['generation']) throw StateError('同步代次变化，已保留本机资料');
    db.execute('UPDATE sync_meta SET generation=?,cursor=?,capture=0 WHERE id=1',[bootstrap['generation'],bootstrap['cursor']]);
    for (final raw in bootstrap['records'] as List) {
      final item=Map<String,dynamic>.from(raw as Map);
      _base(item);
    }
    db.execute('UPDATE sync_meta SET capture=1 WHERE id=1');
  });
  String _key(String table,Map row)=>jsonEncode(keys[table]!.map((k)=>row[k]).toList());
  dynamic _canonical(dynamic v) => v is Map
      ? {for(final k in (v.keys.map((k)=>k.toString()).toList()..sort())) k:_canonical(v[k])}
      : v is List?v.map(_canonical).toList():v;
  bool _same(dynamic a,dynamic b)=>jsonEncode(_canonical(a))==jsonEncode(_canonical(b));
  String _cell(Map row,String column) {
    if(!row.containsKey(column)) return '';
    final v=row[column];
    // SQLite REAL 2.0 and server JSON 2 are the same stored value.
    return jsonEncode(_canonical(v is double && v.isFinite && v==v.roundToDouble()?v.toInt():v));
  }
  /// Three-way field merge. Null when either side deleted the record or both
  /// sides changed the same field differently; those go to the user.
  static const _sessionTimeGroup = ['scheduled_at','actual_start','actual_end'];
  static const _scheduleStartEndGroup = ['start','end'];
  static const _scheduleStartTimeGroup = ['start_time','end_time'];
  List<List<String>> _fieldGroups(String table) {
    if (table == 'tutoring_sessions') return const [_sessionTimeGroup];
    if (table == 'schedule_entries' || table == 'tutoring_schedules') {
      return const [_scheduleStartEndGroup, _scheduleStartTimeGroup];
    }
    return const [];
  }
  bool _groupChanged(List<String> group, Map base, Map side) {
    for (final column in group) {
      if (_cell(base, column) != _cell(side, column)) return true;
    }
    return false;
  }
  bool _groupDiffers(List<String> group, Map local, Map remote) {
    for (final column in group) {
      if (_cell(local, column) != _cell(remote, column)) return true;
    }
    return false;
  }
  bool _groupGuardRejects(String table, Map base, Map local, Map remote) {
    for (final group in _fieldGroups(table)) {
      if (_groupChanged(group, base, local) &&
          _groupChanged(group, base, remote) &&
          _groupDiffers(group, local, remote)) {
        return true;
      }
    }
    return false;
  }
  Map<String,dynamic>? _merge(Map? base,Map? local,Map? remote,{String table=''}) {
    if(base==null||local==null||remote==null) return null;
    if (_groupGuardRejects(table, base, local, remote)) return null;
    final merged=<String,dynamic>{};
    for(final column in {...base.keys,...local.keys,...remote.keys}.map((k)=>'$k')) {
      final b=_cell(base,column),l=_cell(local,column),r=_cell(remote,column);
      final source=l==b?remote:(r==b||r==l)?local:null;
      if(source==null) return null;
      if(source.containsKey(column)) merged[column]=source[column];
    }
    return merged;
  }
  Map<String,dynamic>? _baseRow(String table,String key) {
    final rows=db.select('SELECT payload FROM sync_base WHERE table_name=? AND record_key=?',[table,key]);
    if(rows.isEmpty||rows.first['payload']==null) return null;
    return Map<String,dynamic>.from(jsonDecode(rows.first['payload'] as String) as Map);
  }
  /// The record as the server sees it: only the captured columns, unless
  /// [all] asks for every local column.
  Map<String,dynamic>? localRow(String table,String key,{bool all=false}) {
    final pk=keys[table]!;
    final rows=db.select('SELECT * FROM "$table" WHERE ${pk.map((c)=>'"$c"=?').join(' AND ')}',List<Object?>.from(jsonDecode(key) as List));
    if(rows.isEmpty) return null;
    final row=Map<String,dynamic>.from(rows.first)..removeWhere((k,v)=>table=='user_preferences'&&localPreferences.contains(k));
    return all?row:{for(final c in columns[table]!) if(row.containsKey(c)) c:row[c]};
  }
  void reconcileBootstrap(Map<String,dynamic> bootstrap,{required bool localClean}) => atomic(() {
    if(generation!=null) throw StateError('Already initialized');
    db.execute('UPDATE sync_meta SET capture=0 WHERE id=1');
    final remote={for(final raw in bootstrap['records'] as List) '${raw['table']}:${raw['key']}':Map<String,dynamic>.from(raw as Map)};
    final baselineTables=(bootstrap['basePack'] as Map?)?['tables'] as Map?;
    final saveBase=db.prepare('INSERT INTO sync_base VALUES(?,?,?,?) '
      'ON CONFLICT(table_name,record_key) DO UPDATE SET version=excluded.version,payload=excluded.payload '
      'WHERE excluded.version>=sync_base.version');
    try {
      for(final table in keys.keys) {
        final baseline=<String,dynamic>{for(final raw in baselineTables?[table] as List? ?? []) _key(table,raw as Map):
          Map<String,dynamic>.from(raw)..removeWhere((k,v)=>table=='user_preferences'&&localPreferences.contains(k))};
        if(table=='sync_resources') {
          final file=(bootstrap['basePack'] as Map?)?['files']?['lesson-feedback-curriculum.json'];
          if(file!=null) baseline['["lesson-feedback-curriculum.json"]']={'name':'lesson-feedback-curriculum.json','content':jsonEncode(file)};
        }
        // Reuse the table scan instead of preparing a SELECT for every record.
        final localRows={for(final r in db.select('SELECT * FROM "$table"'))
          _key(table,r):_captured(table,r)};
        final allKeys={...localRows.keys,...remote.values.where((r)=>r['table']==table).map((r)=>r['key'] as String)};
        for(final key in allKeys) {
          final item=remote['$table:$key']??{'table':table,'key':key,'version':0,'row':null};
          final local=localRows[key], row=item['row'];
          saveBase.execute([table,key,item['version'],row==null?null:jsonEncode(row)]);
          if(_same(local,row)) continue;
          if(localClean || (baselineTables!=null && _same(local,baseline[key]))) {
            _write(item);
          } else {
            final merged=baselineTables==null?null:_merge(baseline[key] as Map?,local,row as Map?,table:table);
            if(merged!=null && !_same(local,merged)) _write({'table':table,'key':key,'row':merged});
            final pending=merged??local;
            _insertJournal(table, key, pending == null ? null : jsonEncode(pending));
            if(merged==null && (baselineTables==null || !_same(row,baseline[key]))) {
              db.execute('INSERT OR REPLACE INTO sync_conflicts VALUES(?,?,?,?)',[table,key,item['version'],row==null?null:jsonEncode(row)]);
            }
          }
        }
      }
    } finally {
      saveBase.dispose();
    }
    db.execute('UPDATE sync_meta SET generation=?,cursor=?,capture=1 WHERE id=1',[bootstrap['generation'],bootstrap['cursor']]);
    final pausedGeneration = progress.state['generation'] as String?;
    if (progress.paused &&
        pausedGeneration != null &&
        pausedGeneration != bootstrap['generation']) {
      retirePauseAfterGenerationReplace();
    }
  });
  bool _accepted(String table,Map? row)=>keys.containsKey(table) && (row==null || row.keys.every(columns[table]!.contains));
  Map<String,dynamic> _captured(String table,Map row)=>{for(final c in columns[table]!) if(row.containsKey(c)) c:row[c]};
  bool get hasOpenBatch =>
      db.select('SELECT 1 FROM sync_pending WHERE blocked=0 LIMIT 1').isNotEmpty;

  /// Seals one unsent record into its own operation so a lesson can be confirmed
  /// without uploading every other pending edit.
  Map<String,dynamic>? sealRecord(String table, String recordKey) => atomic(() {
    if (!keys.containsKey(table)) return null;
    final rows = db.select(
        'SELECT * FROM sync_journal WHERE table_name=? AND record_key=? AND batch_id IS NULL ORDER BY seq',
        [table, recordKey]);
    if (rows.isEmpty) return null;
    final latest = rows.last;
    if (_matchesBase(table, recordKey, latest['payload'] as String?)) {
      db.execute(
          'DELETE FROM sync_journal WHERE batch_id IS NULL AND table_name=? AND record_key=?',
          [table, recordKey]);
      return null;
    }
    final random = Random.secure();
    final id = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    final body = <String, dynamic>{
      'generation': generation,
      'operationId': id,
      'records': [_pushRecord(latest)],
    };
    final maxSeq = latest['seq'] as int;
    final completedLesson = table == 'tutoring_sessions' &&
        latest['payload'] != null &&
        (jsonDecode(latest['payload'] as String) as Map)['status'] == 'completed';
    db.execute(
        'INSERT INTO sync_pending(id,body,max_seq,operation_kind,route) VALUES(?,?,?,?,?)',
        [
          id,
          jsonEncode(body),
          maxSeq,
          completedLesson ? 'lesson' : 'sync',
          completedLesson ? '/v2/lessons/complete' : '/v2/sync/push'
        ]);
    _freshPending.add(id);
    db.execute(
        'UPDATE sync_journal SET batch_id=? WHERE batch_id IS NULL AND table_name=? AND record_key=? AND seq<=?',
        [id, table, recordKey, maxSeq]);
    return body;
  });

  Map<String,dynamic>? prepare({bool includeHeld = false}) => atomic(() {
    Map<String,dynamic>? ready;
    for(final pending in db.select('SELECT id,body FROM sync_pending WHERE blocked=0 ORDER BY max_seq')) {
      final body=Map<String,dynamic>.from(jsonDecode(pending['body'] as String) as Map);
      if((body['records'] as List).every((r)=>_accepted(r['table'] as String,r['row'] as Map?))) {
        final held = (body['records'] as List).any((raw) {
          final record = Map<String, dynamic>.from(raw as Map);
          final group = groupIdFor(record['table'] as String, record['key'] as String,
              record['row'] == null ? null : jsonEncode(record['row']));
          return !_legacyQueue && !_groupUploadable(group);
        });
        if (held && !includeHeld) continue;
        ready??=body;
        continue;
      }
      // Grouped under a wider schema than this server accepts, so it was never
      // committed here; its rows are regrouped with only accepted columns.
      db.execute('UPDATE sync_journal SET batch_id=NULL WHERE batch_id=?',[pending['id']]);
      db.execute('DELETE FROM sync_pending WHERE id=?',[pending['id']]);
    }
    if(ready!=null) return ready;
    // One immutable group includes all committed changes visible at this point.
    // Never cut a salary/course transaction at an arbitrary row limit.
    final rows=<dynamic>[];
    String? selectedGroup;
    if (!_legacyQueue) {
      for (final row in db.select(
          "SELECT transaction_group_id g, MIN(seq) first_seq FROM sync_journal WHERE batch_id IS NULL AND transaction_group_id IS NOT NULL GROUP BY transaction_group_id ORDER BY first_seq")) {
        final group = row['g'] as String;
        if (_groupUploadable(group)) {
          selectedGroup = group;
          break;
        }
      }
      if (selectedGroup == null) return null;
    }
    for(final row in db.select('''SELECT j.* FROM sync_journal j JOIN
      (SELECT table_name,record_key,max(seq) last_seq FROM sync_journal WHERE batch_id IS NULL GROUP BY table_name,record_key) x ON j.seq=x.last_seq
      WHERE NOT EXISTS(SELECT 1 FROM sync_journal older WHERE older.table_name=j.table_name AND older.record_key=j.record_key AND older.batch_id IS NOT NULL)
      AND NOT EXISTS(SELECT 1 FROM sync_conflicts c WHERE c.table_name=j.table_name AND c.record_key=j.record_key) ORDER BY j.seq''')) {
      if(!keys.containsKey(row['table_name'])) continue;
      if (selectedGroup != null && row['transaction_group_id'] != selectedGroup) {
        continue;
      }
      if (_skipPayrollUpload(row['table_name'] as String)) {
        continue;
      }
      // A replace import journals every row even when the value matches the
      // cloud baseline. Those entries must not be uploaded again.
      if(_matchesBase(row['table_name'] as String,row['record_key'] as String,row['payload'] as String?)) {
        db.execute('DELETE FROM sync_journal WHERE batch_id IS NULL AND table_name=? AND record_key=?',
          [row['table_name'],row['record_key']]);
        continue;
      }
      rows.add(row);
    }
    if(rows.isEmpty) return null;
    const maxRecords = 10000;
    const maxBytes = 20 * 1024 * 1024;
    int encodedBytes(List<dynamic> batch) => utf8
        .encode(jsonEncode([for (final row in batch) _pushRecord(row)]))
        .length;
    if (rows.length > maxRecords || encodedBytes(rows) > maxBytes) {
      if (_legacyQueue) {
        pauseUpload('batch_too_large');
        return null;
      }
      if (selectedGroup != null) holdGroup(selectedGroup, 'batch_too_large');
      return null;
    }
    final maxSeq=rows.last['seq'] as int;
    final random=Random.secure();
    final id=List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
    final body=<String,dynamic>{'generation':generation,'operationId':id,'records':[
      for(final row in rows) _pushRecord(row),
    ]};
    db.execute('INSERT INTO sync_pending(id,body,max_seq,operation_kind,route) VALUES(?,?,?,?,?)',[body['operationId'],jsonEncode(body),maxSeq,'sync','/v2/sync/push']);
    _freshPending.add(id);
    for(final row in rows) {
      db.execute('UPDATE sync_journal SET batch_id=? WHERE batch_id IS NULL AND seq<=? AND table_name=? AND record_key=?',
        [id,maxSeq,row['table_name'],row['record_key']]);
    }
    return body;
  });
  /// Freeze cleanup into a newly prepared pending body before the first send.
  /// Already frozen bodies, and older pending rows whose first send cannot be
  /// confirmed, are returned unchanged.
  Map<String, dynamic> freezeDispatch(
      Map<String, dynamic> operation, Map<String, dynamic>? cleanup) {
    final id = operation['operationId'] as String?;
    if (id == null) return operation;
    final pending = db.select('SELECT body FROM sync_pending WHERE id=?', [id]);
    if (pending.isEmpty) return operation;
    final stored =
        Map<String, dynamic>.from(jsonDecode(pending.first['body'] as String) as Map);
    if (stored.containsKey('cleanup')) return stored;
    if (!_freshPending.contains(id) || _frozenPending.contains(id)) {
      return stored;
    }
    if (cleanup != null &&
        ['removed', 'detached'].any((key) =>
            cleanup[key] is Map && (cleanup[key] as Map).isNotEmpty)) {
      stored['cleanup'] = {
        for (final entry in cleanup.entries)
          entry.key: entry.value is Map
              ? Map<String, dynamic>.from(entry.value as Map)
              : entry.value
      };
      db.execute(
          'UPDATE sync_pending SET body=? WHERE id=?', [jsonEncode(stored), id]);
    }
    _frozenPending.add(id);
    return stored;
  }
  String operationRoute(String operationId) {
    final rows = db.select('SELECT route FROM sync_pending WHERE id=?', [operationId]);
    final route = rows.isEmpty ? null : rows.first['route'] as String?;
    return (route == null || route.isEmpty) ? '/v2/sync/push' : route;
  }
  Map<String, dynamic> dispatchPayload(Map<String, dynamic> operation) {
    final id = operation['operationId'] as String?;
    if (id == null || operationRoute(id) != '/v2/lessons/complete') {
      return operation;
    }
    return {
      'generation': operation['generation'],
      'operationId': id,
      'record': (operation['records'] as List).single,
    };
  }
  Map<String,dynamic> _pushRecord(Map row) {
    final captured=row['payload']==null?null:_captured(row['table_name'] as String,jsonDecode(row['payload'] as String) as Map);
    final record=<String,dynamic>{
      'table':row['table_name'],'key':row['record_key'],
      'baseVersion':_version(row['table_name'] as String,row['record_key'] as String),
      'row':captured,
    };
    if(captured is Map) {
      final stamps=_fieldStamps(row['table_name'] as String,row['record_key'] as String,Map<String,dynamic>.from(captured as Map));
      if(stamps.isNotEmpty) record['stamps']=stamps;
    }
    return record;
  }
  Map<String,dynamic> _fieldStamps(String table,String key,Map<String,dynamic> row) {
    final writer=_writerId();
    Map base={};
    final stored=db.select('SELECT payload FROM sync_base WHERE table_name=? AND record_key=?',[table,key]);
    if(stored.isNotEmpty && stored.first['payload']!=null) {
      final decoded=jsonDecode(stored.first['payload'] as String);
      if(decoded is Map) base=decoded;
    }
    final times=<String,int>{};
    var current=Map<String,dynamic>.from(base);
    for(final item in db.select('SELECT payload, edited_at FROM sync_journal WHERE table_name=? AND record_key=? AND batch_id IS NULL ORDER BY seq',[table,key])) {
      if(item['payload']==null) continue;
      final decoded=jsonDecode(item['payload'] as String);
      if(decoded is! Map) continue;
      final next=Map<String,dynamic>.from(decoded);
      final at=item['edited_at'] is int?item['edited_at'] as int:DateTime.now().millisecondsSinceEpoch;
      for(final field in {...current.keys,...next.keys}) {
        if(!_same(current[field],next[field])) times['$field']=at;
      }
      current=next;
    }
    final stamps=<String,dynamic>{};
    for(final entry in row.entries) {
      if(!_same(base[entry.key],entry.value)) {
        stamps[entry.key]={'updatedAt':times[entry.key]??DateTime.now().millisecondsSinceEpoch,'writerId':writer};
      }
    }
    return stamps;
  }
  String _writerId() {
    final rows=db.select('SELECT writer_id FROM sync_meta WHERE id=1');
    final existing=rows.isEmpty?null:rows.first['writer_id'] as String?;
    if(existing!=null && existing.isNotEmpty) return existing;
    final random=Random.secure();
    final id=List.generate(16,(_)=>random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
    // Device identity is not a user edit. A read-only membership must still
    // be able to record it without leaving business tables writable.
    final locked=db.select('PRAGMA query_only').first.values.first==1;
    if(locked) db.execute('PRAGMA query_only=OFF');
    try {
      db.execute('UPDATE sync_meta SET writer_id=? WHERE id=1',[id]);
    } finally {
      if(locked) db.execute('PRAGMA query_only=ON');
    }
    return id;
  }
  bool _matchesBase(String table,String key,String? payload) {
    final rows=db.select('SELECT payload FROM sync_base WHERE table_name=? AND record_key=?',[table,key]);
    if(rows.isEmpty) return payload==null;
    final base=rows.first['payload'] as String?;
    if(payload==null||base==null) return payload==null&&base==null;
    try {return _same(jsonDecode(payload),jsonDecode(base));}
    catch (_) {return false;}
  }
  /// Drops the unsent queue and baseline after the user chooses the cloud copy.
  /// Business tables are left untouched. Capture is not changed.
  void discardUnsyncedLocalChanges() => atomic(() {
    if(db.select("SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_meta'").isEmpty) return;
    db.execute('UPDATE sync_meta SET generation=NULL,cursor=0 WHERE id=1');
    for(final table in ['sync_base','sync_journal','sync_pending','sync_conflicts','sync_group_holds']) {
      if(db.select("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?",[table]).isNotEmpty) {
        db.execute('DELETE FROM "$table"');
      }
    }
    retirePauseAfterGenerationReplace();
  });
  /// The server rejected this operation without writing it. A later local commit
  /// replaces the sealed body. A schedule deletion that is still the latest
  /// local commit is reopened together with the lesson-link updates it omitted.
  bool recoverRejectedOperation(String operationId) => atomic(() {
    final pending=db.select('SELECT body FROM sync_pending WHERE id=?',[operationId]);
    if(pending.isEmpty) return false;
    final body=Map<String,dynamic>.from(jsonDecode(pending.first['body'] as String) as Map);
    db.execute('UPDATE sync_journal SET batch_id=NULL WHERE batch_id=?',[operationId]);
    db.execute('DELETE FROM sync_pending WHERE id=?',[operationId]);
    final deleted=<String>[];
    for(final raw in body['records'] as List) {
      final record=Map<String,dynamic>.from(raw as Map);
      if(record['table']!='tutoring_schedules'||record['row']!=null) continue;
      final latest=db.select('SELECT payload FROM sync_journal WHERE table_name=? AND record_key=? ORDER BY seq DESC LIMIT 1',
        ['tutoring_schedules',record['key']]);
      if(latest.isEmpty||latest.first['payload']!=null) continue;
      final key=jsonDecode(record['key'] as String);
      if(key is List&&key.isNotEmpty&&key.first is String) deleted.add(key.first as String);
    }
    if(deleted.isEmpty) return true;
    if(db.select("SELECT 1 FROM sqlite_master WHERE type='table' AND name='tutoring_sessions'").isEmpty) return true;
    for(final id in deleted) {
      db.execute('UPDATE tutoring_sessions SET linked_schedule_id=NULL WHERE linked_schedule_id=?',[id]);
    }
    if(db.select("SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_base'").isEmpty) return true;
    for(final row in db.select("SELECT record_key,payload FROM sync_base WHERE table_name='tutoring_sessions' AND payload IS NOT NULL")) {
      final payload=jsonDecode(row['payload'] as String);
      if(payload is! Map||!deleted.contains(payload['linked_schedule_id'])) continue;
      final key=row['record_key'] as String;
      final latest=db.select('SELECT payload FROM sync_journal WHERE table_name=? AND record_key=? ORDER BY seq DESC LIMIT 1',
        ['tutoring_sessions',key]);
      if(latest.isNotEmpty&&latest.first['payload']!=null) {
        final current=jsonDecode(latest.first['payload'] as String);
        if(current is Map&&current['linked_schedule_id']==null) continue;
      } else if(latest.isNotEmpty&&latest.first['payload']==null) {
        continue;
      }
      final cleared=Map<String,dynamic>.from(payload);
      cleared['linked_schedule_id']=null;
      _insertJournal('tutoring_sessions', key, jsonEncode(cleared),
          groupId: 'schedule:${payload['linked_schedule_id']}');
    }
    return true;
  });
  int _version(String table,String key) {
    final rows=db.select('SELECT version FROM sync_base WHERE table_name=? AND record_key=?',[table,key]);
    return rows.isEmpty?0:rows.first['version'] as int;
  }
  void _base(Map<String,dynamic> item) {
    if ((item['version'] as int)<_version(item['table'] as String,item['key'] as String)) return;
    db.execute('INSERT INTO sync_base VALUES(?,?,?,?) ON CONFLICT(table_name,record_key) DO UPDATE SET version=excluded.version,payload=excluded.payload',
      [item['table'],item['key'],item['version'],item['row']==null?null:jsonEncode(item['row'])]);
  }
  void accept(Map<String,dynamic> response,{bool pull=false}) => atomic(() {
    if(response['generation']!=null && response['generation']!=generation) throw StateError('同步响应已过期');
    final pending=db.select('SELECT * FROM sync_pending WHERE id=?',[response['operationId']??'']);
    final maxSeq=pending.isEmpty?-1:pending.first['max_seq'] as int;
    if(response['conflicts'] is List) {
      final items = [
        for (final raw in response['conflicts'] as List)
          Map<String, dynamic>.from(raw as Map),
      ];
      final rejectedCodes = {
        for (final item in items)
          if (item['code'] == 'E_FIELD_GROUP' || item['code'] == 'E_FIELD_TIE')
            item['code'] as String,
      };
      if (rejectedCodes.isNotEmpty) {
        final reason = rejectedCodes.contains('E_FIELD_GROUP')
            ? 'rejected_field_group'
            : 'rejected_field_tie';
        for (final item in items) {
          holdRecord(item['table'] as String, item['key'] as String, reason);
        }
        if (!hasUploadableWork) pauseUpload(reason);
        noteSyncAttempt(progressed: false);
        return;
      }
      final unresolved = [
        for (final item in items)
          if (_merge(_baseRow(item['table'] as String, item['key'] as String),
                  localRow(item['table'] as String, item['key'] as String),
                  item['row'] as Map?,
                  table: item['table'] as String) ==
              null)
            item,
      ];
      if (unresolved.isNotEmpty) {
        if (response['operationId'] != null) {
          db.execute('UPDATE sync_pending SET blocked=1 WHERE id=?',
              [response['operationId']]);
        }
        for (final item in unresolved) {
          db.execute(
              'INSERT INTO sync_conflicts VALUES(?,?,?,?) ON CONFLICT(table_name,record_key) DO UPDATE SET version=excluded.version,payload=excluded.payload',
              [
                item['table'],
                item['key'],
                item['version'],
                item['row'] == null ? null : jsonEncode(item['row'])
              ]);
          holdRecord(item['table'] as String, item['key'] as String, 'conflict');
        }
        noteSyncAttempt(progressed: false);
        return;
      }
      for (final item in items) {
        _rebaseKeepingBatch(item);
      }
      if (response['operationId'] != null) {
        db.execute('UPDATE sync_journal SET batch_id=NULL WHERE batch_id=?',
            [response['operationId']]);
        db.execute(
            'DELETE FROM sync_pending WHERE id=?', [response['operationId']]);
      }
      // 服务端 conflicts 表示整批未提交。本地可合并也不算上传进展。
      noteSyncAttempt(progressed: false);
      return;
    }
    db.execute('UPDATE sync_meta SET capture=0 WHERE id=1');
    final skipped = [
      for (final raw in response['payrollSkipped'] as List? ?? const [])
        if (raw is Map) Map<String, dynamic>.from(raw),
    ];
    final skippedKeys = {
      for (final item in skipped) '${item['table']}:${item['key']}',
    };
    if(maxSeq>=0) {
      if (skippedKeys.isEmpty) {
        db.execute('DELETE FROM sync_journal WHERE batch_id=?',[response['operationId']]);
      } else {
        for (final row in db.select(
            'SELECT seq, table_name, record_key FROM sync_journal WHERE batch_id=?',
            [response['operationId']])) {
          final id = '${row['table_name']}:${row['record_key']}';
          if (skippedKeys.contains(id)) {
            db.execute('UPDATE sync_journal SET batch_id=NULL WHERE seq=?',
                [row['seq']]);
          } else {
            db.execute('DELETE FROM sync_journal WHERE seq=?', [row['seq']]);
          }
        }
      }
    }
    for(final raw in response['records'] as List? ?? []) {
      final item=Map<String,dynamic>.from(raw as Map);
      if((item['version'] as int)<_version(item['table'] as String,item['key'] as String)) continue;
      final dirty=db.select('SELECT 1 FROM sync_journal WHERE table_name=? AND record_key=? LIMIT 1',[item['table'],item['key']]).isNotEmpty;
      if(dirty && maxSeq<0) {
        final table=item['table'] as String, key=item['key'] as String;
        // Field-disjoint edits stay queued on the old base: the next push meets
        // the newer server version and _rebase merges the conflict reply.
        if((item['version'] as int)>_version(table,key) && _merge(_baseRow(table,key),localRow(table,key),item['row'] as Map?,table:table)==null) {
          db.execute('INSERT INTO sync_conflicts VALUES(?,?,?,?) ON CONFLICT(table_name,record_key) DO UPDATE SET version=excluded.version,payload=excluded.payload',
            [item['table'],item['key'],item['version'],item['row']==null?null:jsonEncode(item['row'])]);
          holdRecord(table, key, 'conflict');
        }
      } else {
        _base(item);
        if(!dirty) _write(item);
      }
    }
    if(maxSeq>=0) db.execute('DELETE FROM sync_pending WHERE id=?',[response['operationId']]);
    if (skipped.isNotEmpty) {
      final reason = skipped
          .map((item) => '${item['reason'] ?? 'payroll_skipped'}')
          .toSet()
          .join(',');
      final holdReason =
          reason.contains('not_primary') || reason.contains('pending_primary')
              ? 'waiting_primary'
              : 'payroll_skipped';
      for (final item in skipped) {
        final table = item['table'] as String?;
        final key = item['key'] as String?;
        if (table == null || key == null || !keys.containsKey(table)) continue;
        final exists = db.select(
            'SELECT 1 FROM sync_journal WHERE table_name=? AND record_key=? LIMIT 1',
            [table, key]).isNotEmpty;
        if (!exists) {
          final local = localRow(table, key);
          _insertJournal(
              table, key, local == null ? null : jsonEncode(local));
        }
        holdRecord(table, key, holdReason);
      }
      if (!hasUploadableWork) {
        pauseUpload(holdReason);
      }
    } else if (!pull) {
      noteSyncAttempt(progressed: true);
      resumeUpload();
    }
    if(pull) db.execute('UPDATE sync_meta SET cursor=max(cursor,?) WHERE id=1',[response['cursor']]);
    db.execute('UPDATE sync_meta SET capture=1 WHERE id=1');
  });

  void _rebaseKeepingBatch(Map<String, dynamic> item) {
    final table = item['table'] as String, key = item['key'] as String;
    final local = localRow(table, key);
    final merged = _merge(_baseRow(table, key), local, item['row'] as Map?, table: table);
    if (merged == null) return;
    db.execute('UPDATE sync_meta SET capture=0 WHERE id=1');
    _base(item);
    final previousEdit = db.select(
        'SELECT edited_at FROM sync_journal WHERE table_name=? AND record_key=? ORDER BY seq DESC LIMIT 1',
        [table, key]);
    final editedAt = previousEdit.isEmpty ? null : previousEdit.first['edited_at'];
    db.execute(
        'DELETE FROM sync_journal WHERE table_name=? AND record_key=?',
        [table, key]);
    if (!_same(local, merged)) {
      _write({'table': table, 'key': key, 'row': merged});
    }
    db.execute(
        'INSERT INTO sync_journal(table_name,record_key,payload,edited_at,transaction_group_id) VALUES(?,?,?,?,?)',
        [table, key, jsonEncode(merged), editedAt, groupIdFor(table, key, jsonEncode(merged))]);
    db.execute('UPDATE sync_meta SET capture=1 WHERE id=1');
  }
  void _write(Map<String,dynamic> item) {
    final table=item['table'] as String;
    final pk=keys[table];
    if(pk==null) throw StateError('Unsupported sync table');
    final values=jsonDecode(item['key'] as String) as List;
    if(item['row']==null) {
      db.execute('DELETE FROM "$table" WHERE ${pk.map((c)=>'"$c"=?').join(' AND ')}',values);
    } else {
      final row=Map<String,dynamic>.from(item['row'] as Map)..removeWhere((k,v)=>table=='user_preferences'&&localPreferences.contains(k));
      if (table == 'tutoring_sessions' &&
          row['status'] == 'completed' &&
          row['occurrence_key'] is String &&
          (row['occurrence_key'] as String).trim().isNotEmpty &&
          db
              .select('PRAGMA table_info(tutoring_sessions)')
              .any((column) => column['name'] == 'occurrence_key')) {
        final taken = db.select(
            "SELECT id FROM tutoring_sessions WHERE status='completed' AND occurrence_key=? AND id<>? LIMIT 1",
            [row['occurrence_key'], row['id']]);
        if (taken.isNotEmpty) {
          db.execute(
              'INSERT INTO sync_conflicts VALUES(?,?,?,?) ON CONFLICT(table_name,record_key) DO UPDATE SET version=excluded.version,payload=excluded.payload',
              [
                table,
                item['key'],
                item['version'] ?? 0,
                jsonEncode(row)
              ]);
          return;
        }
      }
      final columns=row.keys.toList();
      final updates=columns.where((c)=>!pk.contains(c)).map((c)=>'"$c"=excluded."$c"').join(',');
      db.execute('INSERT INTO "$table" (${columns.map((c)=>'"$c"').join(',')}) VALUES (${columns.map((_)=>'?').join(',')}) ON CONFLICT (${pk.map((c)=>'"$c"').join(',')}) DO ${updates.isEmpty?'NOTHING':'UPDATE SET $updates'}',columns.map((c)=>row[c]).toList());
    }
  }
  void stageTables(Map<String,dynamic> pack) => atomic(() {
    final tables=Map<String,dynamic>.from(pack['tables'] as Map);
    final resource=(pack['files'] as Map?)?['lesson-feedback-curriculum.json'];
    if(resource!=null) tables['sync_resources']=[{'name':'lesson-feedback-curriculum.json','content':jsonEncode(resource)}];
    for(final table in keys.keys) {
      if(!tables.containsKey(table)) continue;
      final desired={for(final raw in tables[table] as List) _key(table,raw as Map):
        Map<String,dynamic>.from(raw)..removeWhere((k,v)=>table=='user_preferences'&&localPreferences.contains(k))};
      final currentKeys=db.select('SELECT * FROM "$table"').map((r)=>_key(table,r)).toSet();
      for(final key in {...currentKeys,...desired.keys}) {
        if(!_same(localRow(table,key,all:true),desired[key])) _write({'table':table,'key':key,'row':desired[key]});
      }
    }
  });

  /// Persist one choice before moving to the next. The server still checks the
  /// selected remote version when the resulting operation is submitted.
  void choose(String table,String key,{required bool keepLocal}) => atomic(() {
    final rows=db.select('SELECT * FROM sync_conflicts WHERE table_name=? AND record_key=?',[table,key]);
    if(rows.isEmpty) throw StateError('冲突状态已变化，请重新查看');
    final conflict=rows.first;
    final remote=conflict['payload']==null?null:jsonDecode(conflict['payload'] as String);
    final local=localRow(table,key);
    db.execute('UPDATE sync_meta SET capture=0 WHERE id=1');
    _base({'table':table,'key':key,'version':conflict['version'],'row':remote});
    final batches=db.select('SELECT DISTINCT batch_id FROM sync_journal WHERE table_name=? AND record_key=? AND batch_id IS NOT NULL',[table,key]);
    for(final batch in batches) {
      // A rejected group has not committed remotely. Give the revised group a
      // fresh id; never reuse an immutable network request with different data.
      db.execute('UPDATE sync_journal SET batch_id=NULL WHERE batch_id=?',[batch['batch_id']]);
      db.execute('DELETE FROM sync_pending WHERE id=?',[batch['batch_id']]);
    }
    db.execute('DELETE FROM sync_conflicts WHERE table_name=? AND record_key=?',[table,key]);
    db.execute('DELETE FROM sync_journal WHERE table_name=? AND record_key=?',[table,key]);
    if(keepLocal && remote != null) {
      _insertJournal(table, key, local == null ? null : jsonEncode(local));
    } else {
      _write({'table':table,'key':key,'row':remote});
    }
    db.execute('DELETE FROM sync_group_holds WHERE group_id=?',
        [groupIdFor(table, key, local == null ? null : jsonEncode(local))]);
    db.execute('UPDATE sync_meta SET capture=1 WHERE id=1');
    if (conflicts.isEmpty) resumeUpload(userResolved: true);
    if (!keepLocal && table == 'tutoring_sessions') {
      ClientPayroll.schedule(db);
    }
  });
}
