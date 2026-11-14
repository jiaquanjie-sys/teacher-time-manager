import 'dart:math';

import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/salary_framework/custom_fields.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_state_diff.dart';

/// 计薪组（方案第六节第五部分，D32）：把多个机构条目合在一起，由组级规则读取 period.groupLessons。
class SalaryGroupInfo {
  const SalaryGroupInfo({
    required this.id,
    required this.name,
    required this.archived,
    required this.members,
    required this.revision,
    required this.text,
  });
  final String id;
  final String name;
  final bool archived;

  /// 当前成员（机构 ID → 名称）。
  final Map<String, String> members;

  /// 最近一次组级规则修订；还没有绑定时为 null。
  final Map<String, Object?>? revision;

  /// 已校验的组级规则包文本；未绑定或规则未就绪时为 null。
  final String? text;

  bool get bound => revision != null;
  String get sourceLabel {
    final r = revision;
    if (r == null) return '尚未绑定组级规则';
    final name = text == null ? r['package_id'] as String : rulePackageName(text!);
    return '${r['package_source'] == 'official' ? '官方' : '非官方'} · $name ${r['version']}'
        '${text == null ? '（规则未就绪）' : ''}';
  }

  Map<String, Object?> get params =>
      ruleParamsFromSnapshot(revision?['params_snapshot'] as String?);
}

/// 一次加入或移出的历史记录（追加式，被取代的事件仍保留）。
class SalaryGroupMembershipEntry {
  const SalaryGroupMembershipEntry({
    required this.id,
    required this.institutionName,
    required this.join,
    required this.effectiveFrom,
    required this.superseded,
    required this.reason,
  });
  final String id;
  final String institutionName;
  final bool join;
  final String effectiveFrom;
  final bool superseded;
  final String reason;
}

/// 加入、移出或改组级规则前在副本上试算的结果。
class SalaryGroupChangePreview {
  const SalaryGroupChangePreview({required this.effectiveFrom, required this.diff, this.note});
  final String effectiveFrom;
  final SalaryStateDiff diff;

  /// 生效日因已锁定期间或期间边界被推后时的说明。
  final String? note;
}

