import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration_api.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/conversion_reward_service.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/update_version.dart';

/// 回退写入的原因（D18、学生移动记录的反向事件）。服务器 rule-migration.mjs 的 ROLLBACK_REASON 与之相同。
const rollbackReason = '回退到旧算法';

/// 回退会改写的同步表：迁移的同一批表加上旧薪资记录（旧代码重算的结果随回退一起提交）。
const rollbackTables = [...migrationTables, 'salary_records'];

enum RollbackChoice {
  revert('改回旧算法'),
  keep('保持原账不变');

  const RollbackChoice(this.label);
  final String label;
}

/// 可以回退的机构（由迁移切换、迁移备份中有切换前的机构资料）。
class RollbackInstitution {
  RollbackInstitution({
    required this.id,
    required this.name,
    required this.status,
    required this.effectivePath,
    required this.effectiveFrom,
    required this.switchOperationId,
    required this.groupId,
  });
  final String id;
  final String name;

  /// active 或 partial_rollback（再次回退时把保留项也改回）。
  final String status;
  final String effectivePath;
  final String effectiveFrom;
  final String switchOperationId;
  final String? groupId;
}

class RollbackScope {
  RollbackScope(this.institutions, this.rulesOnly, this.groups);

  final List<RollbackInstitution> institutions;

  /// 切换后新建、只绑定规则包、没有旧算法配置的机构：无法回到旧算法，继续按规则包计算（D15 例外）。
  final List<({String id, String name})> rulesOnly;

  /// 计薪组 → 成员机构（当前所属）。涉及共享计薪组时必须整组回退。
  final Map<String, ({String name, Set<String> members})> groups;

  RollbackInstitution? byId(String id) => institutions.where((i) => i.id == id).firstOrNull;

  /// 选中的机构加上同组的全部成员；组内有不能回退的机构时返回原因，不能只回退其中一部分。
  ({Set<String> institutions, Set<String> groups, String? blocked}) closeOver(Set<String> selected) {
    final out = {...selected};
    final groupIds = <String>{};
    String? blocked;
    var changed = true;
    while (changed) {
      changed = false;
      for (final id in [...out]) {
        final group = byId(id)?.groupId;
        if (group == null || !groups.containsKey(group) || !groupIds.add(group)) continue;
        for (final member in groups[group]!.members) {
          if (byId(member) == null) {
            final name = rulesOnly.where((r) => r.id == member).firstOrNull?.name ?? member;
            blocked = '计薪组「${groups[group]!.name}」中的「$name」是切换后新建、只按规则包计算的机构，不能回退；'
                '整组回退会造成组级金额残缺，请先把它移出该计薪组';
          } else if (out.add(member)) {
            changed = true;
          }
        }
      }
    }
    return (institutions: out, groups: groupIds, blocked: blocked);
  }
}

/// 回退范围内已结算、已锁定的新框架金额（D18）：按课次、权益或期间逐项列出新旧差额，由用户选择。
class RollbackItem {
  RollbackItem({
    required this.kind,
    required this.sourceId,
    required this.scope,
    required this.scopeId,
    required this.periodKey,
    required this.entryIds,
    required this.newFen,
  });

  /// session / obligation / period。
  final String kind;
  final String sourceId;
  final String scope;
  final String scopeId;
  final String? periodKey;
  final List<String> entryIds;
  final int newFen;
  int legacyFen = 0;
  String? date;
  RollbackChoice choice = RollbackChoice.revert;

  String get key => '$kind:$sourceId';
  int get diffFen => legacyFen - newFen;

  Map<String, Object?> toDecision() => {
        'kind': kind,
        'sourceId': sourceId,
        'choice': choice.name,
        if (choice == RollbackChoice.revert) 'legacyFen': legacyFen,
      };

  Map<String, Object?> toJson() => {
        'kind': kind,
        'sourceId': sourceId,
        'scopeId': scopeId,
        if (periodKey != null) 'periodKey': periodKey,
        if (date != null) 'date': date,
        'entries': entryIds,
        'new': migrationYuan(newFen),
        'legacy': migrationYuan(legacyFen),
        'choice': choice.name,
      };
}

/// 生效日起每节课用旧代码重算后与迁移备份核对的一行（15.4 第一行）。
class RollbackCheck {
  RollbackCheck({
    required this.sessionId,
    required this.institutionId,
    required this.date,
    required this.backupFen,
    required this.legacyFen,
    required this.changedAfterSwitch,
  });
  final String sessionId;
  final String institutionId;
  final String date;

  /// 切换时迁移备份（服务器快照）中的旧金额；切换后才记的课为 null。
  final int? backupFen;
  final int legacyFen;
  final bool changedAfterSwitch;

  bool get matches => backupFen == null || backupFen == legacyFen;

  Map<String, Object?> toJson() => {
        'sessionId': sessionId,
        'institutionId': institutionId,
        'date': date,
        'backup': backupFen == null ? null : migrationYuan(backupFen!),
        'legacy': migrationYuan(legacyFen),
        'diff': migrationYuan(legacyFen - (backupFen ?? 0)),
        'reason': changedAfterSwitch ? '切换后改过这节课（时长、状态或时间），金额随之变化' : '切换后没有改动，但旧代码重算结果与迁移备份不同，请排查',
      };
}

class RollbackResult {
  final checks = <RollbackCheck>[];
  final items = <RollbackItem>[];
  final warnings = <String>[];
  int inScope = 0;
  int addedAfterSwitch = 0;
  int restoredSessions = 0;
  int reversedEvents = 0;
  int stopEvents = 0;
  int groupStopEvents = 0;
  int legacyV0Invalidated = 0;
  int markersRestored = 0;

  /// 旧算法为已兑现的转化奖励另记的奖励课节数（选择保留原账的在确认时去掉）。
  int rewardLessons = 0;
  int legacyFen = 0;
  int retainedFieldValues = 0;
  int retainedUserPackages = 0;
  int obligationsRetired = 0;
  Set<String> institutions = {};
  Set<String> groups = {};
  List<RollbackCheck> get mismatches => [for (final c in checks) if (!c.matches) c];
  bool get partial => items.any((i) => i.choice == RollbackChoice.keep);
  List<RollbackItem> get kept => [for (final i in items) if (i.choice == RollbackChoice.keep) i];
}

