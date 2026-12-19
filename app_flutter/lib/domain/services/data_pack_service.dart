import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/salary_framework/payroll_incremental.dart';
import 'package:teacher_time_manager/domain/services/data_integrity_cleaner.dart';
import 'package:teacher_time_manager/domain/services/salary_write_guard.dart';

class DataPackService {
  DataPackService(this.db, {this.clockIso, this.dataDir});

  final Database db;
  final String Function()? clockIso;
  final String? dataDir;

  String? get _resourceDir {
    if (dataDir != null) return dataDir;
    final file = db.select('PRAGMA database_list').first['file'] as String;
    return file.isEmpty ? null : p.dirname(file);
  }

  DataPackExportResult exportToPath(String path, DataPackExportOptions options,
      {bool sanitize = true, Map<String, dynamic> cleanupReport = const {}}) {
    if (sanitize && DataIntegrityCleaner.hasIssues(db)) {
      final temporary =
          Directory.systemTemp.createTempSync('ttm-clean-export-');
      Database? candidate;
      try {
        final copy = '${temporary.path}/data.db';
        // VACUUM INTO only writes the new copy, but SQLite's connection-level
        // query_only also rejects it. No asynchronous work or source mutation
        // happens while this flag is relaxed; restore it even on failure.
        final queryOnly = db.select('PRAGMA query_only').first.values.first;
        if (queryOnly == 1) db.execute('PRAGMA query_only=OFF');
        try {
          db.execute('VACUUM INTO ?', [copy]);
        } finally {
          if (queryOnly == 1) db.execute('PRAGMA query_only=ON');
        }
        candidate = sqlite3.open(copy);
        final report = DataIntegrityCleaner.clean(candidate);
        return DataPackService(candidate,
                clockIso: clockIso, dataDir: _resourceDir)
            .exportToPath(path, options,
                sanitize: false, cleanupReport: report);
      } finally {
        candidate?.dispose();
        temporary.deleteSync(recursive: true);
      }
    }
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      throw const AppException('导出路径不能为空', code: 'DP-001');
    }
    final tables = selectedTables(options);
    if (tables.isEmpty) {
      throw const AppException('请至少选择一类要导出的数据', code: 'DP-001');
    }
    final payloadTables = <String, Object?>{};
    final tableCounts = <String, int>{};
    for (final table in tables) {
      if (!_tableExists(table)) continue;
      final rows = dumpTable(table, tableWhereClause(table, options));
      if (!options.includeSkinFiles && table == 'user_preferences') {
        for (final row in rows) {
          final raw = row['appearance_skin_json'];
          if (raw is String && raw.isNotEmpty) {
            try {
              final skin = jsonDecode(raw) as Map<String, dynamic>;
              for (final key in [
                'wallpaperImage',
                'agendaImage',
                'blankImage',
                'blockImage'
              ]) {
                final value = skin[key];
                if (value is String &&
                    !RegExp(r'^wallpapers/[a-f0-9]{64}\.(png|jpg)$')
                        .hasMatch(value)) skin.remove(key);
              }
              row['appearance_skin_json'] = jsonEncode(skin);
            } catch (_) {
              row['appearance_skin_json'] = '';
            }
          }
        }
      }
      payloadTables[table] = rows;
      tableCounts[table] = rows.length;
    }
    var schemaVersion = 0;
    try {
      final rows = db
          .select('SELECT COALESCE(MAX(version), 0) AS v FROM schema_version');
      schemaVersion = rows.isEmpty ? 0 : (rows.first['v'] as int? ?? 0);
      // Local migration numbers and the sync contract diverged after 52.
      // 053/054 only change visibility. Trial and reward rows ship as sync schema 53.
      if (schemaVersion >= 59) {
        schemaVersion = 63;
      } else if (schemaVersion > 52) {
        schemaVersion = 52;
      }
    } catch (_) {}
    final pack = {
      'format': dataPackFormat,
      'version': dataPackVersion,
      'exportedAt':
          clockIso?.call() ?? DateTime.now().toUtc().toIso8601String(),
      'schemaVersion': schemaVersion,
      'options': options.toJson(),
      'tables': payloadTables,
      'files': _exportFiles(options),
      if (DataIntegrityCleaner.changed(cleanupReport)) 'cleanup': cleanupReport,
    };
    final file = File(trimmed);
    file.parent.createSync(recursive: true);
    final pretty = const JsonEncoder.withIndent('  ').convert(pack);
    final staged =
        File('${file.path}.tmp-${DateTime.now().microsecondsSinceEpoch}');
    try {
      staged.writeAsStringSync(pretty, flush: true);
      staged.renameSync(file.path);
    } finally {
      if (staged.existsSync()) staged.deleteSync();
    }
    return DataPackExportResult(
      path: file.path,
      tableCounts: tableCounts,
      byteSize: utf8.encode(pretty).length,
      cleanup: cleanupReport,
    );
  }

  DataPackImportResult importFromPath(String path,
      {String mode = 'replace', bool cleanOrphans = true}) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      throw const AppException('导入路径不能为空', code: 'DP-001');
    }
    assertDatabaseWritable(db);
    final raw = File(trimmed).readAsStringSync();
    late final Map<String, Object?> pack;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const AppException('数据包不是有效 JSON', code: 'DP-001');
      }
      pack = decoded.cast<String, Object?>();
    } catch (error) {
      if (error is AppException) rethrow;
      throw AppException('数据包不是有效 JSON: $error', code: 'DP-001');
    }
    if (pack['format'] != dataPackFormat) {
      throw const AppException('不是本软件的数据包（format 不匹配）', code: 'DP-001');
    }
    final version = pack['version'] is int
        ? pack['version'] as int
        : int.tryParse('${pack['version']}') ?? 0;
    if (version < 1 || version > dataPackVersion) {
      throw AppException(
        '数据包版本 $version 不受支持，当前支持 1～$dataPackVersion',
        code: 'DP-001',
      );
    }
    final tablesRaw = pack['tables'];
    if (tablesRaw is! Map) {
      throw const AppException('数据包缺少 tables', code: 'DP-001');
    }
    final tables = tablesRaw.cast<String, Object?>();
    for (final entry in tables.entries) {
      if (!importTableOrder.contains(entry.key) || entry.value is! List) {
        throw const AppException('数据包包含不支持的表或记录格式', code: 'DP-001');
      }
    }
    final schema = pack['schemaVersion'];
    final localSchema = db
        .select('SELECT COALESCE(MAX(version),0) AS v FROM schema_version')
        .first['v'] as int;
    if (schema != null && (schema is! int || schema > localSchema)) {
      throw const AppException('数据包需要更新的软件版本', code: 'DP-001');
    }
    final files = _decodeFiles(pack['files']);
    final previousFiles = <String, Uint8List?>{};
    // Preserve the original database before a destructive restore.
    final databaseFile =
        db.select('PRAGMA database_list').first['file'] as String;
    if (databaseFile.isNotEmpty) {
      final backup =
          '$databaseFile.bak-import-${DateTime.now().microsecondsSinceEpoch}';
      db.execute('VACUUM INTO ?', [backup]);
    }
    final resolvedMode =
        ['merge', 'merge-keep'].contains(mode.trim().toLowerCase())
            ? mode.trim().toLowerCase()
            : 'replace';
    final optionsRaw = pack['options'];
    final options = optionsRaw is Map
        ? optionsRaw.cast<String, Object?>()
        : const <String, Object?>{};
    final preserveCompletedTutoring = options['includeTutoring'] == true &&
        options['includeTutoringHistory'] == false;
    // Cloud snapshots may keep an old label after record sync added framework
    // data, so the content must also show no trace of the framework.
    final legacyFramework =
        (schema is! int || schema < frameworkSchemaVersion) &&
            _tableExists('rule_migration_state') &&
            _legacyTutoringTables.any(tables.containsKey) &&
            !salaryFrameworkTables.any(tables.containsKey) &&
            !((tables['salary_institutions'] as List?) ?? const [])
                .any((row) => row is Map && row.containsKey('calc_mode'));
    final foreignKeys =
        db.select('PRAGMA foreign_keys').first.values.first as int;
    db.execute('PRAGMA foreign_keys = OFF');
    try {
      db.execute('BEGIN');
      final tableCounts = <String, int>{};
      final sessionAliases = <String, String>{};
      final ordered = [
        ...importTableOrder.where(tables.containsKey),
        for (final name in tables.keys)
          if (!importTableOrder.contains(name)) name,
      ];
      // A restore replaces confirmed salary history as a whole.
      SalaryWriteGuard.maintenance(db, () {
        // Framework history of the replaced tutoring data would point at
        // lessons and institutions that no longer exist.
        if (legacyFramework && resolvedMode == 'replace') {
          for (final table in salaryFrameworkTables.reversed) {
            db.execute('DELETE FROM "$table"');
          }
        }
        for (final tableName in ordered) {
          final rowsRaw = tables[tableName];
          if (rowsRaw is! List || !_tableExists(tableName)) {
            throw const AppException('数据包表结构不兼容', code: 'DP-001');
          }
          if (resolvedMode == 'replace') {
            _clearTableForReplace(
              tableName,
              preserveCompletedTutoring: preserveCompletedTutoring,
            );
          }
          tableCounts[tableName] = insertRows(
            tableName,
            rowsRaw,
            preserveCompletedTutoring: preserveCompletedTutoring,
            legacy: version == 1,
            legacyFramework: legacyFramework,
            keepExisting: resolvedMode == 'merge-keep',
            mergeSessions:
                resolvedMode != 'replace' || preserveCompletedTutoring,
            sessionAliases: sessionAliases,
            packSchema: schema is int ? schema : 0,
          );
        }
        if (legacyFramework) {
          if (resolvedMode == 'replace') {
            db.execute("UPDATE salary_institutions SET calc_mode='legacy'");
          }
          _markLegacyImport(schema, resolvedMode);
        }
      });
      final keepDeletedName = db
          .select('PRAGMA table_info(salary_institutions)')
          .any((column) => column['name'] == 'deletion_state');
      final deletedGuard =
          keepDeletedName ? " AND COALESCE(deletion_state, '') != 'completed'" : '';
      db.execute(
          "UPDATE salary_institutions SET name='文小星' WHERE id='inst-default'$deletedGuard");
      db.execute(
          "UPDATE salary_institutions SET name='睿学' WHERE id='inst-ruixue'$deletedGuard");
      final cleanup = cleanOrphans
          ? DataIntegrityCleaner.clean(db, withinTransaction: true)
          : <String, dynamic>{};
      final missingRelations = db.select('PRAGMA foreign_key_check');
      if (missingRelations.isNotEmpty) {
        throw AppException(
            '数据包缺少关联资料，已取消导入并保留原数据。\n${_describeMissingRelations(missingRelations)}',
            code: 'DP-001');
      }
      rebuildPayrollRelationCache(db);
      if (files.isNotEmpty && _resourceDir == null) {
        throw const AppException('无法确定资料保存目录', code: 'DP-001');
      }
      for (final entry in files.entries) {
        final file = _safeResourceFile(entry.key);
        if (resolvedMode == 'merge-keep' && file.existsSync()) continue;
        if (resolvedMode == 'merge' &&
            file.existsSync() &&
            sha256.convert(file.readAsBytesSync()).toString() !=
                sha256.convert(entry.value).toString()) {
          throw const AppException('附件与本机资料冲突，请备份后选择覆盖导入', code: 'DP-001');
        }
        previousFiles[entry.key] =
            file.existsSync() ? file.readAsBytesSync() : null;
        file.parent.createSync(recursive: true);
        file.writeAsBytesSync(entry.value, flush: true);
      }
      db.execute('COMMIT');
      return DataPackImportResult(
        path: trimmed,
        mode: resolvedMode,
        tableCounts: tableCounts,
        cleanup: cleanup,
      );
    } catch (error) {
      try {
        db.execute('ROLLBACK');
      } catch (_) {}
      for (final entry in previousFiles.entries) {
        final file = _safeResourceFile(entry.key);
        if (entry.value == null) {
          if (file.existsSync()) file.deleteSync();
        } else {
          file.writeAsBytesSync(entry.value!, flush: true);
        }
      }
      if (error is AppException) rethrow;
      throw AppException('导入失败: $error', code: 'DP-001');
    } finally {
      db.execute('PRAGMA foreign_keys = $foreignKeys');
    }
  }

  List<String> selectedTables(DataPackExportOptions options) {
    final tables = <String>[];
    if (options.includeSettings) {
      tables.addAll(['semesters', 'user_preferences', 'lesson_prep']);
    }
    if (options.includeSchoolSchedule) {
      tables.addAll(['courses', 'schedule_entries', 'school_agenda_overrides']);
    }
    if (options.includeTutoring) {
      tables.addAll([
        'tutoring_classes',
        'tutoring_schedules',
        'tutoring_schedule_dates',
        'salary_institutions',
        'salary_institution_grade_rates',
        'institution_staff_reviews',
        'salary_rules',
        'tutoring_sessions',
        'trial_lessons',
        'salary_records',
        'salary_rewards',
        'lesson_feedback_templates',
        'lesson_feedback_vocab',
        'lesson_feedback_records',
        ...salaryFrameworkTables,
      ]);
    }
    if (options.includeCustomTasks) tables.add('custom_tasks');
    if (options.includeTodos) {
      tables.addAll(['import_batches', 'import_items']);
    }
    if (options.includeStudy) {
      tables.addAll(['study_projects', 'study_tasks', 'study_sessions']);
    }
    if (options.includeFitness) {
      tables.addAll(['fitness_goals', 'fitness_plans', 'fitness_logs']);
    }
    if (options.includeNotifications) {
      tables.addAll(['notification_rules', 'notification_jobs']);
    }
    if (options.includeHolidays) tables.add('public_calendar_holidays');
    if (options.includeTutoring ||
        options.includeSchoolSchedule ||
        options.includeCustomTasks) {
      tables.add('lesson_prep');
    }
    return tables.toSet().toList();
  }

  String? tableWhereClause(String table, DataPackExportOptions options) {
    if (table == 'tutoring_sessions' &&
        options.includeTutoring &&
        !options.includeTutoringHistory) {
      return "status != 'completed'";
    }
    if (table == 'salary_records' &&
        options.includeTutoring &&
        !options.includeTutoringHistory) {
      return "session_id IN (SELECT id FROM tutoring_sessions WHERE status != 'completed')";
    }
    if (table == 'lesson_feedback_records' &&
        options.includeTutoring &&
        !options.includeTutoringHistory) {
      return "session_id IN (SELECT id FROM tutoring_sessions WHERE status != 'completed')";
    }
    return null;
  }

  /// Packs below this schema predate the rule framework.
  static const frameworkSchemaVersion = 50;

  /// Hook for the migration assistant (task 11). Importing a pre-framework
  /// pack with tutoring data sets `rule_migration_state` row
  /// (scope_type 'account', scope_id '') `details.legacyImport` to
  /// `{packSchemaVersion, mode, importedAt}`; its institutions are `legacy`.
  /// The assistant converts that data like any first migration and then
  /// removes the key. A replace import starts from `not_migrated` with the
  /// local framework tables cleared; merge imports keep the existing status.
  static const legacyImportKey = 'legacyImport';
  static const _legacyTutoringTables = [
    'salary_institutions',
    'tutoring_classes',
    'tutoring_sessions',
    'salary_records',
  ];

  void _markLegacyImport(Object? schema, String mode) {
    final now = clockIso?.call() ?? DateTime.now().toUtc().toIso8601String();
    final marker = jsonEncode(
        {'packSchemaVersion': schema, 'mode': mode, 'importedAt': now});
    db.execute('''
INSERT INTO rule_migration_state(id,scope_type,scope_id,status,details,updated_at)
VALUES('account','account','','not_migrated',json_object('$legacyImportKey',json(?)),?)
ON CONFLICT(scope_type,scope_id) DO UPDATE SET
  details=json_set(CASE WHEN json_valid(details) THEN details ELSE '{}' END,'\$.$legacyImportKey',json(?)),
  updated_at=excluded.updated_at''', [marker, now, marker]);
  }

  /// Rule framework history travels whole with tutoring data, even when the
  /// export leaves out completed lessons.
  static const salaryFrameworkTables = [
    'user_rule_packages',
    'salary_calculation_groups',
    'institution_rule_revisions',
    'institution_rule_effective_events',
    'salary_group_rule_revisions',
    'salary_group_rule_effective_events',
    'salary_group_membership_events',
    'custom_field_definitions',
    'salary_obligations',
    'salary_obligation_events',
    'salary_ledger_entries',
    'salary_period_records',
    'salary_adjustment_suggestions',
    'custom_field_values',
    'student_institution_events',
    'rule_migration_state',
    'rule_migration_backup',
  ];

  static const importTableOrder = [
    'semesters',
    'user_preferences',
    'courses',
    'schedule_entries',
    'school_agenda_overrides',
    'salary_institutions',
    'salary_institution_grade_rates',
    'institution_staff_reviews',
    'user_rule_packages',
    'salary_calculation_groups',
    'institution_rule_revisions',
    'institution_rule_effective_events',
    'salary_group_rule_revisions',
    'salary_group_rule_effective_events',
    'salary_group_membership_events',
    'custom_field_definitions',
    'tutoring_classes',
    'tutoring_schedules',
    'tutoring_schedule_dates',
    'salary_rules',
    'tutoring_sessions',
    'trial_lessons',
    'salary_records',
    'salary_rewards',
    'salary_obligations',
    'salary_obligation_events',
    'salary_ledger_entries',
    'salary_period_records',
    'salary_adjustment_suggestions',
    'custom_field_values',
    'student_institution_events',
    'rule_migration_state',
    'rule_migration_backup',
    'lesson_feedback_templates',
    'lesson_feedback_vocab',
    'lesson_feedback_records',
    'custom_tasks',
    'import_batches',
    'import_items',
    'study_projects',
    'study_tasks',
    'study_sessions',
    'fitness_goals',
    'fitness_plans',
    'fitness_logs',
    'notification_rules',
    'notification_jobs',
    'public_calendar_holidays',
    'lesson_prep',
  ];

  bool _tableExists(String table) {
    final rows = db.select(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      [table],
    );
    return rows.isNotEmpty;
  }

  void _clearTableForReplace(
    String table, {
    required bool preserveCompletedTutoring,
  }) {
    if (table == 'salary_institutions') {
      if (!preserveCompletedTutoring) {
        final hasDeletion = db
            .select('PRAGMA table_info(salary_institutions)')
            .any((column) => column['name'] == 'deletion_state');
        db.execute(hasDeletion
            ? "DELETE FROM salary_institutions WHERE id NOT IN ('inst-default','inst-ruixue') "
                "AND COALESCE(deletion_state, '') != 'completed'"
            : "DELETE FROM salary_institutions WHERE id NOT IN ('inst-default','inst-ruixue')");
      }
      return;
    }
    if (!preserveCompletedTutoring) {
      db.execute('DELETE FROM "$table"');
      return;
    }
    // Retain parents of historical lessons. Incoming unrelated parents merge in.
    if (table == 'tutoring_classes' ||
        table == 'salary_institutions' ||
        table == 'salary_institution_grade_rates') {
      return;
    }
    if (table == 'tutoring_sessions') {
      db.execute("DELETE FROM tutoring_sessions WHERE status != 'completed'");
      return;
    }
    if (table == 'salary_records' || table == 'lesson_feedback_records') {
      db.execute(
        'DELETE FROM "$table" '
        'WHERE session_id NOT IN '
        "(SELECT id FROM tutoring_sessions WHERE status = 'completed')",
      );
      return;
    }
    db.execute('DELETE FROM "$table"');
  }

  List<Map<String, Object?>> dumpTable(String table, String? whereClause) {
    final columns = _tableColumns(table);
    final quoted = columns.map((item) => '"$item"').join(', ');
    final sql = whereClause == null
        ? 'SELECT $quoted FROM "$table"'
        : 'SELECT $quoted FROM "$table" WHERE $whereClause';
    final rows = db.select(sql);
    return [
      for (final row in rows)
        _redactExportedRow(table, {
          for (final name in columns) name: _sqlToJson(row[name]),
        }),
    ];
  }

  int insertRows(
    String table,
    List<dynamic> rows, {
    bool preserveCompletedTutoring = false,
    bool legacy = false,
    bool legacyFramework = false,
    bool keepExisting = false,
    bool mergeSessions = false,
    Map<String, String>? sessionAliases,
    int packSchema = 0,
  }) {
    if (rows.isEmpty) return 0;
    final columns = _tableColumns(table).toSet();
    final blobColumns = db
        .select('PRAGMA table_info("$table")')
        .where((row) => '${row['type']}'.toUpperCase() == 'BLOB')
        .map((row) => row['name'])
        .toSet();
    var inserted = 0;
    final keys = db
        .select('PRAGMA table_info("$table")')
        .where((column) => (column['pk'] as int) > 0)
        .map((column) => column['name'] as String)
        .toList();
    for (final incoming in rows) {
      if (incoming is! Map)
        throw const AppException('数据包记录格式无效', code: 'DP-001');
      final row = Map<String, dynamic>.from(incoming);
      // Packs from before the rule framework carry no rule binding.
      if (table == 'salary_institutions' &&
          columns.contains('calc_mode') &&
          (legacyFramework || !row.containsKey('calc_mode'))) {
        row['calc_mode'] = 'legacy';
      }
      if (table == 'salary_institutions' && row['id'] is String) {
        final fields = [
          if (columns.contains('calc_mode')) 'calc_mode',
          if (columns.contains('deletion_state')) 'deletion_state',
        ];
        if (fields.isNotEmpty) {
          final current = db.select(
              'SELECT ${fields.join(', ')} FROM salary_institutions WHERE id = ?',
              [row['id']]);
          if (current.isNotEmpty &&
              columns.contains('deletion_state') &&
              current.first['deletion_state'] == 'completed') {
            continue;
          }
          // 旧包或旧设备不能把已经转成规则模式的机构改回旧算法。
          if (current.isNotEmpty &&
              columns.contains('calc_mode') &&
              '${current.first['calc_mode']}' == 'rules') {
            row['calc_mode'] = 'rules';
          }
        }
      }
      if (table == 'salary_records' || table == 'lesson_feedback_records') {
        final mapped = sessionAliases?[row['session_id']];
        if (mapped != null) row['session_id'] = mapped;
      }
      if (table == 'salary_records' &&
          columns.contains('legacy_frozen') &&
          row['session_id'] is String) {
        final frozen = db.select(
            'SELECT calculated_amount, adjusted_amount, is_settled, settled_at, legacy_frozen FROM salary_records WHERE session_id = ?',
            [row['session_id']]);
        if (frozen.isNotEmpty && (frozen.first['legacy_frozen'] as int? ?? 0) == 1) {
          continue;
        }
      }
      if (table == 'tutoring_sessions' &&
          columns.contains('status') &&
          (!row.containsKey('status') ||
              row['status'] == null ||
              '${row['status']}'.trim().isEmpty)) {
        // 060 之前课时 status 有默认值 scheduled。只有旧包格式能确定这一点时才补值。
        if (legacy || (packSchema > 0 && packSchema < 60)) {
          row['status'] = 'scheduled';
        } else {
          throw const AppException('课时缺少状态，无法判断是否已完成，已取消导入',
              code: 'DP-001');
        }
      }
      if (preserveCompletedTutoring &&
          _wouldOverwriteCompletedTutoringData(table, row)) {
        continue;
      }
      if (keepExisting) {
        if (keys.isNotEmpty &&
            keys.every(row.containsKey) &&
            db.select(
                'SELECT 1 FROM "$table" WHERE ${keys.map((key) => '"$key" = ?').join(' AND ')}',
                [for (final key in keys) row[key]]).isNotEmpty) continue;
      }
      // One completed occurrence can have different IDs in two valid packs.
      // Keep the destination identity so its existing dependants stay attached.
      if ((mergeSessions || keepExisting) &&
          table == 'tutoring_sessions' &&
          row['status'] == 'completed' &&
          row['occurrence_key'] is String &&
          (row['occurrence_key'] as String).isNotEmpty) {
        final existing = db.select(
            "SELECT id,class_id FROM tutoring_sessions WHERE status='completed' AND occurrence_key=?",
            [row['occurrence_key']]);
        if (existing.isNotEmpty && existing.first['id'] != row['id']) {
          final sourceId = row['id'];
          if (sourceId is! String ||
              existing.first['class_id'] != row['class_id'] ||
              db.select('SELECT 1 FROM tutoring_sessions WHERE id=?',
                  [sourceId]).isNotEmpty) {
            throw const AppException('同一已完成课程存在冲突的记录或学生关联，已取消合并并保留原数据',
                code: 'DP-001');
          }
          final targetId = existing.first['id'] as String;
          sessionAliases?[sourceId] = targetId;
          if (keepExisting || preserveCompletedTutoring) continue;
          row['id'] = targetId;
        }
      }
      if ((mergeSessions || keepExisting) &&
          [
            'salary_records',
            'lesson_feedback_records',
            'school_agenda_overrides',
            'notification_jobs'
          ].contains(table)) {
        final where = table == 'school_agenda_overrides'
            ? 'source_key=?'
            : table == 'notification_jobs'
                ? "event_type=? AND fire_at=? AND json_extract(payload,'\$.sourceEntityId')=json_extract(?,'\$.sourceEntityId')"
                : 'session_id=?';
        final parameters = table == 'school_agenda_overrides'
            ? [row['source_key']]
            : table == 'notification_jobs'
                ? [
                    row['event_type'],
                    row['fire_at'],
                    _jsonToSql(row['payload'])
                  ]
                : [row['session_id']];
        final existing =
            db.select('SELECT id FROM "$table" WHERE $where', parameters);
        if (existing.isNotEmpty && existing.first['id'] != row['id']) {
          if (keepExisting) continue;
          if (db.select(
              'SELECT 1 FROM "$table" WHERE id=?', [row['id']]).isNotEmpty) {
            throw AppException('导入记录存在冲突的关联（$table），已取消合并并保留原数据',
                code: 'DP-001');
          }
          row['id'] = existing.first['id'];
        }
      }
      final cols = <String>[];
      final values = <Object?>[];
      for (final entry in row.entries) {
        final key = '${entry.key}';
        if (!columns.contains(key)) {
          throw const AppException('数据包包含不支持的字段', code: 'DP-001');
        }
        cols.add('"$key"');
        values.add(_jsonToSql(entry.value,
            legacy: legacy && blobColumns.contains(key)));
      }
      if (cols.isEmpty) continue;
      final placeholders = List.filled(cols.length, '?').join(', ');
      final updates = row.keys.where((key) => !keys.contains(key)).toList();
      final conflict = keys.isEmpty
          ? ''
          : ' ON CONFLICT (${keys.map((key) => '"$key"').join(', ')}) ' +
              (updates.isEmpty
                  ? 'DO NOTHING'
                  : 'DO UPDATE SET ${updates.map((key) => '"$key"=excluded."$key"').join(', ')}');
      db.execute(
        'INSERT INTO "$table" (${cols.join(', ')}) VALUES ($placeholders)$conflict',
        values,
      );
      inserted += 1;
    }
    return inserted;
  }

  String _describeMissingRelations(List<Row> violations) {
    final details = <String>[];
    for (final violation in violations.take(5)) {
      final table = violation['table'] as String;
      final foreignKey = db
          .select('PRAGMA foreign_key_list("$table")')
          .firstWhere((row) => row['id'] == violation['fkid']);
      final column = foreignKey['from'] as String;
      final record = db.select(
          'SELECT "$column" AS missing FROM "$table" WHERE rowid=?',
          [violation['rowid']]);
      final missing = record.isEmpty ? '未知' : '${record.first['missing']}';
      details.add(
          '$table.$column → ${foreignKey['table']}.${foreignKey['to']}；缺失 ID：$missing；记录行号：${violation['rowid']}');
    }
    if (violations.length > details.length)
      details.add('另有 ${violations.length - details.length} 处关联缺失');
    return details.join('\n');
  }

  bool _wouldOverwriteCompletedTutoringData(String table, Map row) {
    if (table == 'tutoring_classes') {
      return db.select(
          "SELECT 1 FROM tutoring_sessions WHERE class_id = ? AND status = 'completed'",
          [row['id']]).isNotEmpty;
    }
    if (table == 'salary_institutions' ||
        table == 'salary_institution_grade_rates') {
      final id =
          table == 'salary_institutions' ? row['id'] : row['institution_id'];
      return db.select(
          "SELECT 1 FROM tutoring_classes c JOIN tutoring_sessions s ON s.class_id=c.id WHERE c.institution_id=? AND s.status='completed'",
          [id]).isNotEmpty;
    }
    if (table == 'tutoring_sessions') {
      final id = row['id'];
      if (id == null) return false;
      return db.select(
        "SELECT 1 FROM tutoring_sessions WHERE id = ? AND status = 'completed'",
        [id],
      ).isNotEmpty;
    }
    if (table == 'salary_records' || table == 'lesson_feedback_records') {
      final sessionId = row['session_id'];
      if (sessionId == null) return false;
      return db.select(
        "SELECT 1 FROM tutoring_sessions WHERE id = ? AND status = 'completed'",
        [sessionId],
      ).isNotEmpty;
    }
    return false;
  }

  Map<String, Object?> _redactExportedRow(
    String table,
    Map<String, Object?> row,
  ) {
    if (table != 'user_preferences') return row;
    final raw = row['llm_settings_json'];
    if (raw is! String || raw.trim().isEmpty) return row;
    return {
      ...row,
      'llm_settings_json': LlmSettings.fromJsonString(raw).toExportJsonString(),
    };
  }

  List<String> _tableColumns(String table) {
    final rows = db.select('PRAGMA table_info("$table")');
    return [for (final row in rows) '${row['name']}'];
  }

  Object? _sqlToJson(Object? value) {
    if (value == null) return null;
    if (value is List<int>) {
      final hex = [
        for (final b in value) b.toRadixString(16).padLeft(2, '0'),
      ].join();
      return {'type': 'bytes', 'hex': hex};
    }
    return value;
  }

  Object? _jsonToSql(Object? value, {bool legacy = false}) {
    if (value == null) return null;
    if (value is bool) return value ? 1 : 0;
    final encoded =
        value is Map && value['type'] == 'bytes' ? value['hex'] : null;
    // Legacy packs did not distinguish text and bytes. Only decode valid hex.
    final hex = encoded ??
        (legacy &&
                value is String &&
                value.startsWith('hex:') &&
                RegExp(r'^(?:[0-9a-fA-F]{2})+$').hasMatch(value.substring(4))
            ? value.substring(4)
            : null);
    if (hex != null) {
      if (hex is! String || !RegExp(r'^(?:[0-9a-fA-F]{2})*$').hasMatch(hex)) {
        throw const AppException('二进制资料格式无效', code: 'DP-001');
      }
      return Uint8List.fromList([
        for (var i = 0; i < hex.length; i += 2)
          int.parse(hex.substring(i, i + 2), radix: 16),
      ]);
    }
    if (value is List || value is Map) return jsonEncode(value);
    return value;
  }

  Map<String, Object?> _exportFiles(DataPackExportOptions options) {
    if (_resourceDir == null) return {};
    final names = <String>[];
    if (options.includeTutoring) names.add('lesson-feedback-curriculum.json');
    if (options.includeSettings && options.includeSkinFiles) {
      final skins = Directory(p.join(_resourceDir!, 'skins'));
      if (skins.existsSync() &&
          FileSystemEntity.typeSync(skins.path, followLinks: false) !=
              FileSystemEntityType.link) {
        names.addAll(skins
            .listSync(followLinks: false)
            .whereType<File>()
            .map((f) => 'skins/${p.basename(f.path)}')
            .where(_isResourceName));
      }
    }
    return {
      for (final name in names)
        if (_safeResourceFile(name).existsSync())
          name: _encodeFile(_safeResourceFile(name).readAsBytesSync())
    };
  }

  Map<String, String> _encodeFile(List<int> bytes) => {
        'base64': base64Encode(bytes),
        'sha256': sha256.convert(bytes).toString()
      };

  Map<String, Uint8List> _decodeFiles(Object? raw) {
    if (raw == null) return {};
    if (raw is! Map) throw const AppException('附件清单无效', code: 'DP-001');
    final result = <String, Uint8List>{};
    for (final entry in raw.entries) {
      final name = '${entry.key}';
      if (!_isResourceName(name)) {
        throw const AppException('附件路径无效', code: 'DP-001');
      }
      final item = entry.value;
      if (item is! Map || item['base64'] is! String) {
        throw const AppException('附件格式无效', code: 'DP-001');
      }
      final bytes = base64Decode(item['base64'] as String);
      if (sha256.convert(bytes).toString() != item['sha256']) {
        throw const AppException('附件校验失败', code: 'DP-001');
      }
      result[name] = bytes;
    }
    return result;
  }

  bool _isResourceName(String name) =>
      name == 'lesson-feedback-curriculum.json' ||
      RegExp(r'^skins/[A-Za-z0-9_.-]+\.(png|jpg|jpeg|webp)$',
              caseSensitive: false)
          .hasMatch(name);

  File _safeResourceFile(String name) {
    final root = _resourceDir!;
    final file = File(p.joinAll([root, ...name.split('/')]));
    if (!p.isWithin(p.absolute(root), p.absolute(file.path))) {
      throw const AppException('附件路径无效', code: 'DP-001');
    }
    for (final path in [root, file.parent.path, file.path]) {
      if (FileSystemEntity.typeSync(path, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const AppException('附件目录不能是链接', code: 'DP-001');
      }
    }
    return file;
  }
}