class SalaryGroupService {
  SalaryGroupService(this.db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Database db;
  final DateTime Function() _now;

  RulesFramework get rules => RulesFramework(db, now: _now);
  String get _nowIso => _now().toUtc().toIso8601String();

  static String _randomId() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  void _requireWritable() {
    if (!RulesInstitutionService.frameworkSupported) {
      throw const AppException(rulesUnsupportedReason);
    }
    if (db.select('PRAGMA query_only').first.values.first == 1) {
      throw const AppException('会员已到期，资料只读：不能修改计薪组');
    }
  }

  // ------------------------------------------------------------ 读取

  Map<String, Object?>? latestRevision(String groupId) {
    final rows = db.select(
        'SELECT * FROM salary_group_rule_revisions WHERE group_id = ? ORDER BY created_at DESC, rowid DESC LIMIT 1',
        [groupId]);
    return rows.isEmpty ? null : Map<String, Object?>.of(rows.first);
  }

  List<SalaryGroupInfo> groups({bool includeArchived = false}) => [
        for (final r in db.select(
            'SELECT id FROM salary_calculation_groups ${includeArchived ? '' : 'WHERE archived = 0'} ORDER BY created_at, id'))
          group(r['id'] as String)!,
      ];

  SalaryGroupInfo? group(String groupId) {
    final rows = db.select('SELECT * FROM salary_calculation_groups WHERE id = ?', [groupId]);
    if (rows.isEmpty) return null;
    final revision = latestRevision(groupId);
    final today = rules.today;
    final index = _membership();
    return SalaryGroupInfo(
      id: groupId,
      name: rows.first['name'] as String,
      archived: rows.first['archived'] == 1,
      members: {
        for (final i in db.select("SELECT id, name FROM salary_institutions WHERE calc_mode = 'rules' ORDER BY name"))
          if (index.resolve(i['id'] as String, today).groupId == groupId ||
              _scheduledJoin(i['id'] as String) == groupId)
            i['id'] as String: i['name'] as String,
      },
      revision: revision,
      text: revision == null ? null : rules.packageText(revision),
    );
  }

  SalaryMembershipIndex _membership() {
    final institutions = {
      for (final r in db.select('SELECT id, calculation_group_id FROM salary_institutions')) r['id']: Map<String, Object?>.of(r)
    };
    return SalaryMembershipIndex(
        [for (final r in db.select('SELECT * FROM salary_group_membership_events')) Map<String, Object?>.of(r)],
        institutions);
  }

  /// 已安排、尚未生效的加入（显示为成员，标注生效日）。
  String? _scheduledJoin(String institutionId) {
    final rows = db.select(
        "SELECT group_id, action FROM salary_group_membership_events e WHERE institution_id = ? AND effective_from > ? "
        'AND NOT EXISTS (SELECT 1 FROM salary_group_membership_events x WHERE x.supersedes_event_id = e.id) '
        'ORDER BY effective_from DESC, id DESC LIMIT 1',
        [institutionId, rules.today]);
    return rows.isNotEmpty && rows.first['action'] == 'join' ? rows.first['group_id'] as String : null;
  }

  /// 机构在某日所属的计薪组（按成员历史，与计算核心相同）。
  String? groupAt(String institutionId, String date) => _membership().resolve(institutionId, date).groupId;

  List<SalaryGroupMembershipEntry> history(String groupId) {
    final superseded = {
      for (final r in db.select(
          'SELECT supersedes_event_id FROM salary_group_membership_events WHERE supersedes_event_id IS NOT NULL'))
        r['supersedes_event_id']
    };
    return [
      for (final r in db.select(
          'SELECT e.*, i.name AS institution_name FROM salary_group_membership_events e '
          'LEFT JOIN salary_institutions i ON i.id = e.institution_id WHERE e.group_id = ? '
          'ORDER BY e.effective_from DESC, e.created_at DESC, e.rowid DESC',
          [groupId]))
        SalaryGroupMembershipEntry(
          id: r['id'] as String,
          institutionName: (r['institution_name'] ?? r['institution_id']) as String,
          join: r['action'] == 'join',
          effectiveFrom: r['effective_from'] as String,
          superseded: superseded.contains(r['id']),
          reason: r['reason'] as String,
        ),
    ];
  }

  /// 可以加入计薪组的机构：规则模式（旧算法机构的课不由规则计价，不能参与组级规则，D55）。
  List<({String id, String name, String? groupId})> candidates() {
    final today = rules.today;
    final index = _membership();
    return [
      for (final r in db.select(
          "SELECT id, name FROM salary_institutions WHERE calc_mode = 'rules' AND user_visible = 1 ORDER BY name"))
        (id: r['id'] as String, name: r['name'] as String, groupId: index.resolve(r['id'] as String, today).groupId),
    ];
  }

  // ------------------------------------------------------------ 计薪组本身

  String create(String name) {
    _requireWritable();
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 80) throw const AppException('计薪组名称为 1～80 个字');
    final id = 'grp-${_randomId()}';
    final now = _nowIso;
    db.execute(
        'INSERT INTO salary_calculation_groups (id, name, official_institution_id, archived, created_at, updated_at) '
        'VALUES (?, ?, NULL, 0, ?, ?)',
        [id, trimmed, now, now]);
    return id;
  }