typedef SnapshotTables = Map<String, List<Map<String, Object?>>>;

/// 回退到旧算法（方案 15.4、D15、D18）：在独立副本上按迁移前快照与迁移备份恢复、追加反向记录、用旧代码重算，
/// 真实资料只在服务器原子确认后由回执一次性写入（与迁移助手相同的协议）。
class RuleRollbackService {
  RuleRollbackService({
    required this.real,
    required this.copy,
    this.pristine,
    this.snapshots = const {},
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Database real;
  final Database copy;
  final Database? pristine;

  /// 切换操作 ID → 迁移前快照中的表（服务器保存的加密快照，换设备后仍可取回，D61）。
  final Map<String, SnapshotTables> snapshots;
  final DateTime Function() _now;

  String get _nowIso => _now().toUtc().toIso8601String();
  String get timezone => RulesFramework(copy, now: _now).accountTimezone;

  static Map<String, Object?> _row(Row r) => Map<String, Object?>.of(r);

  static Map<String, Object?> _decode(Object? text) {
    try {
      final v = jsonDecode(text as String? ?? '{}');
      return v is Map ? v.cast<String, Object?>() : <String, Object?>{};
    } catch (_) {
      return <String, Object?>{};
    }
  }

  static String _id() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  String? _localDate(Object? actualStart, Object? scheduledAt) {
    final utc = normalizeSalaryUtc(actualStart ?? scheduledAt);
    return utc == null ? null : salaryLocalParts(utc, timezone).date;
  }

  /// 解密后的迁移前快照（rule_migration.dart buildSnapshot 的格式）。
  static SnapshotTables decodeSnapshot(List<int> opened) {
    final json = jsonDecode(utf8.decode(gzip.decode(opened)));
    if (json is! Map || json['format'] != 'ttm-migration-snapshot-v1') throw const FormatException('不是迁移前快照');
    return {
      for (final e in (json['tables'] as Map).entries)
        e.key as String: [for (final r in e.value as List) (r as Map).cast<String, Object?>()]
    };
  }

  /// 回退需要的快照密钥：账号迁移状态 details.snapshotKeys（每次切换一份），兼容只有 details.snapshot 的状态。
  static Map<String, String> snapshotKeys(Database db) {
    final rows = db.select("SELECT migration_operation_id, details FROM rule_migration_state WHERE scope_type = 'account'");
    if (rows.isEmpty) return const {};
    final details = _decode(rows.first['details']);
    final out = <String, String>{};
    for (final e in ((details['snapshotKeys'] as Map?) ?? const {}).entries) {
      if (e.value is Map && (e.value as Map)['key'] is String) out[e.key as String] = (e.value as Map)['key'] as String;
    }
    return out;
  }

  /// 取回各机构切换时的迁移前快照并解密（换设备回退也走这条路）。
  static Future<Map<String, SnapshotTables>> fetchSnapshots(
      Database db, RuleMigrationApi api, Iterable<String> switchOperationIds) async {
    final keys = snapshotKeys(db);
    final legacyKey = () {
      final rows = db.select("SELECT details FROM rule_migration_state WHERE scope_type = 'account'");
      final snap = rows.isEmpty ? null : _decode(rows.first['details'])['snapshot'];
      return snap is Map ? snap : null;
    }();
    final out = <String, SnapshotTables>{};
    for (final op in switchOperationIds.toSet()) {
      final remote = await api.downloadBackup(op);
      final key = keys[op] ?? (legacyKey?['keyId'] == remote['keyId'] ? legacyKey!['key'] as String? : null);
      if (key == null) throw AppException('没有找到切换操作 $op 的快照密钥，无法使用服务器保存的迁移前快照');
      final opened = MigrationSnapshotCipher.open(base64Decode(key), base64Decode(remote['data'] as String));
      out[op] = decodeSnapshot(opened);
    }
    return out;
  }

  // ---------------------------------------------------------------- 范围

  static RollbackScope scope(Database db) {
    final names = {for (final r in db.select('SELECT id, name FROM salary_institutions')) r['id'] as String: r['name'] as String? ?? ''};
    final eligible = rollbackableInstitutions(db).toSet();
    final institutions = <RollbackInstitution>[];
    for (final r in db.select("SELECT s.*, i.calculation_group_id FROM rule_migration_state s JOIN salary_institutions i ON i.id = s.scope_id "
        "WHERE s.scope_type = 'institution' ORDER BY s.scope_id")) {
      final id = r['scope_id'] as String;
      if (!eligible.contains(id)) continue;
      final details = _decode(r['details']);
      final switchOp = r['status'] == 'partial_rollback'
          ? details['switchOperationId'] as String? ?? r['migration_operation_id'] as String
          : r['migration_operation_id'] as String;
      institutions.add(RollbackInstitution(
        id: id,
        name: names[id] ?? id,
        status: r['status'] as String,
        effectivePath: r['effective_path'] as String? ?? 'initial',
        effectiveFrom: r['effective_from'] as String? ?? initialMigrationEffectiveDate,
        switchOperationId: switchOp,
        groupId: r['calculation_group_id'] as String?,
      ));
    }
    final rulesOnly = [
      for (final r in db.select("SELECT id, name FROM salary_institutions WHERE calc_mode = 'rules' ORDER BY name, id"))
        if (!eligible.contains(r['id'])) (id: r['id'] as String, name: r['name'] as String? ?? '')
    ];
    final groups = <String, ({String name, Set<String> members})>{};
    for (final g in db.select('SELECT id, name FROM salary_calculation_groups')) {
      final members = {
        for (final r in db.select('SELECT id FROM salary_institutions WHERE calculation_group_id = ?', [g['id']])) r['id'] as String
      };
      if (members.isNotEmpty) groups[g['id'] as String] = (name: g['name'] as String? ?? '', members: members);
    }
    return RollbackScope(institutions, rulesOnly, groups);
  }

  /// 与服务器 frozenRollbackItems 相同：有效的、已结算或所在期间已锁定的新框架账本记录。
  List<RollbackItem> frozenItems(Set<String> institutions, Set<String> groups) {
    final ledger = [for (final r in real.select('SELECT * FROM salary_ledger_entries ORDER BY id')) _row(r)];
    final reversed = {for (final e in ledger) if (e['reverses_entry_id'] != null) e['reverses_entry_id']};
    final locked = {
      for (final r in real.select("SELECT scope_id, period_key FROM salary_period_records WHERE status IN ('locked', 'settled')"))
        '${r['scope_id']}\u0000${r['period_key']}'
    };
    final items = <String, RollbackItem>{};
    final entries = <String, List<Map<String, Object?>>>{};
    for (final e in ledger) {
      if (e['entry_kind'] == 'reversal' || reversed.contains(e['id']) || e['source_type'] == 'migration') continue;
      final inScope = e['calculation_scope'] == 'group' ? groups.contains(e['scope_id']) : institutions.contains(e['scope_id']);
      final frozen = e['status'] == 'settled' || (e['period_key'] != null && locked.contains('${e['scope_id']}\u0000${e['period_key']}'));
      if (!inScope || !frozen) continue;
      final kind = e['source_type'] == 'session' || e['source_type'] == 'obligation' ? e['source_type'] as String : 'period';
      final sourceId = kind == 'period' ? '${e['scope_id']}|${e['period_key']}' : e['source_id'] as String;
      entries.putIfAbsent('$kind:$sourceId', () => []).add(e);
    }
    for (final MapEntry(:key, :value) in entries.entries) {
      final first = value.first;
      final kind = key.substring(0, key.indexOf(':'));
      items[key] = RollbackItem(
        kind: kind,
        sourceId: key.substring(key.indexOf(':') + 1),
        scope: first['calculation_scope'] as String,
        scopeId: first['scope_id'] as String,
        periodKey: first['period_key'] as String?,
        entryIds: [for (final e in value) e['id'] as String],
        newFen: value.fold<int>(0, (s, e) => s + (e['amount_fen'] as int)),
      );
    }
    return items.values.toList()..sort((a, b) => a.key.compareTo(b.key));
  }

  // ---------------------------------------------------------------- 副本上的回退

  /// 切换前的原始资料：优先取服务器快照，快照中没有时取同步的迁移备份 rule_migration_backup。
  ({Map<String, Object?>? Function(String table, String id) row, int? Function(String sessionId) fen, List<String> mismatches})
      _originals(Map<String, RollbackInstitution> selected) {
    final ops = {for (final i in selected.values) i.switchOperationId};
    final snap = <String, Map<String, Map<String, Object?>>>{};
    for (final op in ops) {
      for (final e in (snapshots[op] ?? const <String, List<Map<String, Object?>>>{}).entries) {
        final byId = snap.putIfAbsent(e.key, () => {});
        for (final r in e.value) {
          final id = e.key == 'salary_records' ? r['session_id'] : r['id'];
          if (id is String) byId.putIfAbsent(id, () => r);
        }
      }
    }
    final backup = <String, Map<String, Map<String, Object?>>>{};
    for (final r in copy.select('SELECT * FROM rule_migration_backup WHERE migration_operation_id IN (${ops.map((_) => '?').join(',')})',
        [...ops])) {
      final payload = _decode(r['payload']);
      final type = r['entity_type'] as String;
      final id = type == 'salary_record' ? payload['session_id'] : r['entity_id'];
      if (id is String) backup.putIfAbsent(type, () => {})[id] = payload;
    }
    // 迁移备份与服务器快照核对：两者应来自切换时的同一份资料。
    final mismatches = <String>[];
    if (snap.isNotEmpty) {
      for (final (type, table) in const [('institution', 'salary_institutions'), ('session', 'tutoring_sessions'), ('salary_record', 'salary_records')]) {
        for (final e in (backup[type] ?? const <String, Map<String, Object?>>{}).entries) {
          final s = snap[table]?[e.key];
          final columns = type == 'salary_record' ? const ['calculated_amount', 'adjusted_amount'] : const ['institution_id', 'calc_mode', 'status'];
          if (s == null || columns.any((c) => '${s[c]}' != '${e.value[c]}')) mismatches.add('$type:${e.key}');
        }
      }
    }
    Map<String, Object?>? row(String table, String id) {
      if (snap.isNotEmpty) return snap[table]?[id];
      return backup[switch (table) { 'salary_institutions' => 'institution', 'tutoring_sessions' => 'session', _ => table }]?[id];
    }

    int? fen(String sessionId) {
      final r = snap.isNotEmpty ? (snap['salary_records']?[sessionId]) : (backup['salary_record']?[sessionId]);
      if (r == null) return null;
      return (((r['adjusted_amount'] ?? r['calculated_amount']) as num? ?? 0) * 100).round();
    }

    return (row: row, fen: fen, mismatches: mismatches);
  }

  /// 在副本上完成回退（方案 15.4 的表格逐项）。[items] 为 [frozenItems] 的结果，用户的选择可在之后改，
  /// 选择只影响 [finalize] 写入的状态与提交给服务器的选择。
  RollbackResult applyToCopy({
    required Set<String> institutions,
    required Set<String> groups,
    required List<RollbackItem> items,
    required String operationId,
  }) {
    throw const AppException('旧机构已退出，不能回退到旧算法');
    final scope = RuleRollbackService.scope(copy);
    final selected = {for (final id in institutions) id: scope.byId(id) ?? (throw AppException('机构 $id 不能回退'))};
    final closure = scope.closeOver(institutions);
    if (closure.blocked != null) throw AppException(closure.blocked!);
    if (!closure.institutions.containsAll(institutions) || closure.institutions.length != institutions.length) {
      throw const AppException('涉及共享计薪组时必须整组回退，请同时选择组内的全部机构');
    }
    final result = RollbackResult()
      ..institutions = institutions
      ..groups = groups
      ..items.addAll(items);
    final originals = _originals(selected);
    for (final m in originals.mismatches) {
      result.warnings.add('迁移备份与服务器快照不一致：$m（以服务器快照为准）');
    }
    final stamp = _nowIso;
    final frozenSessions = {for (final i in items) if (i.kind == 'session') i.sourceId};
    String? fromOf(String inst) => selected[inst]?.effectiveFrom;

    copy.execute('BEGIN');
    try {
      // 1. 学生归类：切换生效日以后、涉及回退机构、没有被反向的移动，按时间倒序、同一批次一起追加反向记录（D56）。
      final reversedIds = {
        for (final r in copy.select("SELECT reverses_event_id FROM student_institution_events WHERE kind = 'reverse'"))
          r['reverses_event_id']
      };
      final moves = [
        for (final r in copy.select("SELECT * FROM student_institution_events WHERE kind = 'move' ORDER BY created_at DESC, id DESC"))
          if (!reversedIds.contains(r['id']) &&
              ((selected.containsKey(r['from_institution_id']) &&
                      (r['effective_from'] as String).compareTo(fromOf(r['from_institution_id'] as String)!) >= 0) ||
                  (selected.containsKey(r['to_institution_id']) &&
                      (r['effective_from'] as String).compareTo(fromOf(r['to_institution_id'] as String)!) >= 0)))
            _row(r)
      ];
      final byOperation = <String, List<Map<String, Object?>>>{};
      for (final m in moves) {
        byOperation.putIfAbsent(m['operation_id'] as String, () => []).add(m);
      }
      for (final batch in byOperation.values) {
        for (final m in batch) {
          final restored = <Map<String, Object?>>[];
          final keptHere = <String>[];
          for (final c in (jsonDecode(m['session_changes'] as String? ?? '[]') as List).cast<Map>()) {
            final sessionId = c['sessionId'] as String;
            if (frozenSessions.contains(sessionId)) {
              keptHere.add(sessionId);
              continue;
            }
            final current = copy.select('SELECT institution_id, completion_snapshot FROM tutoring_sessions WHERE id = ?', [sessionId]);
            if (current.isEmpty) continue;
            final snap = _decode(current.first['completion_snapshot']);
            final fromGrade = c['fromGradeLevel'] as String?;
            if (fromGrade != null && current.first['completion_snapshot'] != null) snap['gradeLevel'] = fromGrade;
            copy.execute('UPDATE tutoring_sessions SET institution_id = ?, completion_snapshot = ? WHERE id = ?', [
              c['fromInstitutionId'],
              current.first['completion_snapshot'] == null ? null : jsonEncode(snap),
              sessionId,
            ]);
            restored.add({
              'sessionId': sessionId,
              'fromInstitutionId': current.first['institution_id'],
              'toInstitutionId': c['fromInstitutionId'],
              if (fromGrade != null) 'fromGradeLevel': c['toGradeLevel'],
              if (fromGrade != null) 'toGradeLevel': fromGrade,
            });
          }
          copy.execute('UPDATE tutoring_classes SET institution_id = ?, grade_level = ? WHERE id = ?',
              [m['from_institution_id'], m['from_grade_level'], m['student_id']]);
          copy.execute(
              'INSERT INTO student_institution_events (id, operation_id, kind, reverses_event_id, student_id, from_institution_id, '
              'to_institution_id, from_grade_level, to_grade_level, effective_from, effective_timezone, mode, session_changes, '
              "kept_session_ids, include_settled, reason, created_at) VALUES (?,?,'reverse',?,?,?,?,?,?,?,?,?,?,?,0,?,?)",
              [
                _id(), operationId, m['id'], m['student_id'], m['to_institution_id'],
                // 原来没有机构（议价学生）时以空字符串表示「不归属机构」。
                m['from_institution_id'] ?? '', m['to_grade_level'], m['from_grade_level'], m['effective_from'],
                m['effective_timezone'], m['mode'], jsonEncode(restored), jsonEncode(keptHere), rollbackReason, stamp,
              ]);
          result.reversedEvents++;
        }
      }

      // 2. 课次所属机构按迁移前快照逐课恢复（D39 补记的机构、迁移中改记的课），不用学生当前机构覆盖历史。
      final inScope = <String>[];
      for (final r in copy.select(
          "SELECT s.*, COALESCE(NULLIF(s.institution_id, ''), NULLIF(c.institution_id, ''), 'inst-default') AS _inst "
          'FROM tutoring_sessions s LEFT JOIN tutoring_classes c ON c.id = s.class_id')) {
        final id = r['id'] as String;
        final original = originals.row('tutoring_sessions', id);
        final originalInst = original == null
            ? null
            : (original['institution_id'] as String?)?.isNotEmpty == true
                ? original['institution_id'] as String
                : null;
        final inst = selected.containsKey(r['_inst']) ? r['_inst'] as String : (selected.containsKey(originalInst) ? originalInst : null);
        if (inst == null) continue;
        final date = _localDate(r['actual_start'], r['scheduled_at']);
        if (date == null || date.compareTo(fromOf(inst)!) < 0) {
          // 生效日以前：切换时补记的 legacy-v0 未被账本引用，标记失效（15.4）；金额本来就由旧代码计算。
          final snap = _decode(r['completion_snapshot']);
          final mark = snap['ruleSnapshot'];
          if (mark is Map && mark['engine'] == 'legacy-v0' && mark['invalidatedBy'] == null) {
            snap['ruleSnapshot'] = {...mark, 'invalidatedBy': operationId};
            copy.execute('UPDATE tutoring_sessions SET completion_snapshot = ? WHERE id = ?', [jsonEncode(snap), id]);
            result.legacyV0Invalidated++;
          }
        } else {
          inScope.add(id);
          if (original == null) result.addedAfterSwitch++;
        }
        if (original != null && !frozenSessions.contains(id) && r['institution_id'] != original['institution_id']) {
          copy.execute('UPDATE tutoring_sessions SET institution_id = ? WHERE id = ?', [original['institution_id'], id]);
          result.restoredSessions++;
        }
      }
      result.inScope = inScope.length;

      // 3. 机构：恢复切换前的旧算法配置与计算模式；名称、计薪组、可见性沿用现在的。
      final columns = {for (final c in copy.select('PRAGMA table_info(salary_institutions)')) c['name'] as String};
      const keepColumns = {'id', 'name', 'created_at', 'updated_at', 'calculation_group_id', 'user_visible', 'calc_mode'};
      for (final inst in selected.values) {
        final original = originals.row('salary_institutions', inst.id);
        final restore = {
          if (original != null)
            for (final e in original.entries)
              if (columns.contains(e.key) && !keepColumns.contains(e.key)) e.key: e.value
        };
        copy.execute(
            "UPDATE salary_institutions SET calc_mode = 'legacy', updated_at = ?${restore.keys.map((c) => ', "$c" = ?').join()} WHERE id = ?",
            [stamp, ...restore.values, inst.id]);
        for (final g in copy.select('SELECT grade_level, grade_label, hourly_rate FROM salary_institution_grade_rates WHERE institution_id = ?', [inst.id])) {
          final had = snapshots[inst.switchOperationId]?['salary_institution_grade_rates']
              ?.any((o) => o['institution_id'] == inst.id && o['grade_level'] == g['grade_level']);
          if (had == false && ((g['hourly_rate'] as num?) ?? 0) == 0) {
            result.warnings.add('「${inst.name}」的年级「${g['grade_label']}」是切换后新增的，没有旧算法价格（按 0 元计），回退后请在机构设置中补上');
          }
        }
        for (final o in snapshots[inst.switchOperationId]?['salary_institution_grade_rates'] ?? const <Map<String, Object?>>[]) {
          if (o['institution_id'] != inst.id) continue;
          copy.execute(
              'UPDATE salary_institution_grade_rates SET hourly_rate = ?, trial_rate = ?, conversion_reward_hours = ? '
              'WHERE institution_id = ? AND grade_level = ?',
              [o['hourly_rate'], o['trial_rate'], o['conversion_reward_hours'], inst.id, o['grade_level']]);
        }
      }

      // 4. 规则修订：追加回退生效事件逐个停用有效事件（同一阶段、同一生效日），历史修订保留（D27）。
      result.stopEvents = _appendStops('institution_rule_effective_events', 'institution_id', selected.keys.toSet(), stamp);
      result.groupStopEvents = _appendStops('salary_group_rule_effective_events', 'group_id', groups, stamp);

      // 5. 规则模式下记的转化（只有结构化记录）补回旧备注标记，旧代码据此发放或不发奖励。
      _restoreConversionMarkers(selected.keys.toSet(), items);
      result.markersRestored = _markersRestored;
      // 5b. 已兑现的转化奖励：旧算法在触发课次另记一节奖励课（与旧版行为相同），试听备注标为「奖励已发」。
      //     D18 选择保留原账的兑现在 finalize 时去掉这节奖励课（金额以保留的原账为准），改回的标为已结算。
      _rewardLessons = _legacyRewardLessons(selected.keys.toSet());
      result.rewardLessons = _rewardLessons.length;

      // 6. 生效日起的全部课次用旧代码重新计算（含切换后新记、改过的课）。
      final repo = AgendaRepository(copy, salaryWritePolicy: OfficialSalaryWritePolicy(copy));
      withSalaryConsistency(repo, stamp, () {
        for (final id in inScope) {
          final session = repo.sessionById(id);
          final cls = session == null ? null : repo.classById(session.classId);
          if (session == null || cls == null) continue;
          syncSessionSalaryRecord(repo: repo, session: session, tutoringClass: cls, nowIso: stamp);
        }
      });
      // 新框架已结算的课在旧薪资记录上同样标为已结算（两种选择都是；改回时差额由旧算法调整记录体现）。
      for (final id in frozenSessions) {
        copy.execute('UPDATE salary_records SET is_settled = 1, settled_at = ? WHERE session_id = ? AND is_settled = 0', [stamp, id]);
      }

      // 7. 与迁移备份核对；D18 各项的旧算法金额。
      final legacy = {
        for (final r in copy.select('SELECT session_id, calculated_amount, adjusted_amount FROM salary_records'))
          r['session_id'] as String: (((r['adjusted_amount'] ?? r['calculated_amount']) as num? ?? 0) * 100).round()
      };
      for (final id in inScope) {
        final r = copy.select(
            "SELECT s.*, COALESCE(NULLIF(s.institution_id, ''), NULLIF(c.institution_id, ''), 'inst-default') AS _inst "
            'FROM tutoring_sessions s LEFT JOIN tutoring_classes c ON c.id = s.class_id WHERE s.id = ?',
            [id]).first;
        if (r['status'] != 'completed') continue;
        final original = originals.row('tutoring_sessions', id);
        final fen = legacy[id] ?? 0;
        result.legacyFen += fen;
        final changed = original != null &&
            const ['status', 'duration_minutes', 'actual_start', 'scheduled_at', 'lesson_type', 'class_id']
                .any((c) => '${original[c]}' != '${r[c]}');
        result.checks.add(RollbackCheck(
            sessionId: id,
            institutionId: r['_inst'] as String,
            date: _localDate(r['actual_start'], r['scheduled_at']) ?? '',
            backupFen: original == null ? null : originals.fen(id) ?? 0,
            legacyFen: fen,
            changedAfterSwitch: changed));
      }
      final overtime = _legacyOvertime(repo);
      for (final item in items) {
        switch (item.kind) {
          case 'session':
            item.legacyFen = legacy[item.sourceId] ?? 0;
            final s = copy.select('SELECT actual_start, scheduled_at FROM tutoring_sessions WHERE id = ?', [item.sourceId]);
            item.date = s.isEmpty ? null : _localDate(s.first['actual_start'], s.first['scheduled_at']);
          case 'period':
            final key = item.periodKey ?? '';
            final month = RegExp(r'^\d{4}-\d{2}').hasMatch(key) ? key.substring(0, 7) : null;
            item.legacyFen = month == null ? 0 : (overtime[item.scopeId]?[month] ?? 0);
          default:
            final reward = _rewardLessons[item.sourceId];
            item.legacyFen = reward == null ? 0 : legacy[reward.session['id']] ?? 0;
            final at = item.sourceId.indexOf('@lesson:');
            final s = at < 0
                ? const <Row>[]
                : copy.select('SELECT actual_start, scheduled_at FROM tutoring_sessions WHERE id = ?',
                    [item.sourceId.substring(at + '@lesson:'.length)]);
            item.date = s.isEmpty ? null : _localDate(s.first['actual_start'], s.first['scheduled_at']);
        }
      }

      // 8. 保留但不再参与计算的资料（它们是资料，不是计算结果）。
      result.retainedFieldValues = copy.select('SELECT count(*) n FROM custom_field_values').first['n'] as int;
      result.retainedUserPackages = copy.select('SELECT count(*) n FROM user_rule_packages').first['n'] as int;
      result.obligationsRetired = copy.select(
          "SELECT count(*) n FROM salary_obligations WHERE status = 'active' AND institution_id IN (${selected.keys.map((_) => '?').join(',')})",
          [...selected.keys]).first['n'] as int;

      // 9. 回退备份：本次改动的已结算/已锁定账本记录与课次原值，供审计与再次回退。
      final original = {for (final r in real.select('SELECT * FROM tutoring_sessions')) r['id'] as String: _row(r)};
      void backup(String type, String id, String? inst, Map<String, Object?> payload) => copy.execute(
          'INSERT OR IGNORE INTO rule_migration_backup (id, migration_operation_id, entity_type, entity_id, institution_id, payload, created_at) '
          'VALUES (?,?,?,?,?,?,?)',
          ['$operationId:$type:$id', operationId, type, id, inst, jsonEncode(payload), stamp]);
      for (final item in items) {
        for (final e in real.select('SELECT * FROM salary_ledger_entries WHERE id IN (${item.entryIds.map((_) => '?').join(',')})', item.entryIds)) {
          backup('ledger_entry', e['id'] as String, item.scope == 'institution' ? item.scopeId : null, _row(e));
        }
      }
      for (final r in copy.select('SELECT * FROM tutoring_sessions')) {
        final before = original[r['id']];
        if (before != null && jsonEncode(before) != jsonEncode(_row(r))) {
          backup('session', r['id'] as String, null, before);
        }
      }
      copy.execute('COMMIT');
    } catch (_) {
      copy.execute('ROLLBACK');
      rethrow;
    }
    return result;
  }

  int _appendStops(String table, String ownerColumn, Set<String> owners, String stamp) {
    if (owners.isEmpty) return 0;
    final superseded = {
      for (final r in copy.select('SELECT supersedes_event_id FROM "$table" WHERE supersedes_event_id IS NOT NULL')) r['supersedes_event_id']
    };
    var count = 0;
    for (final e in copy.select('SELECT * FROM "$table" WHERE "$ownerColumn" IN (${owners.map((_) => '?').join(',')}) ORDER BY effective_from, id',
        [...owners])) {
      if (superseded.contains(e['id']) || e['kind'] == 'stop') continue;
      copy.execute(
          'INSERT INTO "$table" (id, "$ownerColumn", stage, kind, revision_id, effective_from, effective_timezone, supersedes_event_id, '
          "reason, created_at) VALUES (?,?,?,'stop',NULL,?,?,?,?,?)",
          [_id(), e[ownerColumn], e['stage'], e['effective_from'], e['effective_timezone'], e['id'], rollbackReason, stamp]);
      count++;
    }
    return count;
  }

  int _markersRestored = 0;

  /// 回退中旧算法为已兑现的转化奖励另记的奖励课：兑现来源 ID → 创建时的课次与薪资记录行（finalize 按 D18 选择保留或去掉）。
  Map<String, ({String trialId, Map<String, Object?> session, Map<String, Object?>? record})> _rewardLessons = {};

  Map<String, ({String trialId, Map<String, Object?> session, Map<String, Object?>? record})> _legacyRewardLessons(Set<String> institutions) {
    final ledger = [for (final r in real.select("SELECT * FROM salary_ledger_entries WHERE source_type = 'obligation'")) _row(r)];
    final reversed = {for (final e in ledger) if (e['reverses_entry_id'] != null) e['reverses_entry_id']};
    final sources = {
      for (final e in ledger)
        if (e['entry_kind'] != 'reversal' && !reversed.contains(e['id']) && institutions.contains(e['scope_id'])) e['source_id'] as String
    }.toList()
      ..sort();
    final repo = AgendaRepository(copy, salaryWritePolicy: OfficialSalaryWritePolicy(copy));
    final out = <String, ({String trialId, Map<String, Object?> session, Map<String, Object?>? record})>{};
    for (final sourceId in sources) {
      final at = sourceId.indexOf('@lesson:');
      if (at < 0) continue;
      final obligation = copy.select('SELECT student_id, source_event_id, unit, total_value FROM salary_obligations WHERE id = ?',
          [sourceId.substring(0, at)]).firstOrNull;
      final source = obligation?['source_event_id'] as String?;
      if (obligation == null || source == null || !source.startsWith('conv:')) continue;
      final trigger = copy.select('SELECT actual_start, scheduled_at FROM tutoring_sessions WHERE id = ?',
          [sourceId.substring(at + '@lesson:'.length)]).firstOrNull;
      if (trigger == null) continue;
      final classId = obligation['student_id'] as String;
      final trialId = source.substring('conv:'.length);
      // 之前部分回退时为保留原账标了「奖励已发」、再次切换后又由规则兑现的：按权益课时恢复待发，旧算法另记奖励课。
      final notes = copy.select('SELECT notes FROM tutoring_sessions WHERE id = ?', [trialId]).firstOrNull?['notes'] as String? ?? '';
      final hours = double.tryParse('${obligation['total_value']}');
      if (isTrialConversionRewardGranted(notes) && obligation['unit'] == 'hours' && hours != null && hours > 0) {
        copy.execute('UPDATE tutoring_sessions SET notes = ? WHERE id = ?',
            [appendTrialConversionMarker(notes, classId, pendingRewardHours: hours), trialId]);
      }
      final before = {for (final r in copy.select('SELECT id FROM tutoring_sessions WHERE class_id = ?', [classId])) r['id']};
      final granted = grantOnePendingConversionReward(
          repo: repo,
          clock: FixedAppClock(_now()),
          classId: classId,
          anchorAt: (trigger['actual_start'] ?? trigger['scheduled_at']) as String,
          trialSessionId: trialId);
      if (!granted) continue;
      final created = copy
          .select('SELECT * FROM tutoring_sessions WHERE class_id = ?', [classId])
          .where((r) => !before.contains(r['id']))
          .firstOrNull;
      if (created == null) continue;
      final record = copy.select('SELECT * FROM salary_records WHERE session_id = ?', [created['id']]).firstOrNull;
      out[sourceId] = (trialId: trialId, session: _row(created), record: record == null ? null : _row(record));
    }
    return out;
  }

  /// 按 D18 选择处理回退时另记的奖励课：保留原账 → 去掉（旧算法不重复记这笔奖励）；改回 → 保留并标为已结算；
  /// 不在 D18 清单中的（未结算的兑现）→ 保留、未结算。可重复调用。
  void _applyRewardChoices(RollbackResult result, String stamp) {
    for (final MapEntry(key: sourceId, value: lesson) in _rewardLessons.entries) {
      final item = result.items.where((i) => i.kind == 'obligation' && i.sourceId == sourceId).firstOrNull;
      final id = lesson.session['id'];
      final exists = copy.select('SELECT 1 FROM tutoring_sessions WHERE id = ?', [id]).isNotEmpty;
      if (item?.choice == RollbackChoice.keep) {
        if (exists) {
          copy.execute('DELETE FROM salary_records WHERE session_id = ?', [id]);
          copy.execute('DELETE FROM tutoring_sessions WHERE id = ?', [id]);
        }
        continue;
      }
      if (!exists) {
        void insert(String table, Map<String, Object?> row) => copy.execute(
            'INSERT INTO "$table" (${row.keys.map((k) => '"$k"').join(', ')}) VALUES (${row.keys.map((_) => '?').join(', ')})',
            [...row.values]);
        insert('tutoring_sessions', lesson.session);
        if (lesson.record != null) insert('salary_records', lesson.record!);
      }
      if (item != null) {
        copy.execute('UPDATE salary_records SET is_settled = 1, settled_at = ? WHERE session_id = ? AND is_settled = 0', [stamp, id]);
      }
    }
    // 结构化转化记下这笔奖励已交给哪节旧算法奖励课：再次切换后计算核心不再重放它（奖励只付一次），
    // 已存权益与事件保持原状，不会被当成「来源已删除」取消。保留原账的兑现不交接。
    for (final MapEntry(key: sourceId, value: lesson) in _rewardLessons.entries) {
      final row = copy.select('SELECT completion_snapshot FROM tutoring_sessions WHERE id = ?', [lesson.trialId]).firstOrNull;
      final snap = _decode(row?['completion_snapshot']);
      final conversion = snap['conversion'];
      if (row == null || conversion is! Map) continue;
      final kept = result.items.any((i) => i.kind == 'obligation' && i.sourceId == sourceId && i.choice == RollbackChoice.keep);
      final next = {...conversion.cast<String, Object?>()};
      if (kept) {
        next.remove('legacyRewardSessionId');
      } else {
        next['legacyRewardSessionId'] = lesson.session['id'];
      }
      if (jsonEncode(next) == jsonEncode(conversion)) continue;
      copy.execute('UPDATE tutoring_sessions SET completion_snapshot = ? WHERE id = ?', [jsonEncode({...snap, 'conversion': next}), lesson.trialId]);
    }
  }

  void _restoreConversionMarkers(Set<String> institutions, List<RollbackItem> items) {
    final institutionsList = AgendaRepository(copy, salaryWritePolicy: OfficialSalaryWritePolicy(copy)).listSalaryInstitutions();
    for (final r in copy.select("SELECT id, notes, completion_snapshot, trial_kind FROM tutoring_sessions WHERE lesson_type = 'trial'")) {
      final conversion = _decode(r['completion_snapshot'])['conversion'];
      if (conversion is! Map || conversion['legacyMarker'] != null) continue;
      final toClass = conversion['toClassId'] as String?;
      final target = toClass == null
          ? null
          : copy.select("SELECT id, grade_level, COALESCE(NULLIF(institution_id, ''), 'inst-default') AS inst FROM tutoring_classes WHERE id = ?",
              [toClass]).firstOrNull;
      if (target == null || !institutions.contains(target['inst'])) continue;
      final notes = r['notes'] as String? ?? '';
      if (extractTrialConversionRewardPendingHours(notes) != null || isTrialConversionRewardGranted(notes) || notes.contains('｜奖励禁用')) {
        continue;
      }
      final keptRedemption = items.any((i) => i.kind == 'obligation' && i.choice == RollbackChoice.keep && i.sourceId.contains('conv:${r['id']}'));
      final reward = conversion['rewardEnabled'] != false && (r['trial_kind'] as String? ?? 'new_sign') == 'new_sign';
      final hours = reward ? resolveConversionRewardHours(target['inst'] as String, target['grade_level'] as String? ?? '', institutionsList) : 0.0;
      var next = appendTrialConversionMarker(notes, toClass!, pendingRewardHours: hours > 0 && !keptRedemption ? hours : null);
      if (keptRedemption) next = markTrialConversionRewardGranted(next);
      if (!reward) next += '｜奖励禁用';
      copy.execute('UPDATE tutoring_sessions SET notes = ? WHERE id = ?', [next, r['id']]);
      _markersRestored++;
    }
  }

  /// 旧代码的月度超课时奖励（分），按机构、月份；用于期间明细的旧算法调整金额。
  Map<String, Map<String, int>> _legacyOvertime(AgendaRepository repo) {
    final institutions = repo.listSalaryInstitutions();
    final classes = repo.listClasses();
    final sessions = repo.listSessions().where((s) => s.status == TutoringSessionStatus.completed).toList();
    final months = <String>{for (final s in sessions) if (_localDate(s.actualStart, s.scheduledAt) case final d?) d.substring(0, 7)};
    final out = <String, Map<String, int>>{};
    for (final month in months) {
      final inMonth = [for (final s in sessions) if ((_localDate(s.actualStart, s.scheduledAt) ?? '').startsWith(month)) s];
      for (final d in computeInstitutionOvertimeBonusDetails(institutions, classes, inMonth)) {
        out.putIfAbsent(d.institutionId, () => {})[month] = (roundMoney(d.bonus) * 100).round();
      }
    }
    return out;
  }

  /// 按用户的选择写入迁移状态：保留了任一已结算或已锁定金额的机构为「部分回退」，否则为「已回退」。
  /// 账号状态：仍有机构在新框架中为 active，否则按是否有部分回退区分。可重复调用（选择改变后重写）。
  void finalize(RollbackResult result, String operationId) {
    final stamp = _nowIso;
    _applyRewardChoices(result, stamp);
    final states = {for (final r in copy.select('SELECT * FROM rule_migration_state')) '${r['scope_type']}:${r['scope_id']}': _row(r)};
    final keptScopes = {for (final i in result.kept) i.scopeId};
    final groupKept = result.groups.any(keptScopes.contains);
    final memberOfKeptGroup = {
      for (final r in copy.select('SELECT id, calculation_group_id FROM salary_institutions'))
        if (groupKept && keptScopes.contains(r['calculation_group_id'])) r['id'] as String
    };
    void upsert(String scopeType, String scopeId, String status, Map<String, Object?> details,
        {String? path, String? from}) {
      final old = states['$scopeType:$scopeId'];
      copy.execute(
          'INSERT INTO rule_migration_state (id, scope_type, scope_id, status, effective_path, effective_from, migration_operation_id, '
          "operation_kind, server_revision, details, updated_at) VALUES (?,?,?,?,?,?,?,'rollback',NULL,?,?) "
          'ON CONFLICT(scope_type, scope_id) DO UPDATE SET status = excluded.status, migration_operation_id = excluded.migration_operation_id, '
          "operation_kind = 'rollback', server_revision = NULL, details = excluded.details, updated_at = excluded.updated_at",
          [
            (old?['id']) ?? (scopeType == 'account' ? 'account' : '$scopeType:$scopeId'), scopeType, scopeId, status,
            path ?? (old?['effective_path']), from ?? (old?['effective_from']), operationId, canonicalJson(details), stamp,
          ]);
    }

    Map<String, Object?> oldDetails(String key) => _decode(states[key]?['details']);
    for (final id in result.institutions) {
      final old = states['institution:$id'];
      final partial = keptScopes.contains(id) || memberOfKeptGroup.contains(id);
      final prior = oldDetails('institution:$id');
      final previousOperation = old?['migration_operation_id'];
      upsert('institution', id, partial ? 'partial_rollback' : 'rolled_back', {
        ...prior,
        'switchOperationId':
            old?['status'] == 'partial_rollback' ? (prior['switchOperationId'] ?? previousOperation) : previousOperation,
        'rolledBackAt': stamp,
        'kept': [for (final i in result.kept) if (i.scopeId == id) i.toJson()],
      });
    }
    for (final g in result.groups) {
      upsert('group', g, keptScopes.contains(g) ? 'partial_rollback' : 'rolled_back', {
        ...oldDetails('group:$g'),
        'rolledBackAt': stamp,
        'kept': [for (final i in result.kept) if (i.scopeId == g) i.toJson()],
      });
    }
    final remaining = [
      for (final s in states.values)
        if (s['scope_type'] == 'institution' && !result.institutions.contains(s['scope_id'])) s['status']
    ];
    final anyPartial = result.institutions.any((id) => keptScopes.contains(id) || memberOfKeptGroup.contains(id)) ||
        remaining.contains('partial_rollback');
    final account = oldDetails('account:');
    upsert(
        'account',
        '',
        remaining.contains('active')
            ? 'active'
            : anyPartial
                ? 'partial_rollback'
                : 'rolled_back',
        {
          ...account,
          'lastRollback': {'operationId': operationId, 'at': stamp, 'institutions': [...result.institutions]..sort()},
        });
  }

  List<Map<String, Object?>> commitRecords(RecordSyncStore store) => RuleMigrationService.migrationCommitRecords(
      real: real, copy: copy, pristine: pristine, store: store, tables: rollbackTables);

  /// 提交给服务器的回退范围与 D18 选择（服务器按它追加冲销与旧算法调整，并核对旧算法金额）。
  static Map<String, Object?> rollbackSpec(RollbackResult result) => {
        'institutions': [...result.institutions]..sort(),
        'groups': [...result.groups]..sort(),
        'decisions': [for (final i in result.items) i.toDecision()],
      };

  /// 回退报告（D13、15.8）：只用内部 ID。回退一律上传完整报告；部分回退明确标为 partial_rollback 并列出保留项。
  static Map<String, Object?> buildReport({
    required String reportId,
    required String? operationId,
    required RollbackResult result,
    required RollbackScope scope,
    String? error,
    String userNote = '',
  }) {
    final partial = result.partial;
    return {
      'id': reportId,
      if (operationId != null) 'operationId': operationId,
      'result': error != null ? 'error' : (partial ? 'partial_rollback' : 'rolled_back'),
      'appVersion': updateVersion,
      'ruleLanguage': 1,
      'summary': {
        'choice': partial ? 'partial_rollback' : 'rollback',
        'institutions': [
          for (final id in [...result.institutions]..sort())
            {
              'institutionId': id,
              'effectiveFrom': scope.byId(id)?.effectiveFrom,
              'effectivePath': scope.byId(id)?.effectivePath,
              'status': result.kept.any((k) => k.scopeId == id) ? 'partial_rollback' : 'rolled_back',
            }
        ],
        'groups': [...result.groups]..sort(),
        'lessonCount': result.checks.length,
        'legacyTotalYuan': migrationYuan(result.legacyFen),
        'backupMismatches': result.mismatches.length,
        'addedAfterSwitch': result.addedAfterSwitch,
        'settledItems': result.items.length,
        'reverted': result.items.where((i) => i.choice == RollbackChoice.revert).length,
        'kept': result.kept.length,
        'rulesOnlyInstitutions': [for (final r in scope.rulesOnly) r.id],
      },
      'details': {
        'mismatches': [for (final c in result.mismatches) c.toJson()],
        'items': [for (final i in result.items) i.toJson()],
        'kept': [for (final i in result.kept) i.toJson()],
        'restoredSessions': result.restoredSessions,
        'reversedStudentEvents': result.reversedEvents,
        'stopEvents': result.stopEvents,
        'groupStopEvents': result.groupStopEvents,
        'legacyV0Invalidated': result.legacyV0Invalidated,
        'conversionMarkersRestored': result.markersRestored,
        'legacyRewardLessons': result.rewardLessons,
        'retained': {
          'customFieldValues': result.retainedFieldValues,
          'userRulePackages': result.retainedUserPackages,
          'activeObligations': result.obligationsRetired,
        },
        'warnings': result.warnings,
        if (error != null) 'error': error,
        if (userNote.trim().isNotEmpty) 'userNote': userNote.trim(),
      },
    };
  }
}