  void rename(String groupId, String name) {
    _requireWritable();
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 80) throw const AppException('计薪组名称为 1～80 个字');
    db.execute('UPDATE salary_calculation_groups SET name = ?, updated_at = ? WHERE id = ?',
        [trimmed, _nowIso, groupId]);
  }

  /// 停用（计薪组不可删除）：只有没有成员时才能停用，历史保留。
  void archive(String groupId) {
    _requireWritable();
    if (group(groupId)!.members.isNotEmpty) throw const AppException('请先把机构移出计薪组再停用');
    db.execute('UPDATE salary_calculation_groups SET archived = 1, updated_at = ? WHERE id = ?',
        [_nowIso, groupId]);
  }

  // ------------------------------------------------------------ 加入与移出（D20）

  String _monthStartOrToday(RuleEffectiveChoice choice) {
    final today = rules.today;
    return choice == RuleEffectiveChoice.today ? today : '${today.substring(0, 7)}-01';
  }

  /// 成员变化的生效日：默认本月 1 日（可改「从今天起」）；组级规则是固定期间时对齐到其后第一个完整期间边界；
  /// 不早于该组和该机构任何已锁定、已结算期间的结束日（已锁定期间不重新分组，只能追加调整）。
  ({String from, String? note}) membershipDate(String groupId, String institutionId, RuleEffectiveChoice choice) {
    var from = _monthStartOrToday(choice);
    final notes = <String>[];
    final revision = latestRevision(groupId);
    final text = revision == null ? null : rules.packageText(revision);
    if (text != null) {
      final aligned = rules.effectiveDates(text, choice, _now()).periodFrom;
      if (aligned != from) {
        notes.add('组级规则按完整期间计算，生效日对齐到 $aligned');
        from = aligned;
      }
    }
    final locked = db.select(
        "SELECT MAX(period_end) AS e FROM salary_period_records WHERE status IN ('locked', 'settled') "
        "AND ((calculation_scope = 'group' AND scope_id = ?) OR (calculation_scope = 'institution' AND scope_id = ?))",
        [groupId, institutionId]).first['e'] as String?;
    if (locked != null && locked.compareTo(from) > 0) {
      notes.add('$locked 以前的期间已锁定或已结算，不重新分组');
      from = locked;
    }
    return (from: from, note: notes.isEmpty ? null : notes.join('；'));
  }

  ({Map<String, Object?> row, String? note}) _planMembership(
      String groupId, String institutionId, bool join, RuleEffectiveChoice choice, String reason) {
    final mode = db.select('SELECT calc_mode FROM salary_institutions WHERE id = ?', [institutionId]);
    if (mode.isEmpty || mode.first['calc_mode'] != 'rules') {
      throw const AppException('只有按规则计薪的机构才能加入计薪组；旧算法机构的课不由规则计价');
    }
    final date = membershipDate(groupId, institutionId, choice);
    final current = groupAt(institutionId, date.from);
    if (join && current != null && current != groupId) {
      throw const AppException('该机构在生效日属于另一个计薪组，请先移出');
    }
    if (join && current == groupId) throw const AppException('该机构在生效日已经属于这个计薪组');
    if (!join && current != groupId) throw const AppException('该机构在生效日不属于这个计薪组');
    final superseded = {
      for (final r in db.select(
          'SELECT supersedes_event_id FROM salary_group_membership_events WHERE supersedes_event_id IS NOT NULL'))
        r['supersedes_event_id']
    };
    final same = db.select(
        'SELECT id FROM salary_group_membership_events WHERE institution_id = ? AND effective_from = ?',
        [institutionId, date.from]).where((r) => !superseded.contains(r['id']));
    return (
      row: {
        'id': _randomId(),
        'group_id': groupId,
        'institution_id': institutionId,
        'action': join ? 'join' : 'leave',
        'effective_from': date.from,
        'effective_timezone': rules.accountTimezone,
        'supersedes_event_id': same.isEmpty ? null : same.first['id'],
        'reason': reason,
        'created_at': _nowIso,
      },
      note: date.note,
    );
  }

  SalaryGroupChangePreview previewMembership(
      {required String groupId, required String institutionId, required bool join, required RuleEffectiveChoice choice}) {
    final plan = _planMembership(groupId, institutionId, join, choice, '');
    final state = rules.loadState();
    final asOf = rules.today;
    final before = computeSalaryState(state, packageText: rules.packageText, asOf: asOf);
    final after = computeSalaryState({
      ...state,
      'memberships': [
        ...(state['memberships'] as List),
        if (_firstEvent(institutionId)) _baseline(institutionId, plan.row),
        plan.row,
      ],
    }, packageText: rules.packageText, asOf: asOf);
    return SalaryGroupChangePreview(
        effectiveFrom: plan.row['effective_from'] as String,
        diff: salaryStateDiff(db, before, after),
        note: plan.note);
  }

  /// 机构第一次写成员事件前若已有 calculation_group_id（没有历史的旧数据），先补一条从最早开始的加入，
  /// 保证生效日以前的归属不变。
  bool _firstEvent(String institutionId) =>
      db.select('SELECT 1 FROM salary_group_membership_events WHERE institution_id = ? LIMIT 1', [institutionId]).isEmpty &&
      (db.select('SELECT calculation_group_id FROM salary_institutions WHERE id = ?', [institutionId])
                  .first['calculation_group_id'] as String?)
              ?.isNotEmpty ==
          true;

  Map<String, Object?> _baseline(String institutionId, Map<String, Object?> next) => {
        ...next,
        'id': _randomId(),
        'group_id': db.select('SELECT calculation_group_id FROM salary_institutions WHERE id = ?', [institutionId])
            .first['calculation_group_id'],
        'action': 'join',
        'effective_from': '0001-01-01',
        'supersedes_event_id': null,
        'reason': '补记加入前已有的计薪组归属',
      };

  /// 写入加入或移出事件（追加式，D27）并更新机构当前所属计薪组。
  void changeMembership(
      {required String groupId, required String institutionId, required bool join, required RuleEffectiveChoice choice}) {
    _requireWritable();
    final plan = _planMembership(groupId, institutionId, join, choice, join ? '加入计薪组' : '移出计薪组');
    _transaction(() {
      if (_firstEvent(institutionId)) _insertMembership(_baseline(institutionId, plan.row));
      _insertMembership(plan.row);
      final today = rules.today;
      final current = (plan.row['effective_from'] as String).compareTo(today) <= 0;
      if (join || current) {
        db.execute('UPDATE salary_institutions SET calculation_group_id = ?, updated_at = ? WHERE id = ?',
            [join ? groupId : null, _nowIso, institutionId]);
      }
    });
  }

  void _insertMembership(Map<String, Object?> r) => db.execute(
      'INSERT INTO salary_group_membership_events (id, group_id, institution_id, action, effective_from, '
      'effective_timezone, supersedes_event_id, reason, created_at) VALUES (?,?,?,?,?,?,?,?,?)',
      [
        r['id'], r['group_id'], r['institution_id'], r['action'], r['effective_from'],
        r['effective_timezone'], r['supersedes_event_id'], r['reason'], r['created_at'],
      ]);

  // ------------------------------------------------------------ 组级规则

  /// 组级规则包必须声明 `scope: group` 且有期间阶段；组级规则只计算期间明细（单节课由各机构的规则计价）。
  static void requireGroupPackage(String text) {
    final info = localSalaryEngine({'op': 'check', 'package': text});
    if (info['ok'] != true) throw const AppException('规则包检查未通过');
    final result = info['result'] as Map;
    if (result['scope'] != 'group') {
      throw const AppException('这是机构级规则包；计薪组只能绑定 scope 为 group 的组级规则包');
    }
    if (result['periodDefinition'] == null || result['period'] == null) {
      throw const AppException('组级规则包必须有期间阶段（period），读取 period.groupLessons');
    }
    if ((result['session'] as Map).isNotEmpty || (result['obligations'] as List).isNotEmpty) {
      throw const AppException('组级规则包不能声明单节课或延迟权益阶段：单节课由各机构的规则计价，否则会重复计算');
    }
  }

  ({Map<String, Object?> revision, Map<String, Object?> event}) _planRule(
      String groupId, RuleTarget target, RuleEffectiveChoice choice, String reason) {
    requireGroupPackage(target.text);
    final now = _now();
    final stamp = now.toUtc().toIso8601String();
    final dates = rules.effectiveDates(target.text, choice, now);
    var from = dates.periodFrom;
    final locked = db.select(
        "SELECT MAX(period_end) AS e FROM salary_period_records WHERE status IN ('locked', 'settled') "
        "AND calculation_scope = 'group' AND scope_id = ?",
        [groupId]).first['e'] as String?;
    if (locked != null && locked.compareTo(from) > 0) from = locked;
    final superseded = {
      for (final r in db.select(
          'SELECT supersedes_event_id FROM salary_group_rule_effective_events WHERE supersedes_event_id IS NOT NULL'))
        r['supersedes_event_id']
    };
    final same = db.select(
        "SELECT id FROM salary_group_rule_effective_events WHERE group_id = ? AND stage = 'period' AND effective_from = ?",
        [groupId, from]).where((r) => !superseded.contains(r['id']));
    final revision = <String, Object?>{
      'id': _randomId(),
      'group_id': groupId,
      'package_id': target.packageId,
      'version': target.version,
      'package_source': target.source,
      'content_hash': target.contentHash,
      'params_snapshot': canonicalJson(target.params),
      'reason': reason,
      'created_at': stamp,
    };
    return (
      revision: revision,
      event: {
        'id': _randomId(),
        'group_id': groupId,
        'stage': 'period',
        'kind': 'apply',
        'revision_id': revision['id'],
        'effective_from': from,
        'effective_timezone': rules.accountTimezone,
        'supersedes_event_id': same.isEmpty ? null : same.first['id'],
        'reason': reason,
        'created_at': stamp,
      },
    );
  }

  String? _textFor(Map<String, Object?> revision, RuleTarget target) =>
      revision['package_id'] == target.packageId && revision['version'] == target.version
          ? target.text
          : rules.packageText(revision);

  SalaryGroupChangePreview previewRule(
      {required String groupId, required RuleTarget target, required RuleEffectiveChoice choice}) {
    final plan = _planRule(groupId, target, choice, '');
    final state = rules.loadState();
    final asOf = rules.today;
    final before = computeSalaryState(state, packageText: rules.packageText, asOf: asOf);
    final after = computeSalaryState({
      ...state,
      'groupRevisions': [...(state['groupRevisions'] as List), plan.revision],
      'groupEvents': [...(state['groupEvents'] as List), plan.event],
    }, packageText: (r) => _textFor(r, target), asOf: asOf);
    return SalaryGroupChangePreview(
        effectiveFrom: plan.event['effective_from'] as String, diff: salaryStateDiff(db, before, after));
  }

  /// 新增不可变的组级规则修订与期间阶段生效事件（D27）；参数先按规则包声明校验。
  String applyRule(
      {required String groupId, required RuleTarget target, required RuleEffectiveChoice choice, String reason = '绑定组级规则'}) {
    _requireWritable();
    RulesInstitutionService(db, now: _now).validateParams(target.text, target.params);
    final plan = _planRule(groupId, target, choice, reason);
    _transaction(() {
      final r = plan.revision, e = plan.event;
      db.execute(
          'INSERT INTO salary_group_rule_revisions (id, group_id, package_id, version, package_source, content_hash, '
          'params_snapshot, reason, created_at) VALUES (?,?,?,?,?,?,?,?,?)',
          [r['id'], r['group_id'], r['package_id'], r['version'], r['package_source'], r['content_hash'],
            r['params_snapshot'], r['reason'], r['created_at']]);
      db.execute(
          'INSERT INTO salary_group_rule_effective_events (id, group_id, stage, kind, revision_id, effective_from, '
          'effective_timezone, supersedes_event_id, reason, created_at) VALUES (?,?,?,?,?,?,?,?,?,?)',
          [e['id'], e['group_id'], e['stage'], e['kind'], e['revision_id'], e['effective_from'],
            e['effective_timezone'], e['supersedes_event_id'], e['reason'], e['created_at']]);
      db.execute('UPDATE salary_calculation_groups SET updated_at = ? WHERE id = ?', [_nowIso, groupId]);
    });
    CustomFieldService(db, now: _now).syncDefinitions();
    return plan.revision['id'] as String;
  }

  /// 组内成员机构的年级（组级规则包的年级表参数按这些年级展开）。
  List<({String key, String label})> memberGrades(String groupId) {
    final members = group(groupId)?.members.keys.toList() ?? const <String>[];
    if (members.isEmpty) return const [];
    final out = <String, String>{};
    for (final r in db.select(
        'SELECT grade_level, grade_label FROM salary_institution_grade_rates WHERE institution_id IN '
        '(${List.filled(members.length, '?').join(',')}) ORDER BY institution_id, sort_order',
        members)) {
      out.putIfAbsent(r['grade_level'] as String, () => r['grade_label'] as String);
    }
    return [for (final e in out.entries) (key: e.key, label: e.value)];
  }

  void _transaction(void Function() body) {
    db.execute('SAVEPOINT salary_groups');
    try {
      body();
      db.execute('RELEASE salary_groups');
    } catch (_) {
      db.execute('ROLLBACK TO salary_groups');
      db.execute('RELEASE salary_groups');
      rethrow;
    }
  }
}
