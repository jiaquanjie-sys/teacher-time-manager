import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/salary_framework/custom_fields.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_state_diff.dart';
import 'package:teacher_time_manager/domain/services/session_salary_sync.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

/// 学生归类（方案第十五节第七部分，D17）的机构条目。
class ReclassInstitution {
  const ReclassInstitution(this.id, this.name, this.rules, this.grades);
  final String id;
  final String name;
  final bool rules;
  final List<({String key, String label})> grades;
  bool hasGrade(String key) => grades.any((g) => g.key == key);
  String gradeLabel(String key) =>
      grades.where((g) => g.key == key).map((g) => g.label).firstOrNull ?? key;
}

class ReclassStudent {
  const ReclassStudent(this.id, this.name, this.institutionId, this.gradeLevel, this.customHourlyRate);
  final String id;
  final String name;
  final String? institutionId;
  final String gradeLevel;
  final double? customHourlyRate;
}

enum ReclassEffectiveChoice { monthStart, today, custom }

/// 一次批量移动的试算结果；[apply] 只按这里列出的写入执行。
class StudentReclassPlan {
  const StudentReclassPlan({
    required this.targetInstitutionId,
    required this.studentIds,
    required this.effectiveFrom,
    required this.frameworkMode,
    required this.gradeMapping,
    required this.missingGrades,
    required this.studentGrades,
    required this.sessionInstitution,
    required this.snapshots,
    required this.moved,
    required this.kept,
    required this.diff,
    required this.warnings,
    required this.legacyResync,
    required this.rulesStamp,
    this.includeSettled = false,
  });

  /// 勾选了「已结算的规则课也改记」。
  final bool includeSettled;
  final String targetInstitutionId;
  final List<String> studentIds;
  final String effectiveFrom;

  /// true：涉及规则模式机构，课次按生效日改记归属、按新机构的规则重算；
  /// false：旧算法机构之间移动，沿用原有行为（只改学生的机构与年级）。
  final bool frameworkMode;
  final Map<String, String> gradeMapping;

  /// 目标机构没有、且还没有映射的原年级代号；不为空时不能移动。
  final List<String> missingGrades;

  /// 学生 ID → 移动后的年级。
  final Map<String, String> studentGrades;

  /// 要写入的课次所属机构（课次 ID → 机构 ID），包括生效日以前补记原机构的课。
  final Map<String, String> sessionInstitution;

  /// 年级映射后改写的完成快照（课次 ID → 快照文本）。
  final Map<String, String> snapshots;

  /// 改记到目标机构的已完成课次。
  final List<String> moved;

  /// 生效日以后、但已结算或在已锁定期间内而保留在原机构的课次。
  final List<String> kept;
  final SalaryStateDiff? diff;
  final List<String> warnings;

  /// 改到旧算法机构的已完成课次：需要按旧算法补算薪资记录。
  final List<String> legacyResync;

  /// 改到规则模式机构的已完成课次：重新冻结计价键与本地日期。
  final List<String> rulesStamp;

  bool get ready => missingGrades.isEmpty && studentIds.isNotEmpty;
}

/// 学生某段时间的课次归属（按课次记录的机构推导，第九节第一部分）。
class StudentInstitutionInterval {
  const StudentInstitutionInterval(this.institutionId, this.institutionName, this.from, this.to, this.lessons);
  final String? institutionId;
  final String institutionName;
  final String from;
  final String to;
  final int lessons;
}

/// 学生归类：按机构列出学生、批量移动、年级映射、生效日与副本试算（D17、D20）。
/// 课次归属以课次记录的机构为准；以前月份与已结算的课不变，需要修正时只能追加冲销/调整（D29）。
class StudentReclassificationService {
  StudentReclassificationService(this.db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Database db;
  final DateTime Function() _now;

  RulesFramework get _rules => RulesFramework(db, now: _now);
  String get _nowIso => _now().toUtc().toIso8601String();

  List<ReclassInstitution> institutions() {
    final grades = <String, List<({String key, String label})>>{};
    for (final r in db.select(
        'SELECT institution_id, grade_level, grade_label FROM salary_institution_grade_rates ORDER BY sort_order, grade_level')) {
      grades.putIfAbsent(r['institution_id'] as String, () => []).add(
          (key: r['grade_level'] as String, label: r['grade_label'] as String));
    }
    return [
      for (final r in db.select(
          "SELECT id, name, COALESCE(calc_mode, 'legacy') AS calc_mode FROM salary_institutions "
          'WHERE user_visible = 1 OR EXISTS (SELECT 1 FROM tutoring_classes c WHERE c.institution_id = salary_institutions.id) '
          'ORDER BY created_at, id'))
        ReclassInstitution(r['id'] as String, r['name'] as String, r['calc_mode'] == 'rules',
            grades[r['id']] ?? const []),
    ];
  }

  /// 在读学生按当前机构分组；没有机构的（旧算法下的议价学生）放在 null 下。
  Map<String?, List<ReclassStudent>> studentsByInstitution() {
    final out = <String?, List<ReclassStudent>>{};
    for (final c in AgendaRepository(db).listClasses()) {
      if (!c.isActive || isTrialPoolClass(name: c.name, subject: c.subject)) continue;
      final id = c.institutionId == null || c.institutionId!.isEmpty ? null : c.institutionId;
      out.putIfAbsent(id, () => []).add(
          ReclassStudent(c.id, c.name, id, c.gradeLevel, c.customHourlyRate));
    }
    for (final list in out.values) {
      list.sort((a, b) => a.name.compareTo(b.name));
    }
    return out;
  }

  /// 默认从当月 1 日起；也可以从今天起，或指定更早的日期纠正以前月份的未结算课（D20）。
  String effectiveDate(ReclassEffectiveChoice choice, {String? custom}) {
    final today = _rules.today;
    return switch (choice) {
      ReclassEffectiveChoice.monthStart => '${today.substring(0, 7)}-01',
      ReclassEffectiveChoice.today => today,
      ReclassEffectiveChoice.custom => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(custom ?? '')
          ? custom!
          : throw const AppException('请填写有效的生效日期'),
    };
  }

  String _sessionDate(Map<String, Object?> s, String zone) {
    final stored = s['occurrence_local_date'];
    if (stored is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(stored)) return stored;
    final start = s['actual_start'];
    final utc = normalizeSalaryUtc(start is String && start.isNotEmpty ? start : s['scheduled_at']);
    if (utc != null) return salaryLocalParts(utc, zone).date;
    final raw = '${s['scheduled_at']}';
    return raw.length >= 10 ? raw.substring(0, 10) : raw;
  }

  StudentReclassPlan plan({
    required List<String> studentIds,
    required String targetInstitutionId,
    required String effectiveFrom,
    Map<String, String> gradeMapping = const {},
    bool includeSettled = false,
  }) {
    final byId = {for (final i in institutions()) i.id: i};
    final target = byId[targetInstitutionId] ?? (throw const AppException('目标机构不存在'));
    final students = {
      for (final list in studentsByInstitution().values)
        for (final s in list) s.id: s
    };
    final selected = [
      for (final id in studentIds)
        students[id] ?? (throw const AppException('学生不存在或已停用'))
    ].where((s) => s.institutionId != targetInstitutionId).toList();
    final sourceRules = selected.any((s) => byId[s.institutionId]?.rules == true);
    final frameworkMode = target.rules || sourceRules;
    if (frameworkMode && !RulesInstitutionService.frameworkSupported) {
      throw const AppException('$rulesUnsupportedReason：按规则计薪的机构暂不能参与学生归类，旧算法机构之间的移动不受影响');
    }
    if (!target.rules && selected.any((s) => s.customHourlyRate != null)) {
      throw const AppException('议价学生（自定义时薪）在旧算法下不归属机构，不能移到旧算法机构；请移到按规则计薪、支持自定义时薪的机构');
    }
    final missing = <String>{};
    final studentGrades = <String, String>{};
    for (final s in selected) {
      final mapped = target.hasGrade(s.gradeLevel) ? s.gradeLevel : gradeMapping[s.gradeLevel];
      if (mapped == null || !target.hasGrade(mapped)) {
        missing.add(s.gradeLevel);
      } else {
        studentGrades[s.id] = mapped;
      }
    }
    final warnings = <String>[];
    if (target.rules && missing.isEmpty) {
      for (final grade in studentGrades.values.toSet()) {
        RulesInstitutionService(db).validateAssignedGrade(targetInstitutionId,grade,from:effectiveFrom);
      }
    }
    if (!frameworkMode) {
      warnings.add('旧算法机构之间移动：沿用现有行为，只改学生的机构与年级；已记薪资记录不变，以后的课按新机构计算；'
          '旧算法的月度超课时等统计按学生当前机构汇总，以前月份的这类显示可能随之变化。');
      return StudentReclassPlan(
          targetInstitutionId: targetInstitutionId,
          studentIds: [for (final s in selected) s.id],
          effectiveFrom: effectiveFrom,
          frameworkMode: false,
          gradeMapping: gradeMapping,
          missingGrades: missing.toList()..sort(),
          studentGrades: studentGrades,
          sessionInstitution: const {},
          snapshots: const {},
          moved: const [],
          kept: const [],
          diff: null,
          warnings: warnings,
          legacyResync: const [],
          rulesStamp: const []);
    }

    final rf = _rules;
    final zone = rf.accountTimezone;
    final state = rf.loadState();
    final settledRules = {
      for (final r in db.select(
          "SELECT source_id FROM salary_ledger_entries WHERE source_type = 'session' AND status = 'settled'"))
        r['source_id'] as String
    };
    final settledLegacy = {
      for (final r in db.select('SELECT session_id FROM salary_records WHERE is_settled = 1')) r['session_id'] as String
    };
    final lockedPeriods = [
      for (final r in db.select(
          "SELECT calculation_scope, scope_id, period_start, period_end FROM salary_period_records WHERE status IN ('locked', 'settled')"))
        Map<String, Object?>.of(r)
    ];
    final membership = SalaryMembershipIndex(
        (state['memberships'] as List).cast<Map<String, Object?>>(),
        {for (final i in (state['institutions'] as List).cast<Map<String, Object?>>()) i['id']: i});
    bool lockedAt(String date, List<String?> institutionIds) {
      final scopes = {
        for (final i in institutionIds.nonNulls) ...{
          'institution\u0000$i',
          if (membership.resolve(i, date).groupId != null) 'group\u0000${membership.resolve(i, date).groupId}',
        }
      };
      return lockedPeriods.any((p) =>
          scopes.contains('${p['calculation_scope']}\u0000${p['scope_id']}') &&
          (p['period_start'] as String).compareTo(date) <= 0 &&
          date.compareTo(p['period_end'] as String) < 0);
    }

    final selectedIds = {for (final s in selected) s.id};
    final sessionInstitution = <String, String>{};
    final snapshots = <String, String>{};
    final moved = <String>[], kept = <String>[], legacyResync = <String>[], rulesStamp = <String>[];
    final sessions = <Map<String, Object?>>[];
    for (final row in (state['sessions'] as List).cast<Map<String, Object?>>()) {
      final s = students[row['class_id']];
      if (s == null || !selectedIds.contains(s.id) || row['status'] == 'cancelled') {
        sessions.add(row);
        continue;
      }
      final own = row['institution_id'] is String && (row['institution_id'] as String).isNotEmpty
          ? row['institution_id'] as String
          : null;
      final source = own ?? s.institutionId;
      final completed = row['status'] == 'completed';
      final date = _sessionDate(row, zone);
      final next = Map<String, Object?>.of(row);
      void stampSource() {
        if (own == null && completed && source != null) next['institution_id'] = sessionInstitution[row['id'] as String] = source;
      }

      if (date.compareTo(effectiveFrom) < 0 || source == targetInstitutionId) {
        stampSource();
      } else {
        final legacySettled = settledLegacy.contains(row['id']);
        final frozen = legacySettled ||
            settledRules.contains(row['id']) ||
            lockedAt(date, [source, targetInstitutionId]);
        if (frozen && (!includeSettled || legacySettled)) {
          stampSource();
          if (completed) kept.add(row['id'] as String);
        } else if (completed || own != null) {
          next['institution_id'] = sessionInstitution[row['id'] as String] = targetInstitutionId;
          if (completed) {
            moved.add(row['id'] as String);
            (target.rules ? rulesStamp : legacyResync).add(row['id'] as String);
            final mapped = studentGrades[s.id];
            if (target.rules && mapped != null && mapped != s.gradeLevel) {
              final snapshot = _snapshot(row['completion_snapshot']);
              if (snapshot['gradeLevel'] == s.gradeLevel) {
                snapshot['gradeLevel'] = mapped;
                next['completion_snapshot'] = snapshots[row['id'] as String] = jsonEncode(snapshot);
              }
            }
          }
        }
      }
      sessions.add(next);
    }
    if (kept.isNotEmpty) {
      warnings.add('${kept.length} 节课已结算或在已锁定期间内，保留在原机构（已结算账本不改写）。'
          '${includeSettled ? '' : '如需改记，可勾选「已结算的课也改记」，服务器会为它们生成冲销与重记的待确认调整。'}');
    }
    final copy = {
      ...state,
      'students': [
        for (final row in (state['students'] as List).cast<Map<String, Object?>>())
          if (selectedIds.contains(row['id']))
            {...row, 'institution_id': targetInstitutionId, 'grade_level': studentGrades[row['id']] ?? row['grade_level']}
          else
            row
      ],
      'sessions': sessions,
    };
    final asOf = rf.today;
    final before = computeSalaryState(state, packageText: rf.packageText, asOf: asOf);
    final after = computeSalaryState(copy, packageText: rf.packageText, asOf: asOf);
    final diff = salaryStateDiff(db, before, after);
    if (diff.problems.any((p) => p['code'] == 'E_FIELD_MIGRATION') ||
        after.blocked.any((b) => b['code'] == 'E_FIELD_MIGRATION' && moved.contains(b['sessionId']))) {
      warnings.add('目标机构规则声明了与这些学生已有字段同名的自定义字段：移动后请在「字段迁移」中逐项映射，映射前这些课暂停计算。');
    }
    if (target.rules) {
      final fields = CustomFieldService(db, now: _now).declsFor(targetInstitutionId, 'student');
      if (fields.isNotEmpty) warnings.add('目标机构的规则要求填写学生字段：${fields.map((f) => f.decl.label).join('、')}');
    }
    return StudentReclassPlan(
        targetInstitutionId: targetInstitutionId,
        studentIds: [for (final s in selected) s.id],
        effectiveFrom: effectiveFrom,
        frameworkMode: true,
        gradeMapping: gradeMapping,
        missingGrades: missing.toList()..sort(),
        studentGrades: studentGrades,
        sessionInstitution: sessionInstitution,
        snapshots: snapshots,
        moved: moved,
        kept: kept,
        diff: diff,
        warnings: warnings,
        legacyResync: legacyResync,
        rulesStamp: rulesStamp,
        includeSettled: includeSettled);
  }

  static Map<String, Object?> _snapshot(Object? text) {
    try {
      final v = jsonDecode(text is String && text.isNotEmpty ? text : '{}');
      return v is Map ? Map<String, Object?>.from(v) : {};
    } catch (_) {
      return {};
    }
  }

  /// 按 [plan] 写入：学生改到目标机构（年级按映射），课次按生效日改记归属；以前的课补记原机构。
  /// 已结算账本不改写，服务器复算后自动冲销重记未结算的规则金额，已结算或已锁定的只形成待确认调整。
  void apply(StudentReclassPlan plan) {
    if (!plan.ready) throw const AppException('请先为目标机构没有的年级选择对应年级');
    if (db.select('PRAGMA query_only').first.values.first == 1) {
      throw const AppException('会员已到期，资料只读：不能移动学生');
    }
    if (plan.frameworkMode && !RulesInstitutionService.frameworkSupported) {
      throw const AppException(rulesUnsupportedReason);
    }
    final now = _nowIso;
    db.execute('SAVEPOINT student_reclass');
    try {
      _recordMoves(plan, now);
      for (final id in plan.studentIds) {
        db.execute('UPDATE tutoring_classes SET institution_id = ?, grade_level = ?, updated_at = ? WHERE id = ?',
            [plan.targetInstitutionId, plan.studentGrades[id], now, id]);
      }
      for (final e in plan.sessionInstitution.entries) {
        db.execute('UPDATE tutoring_sessions SET institution_id = ?, updated_at = ? WHERE id = ?', [e.value, now, e.key]);
      }
      for (final e in plan.snapshots.entries) {
        db.execute('UPDATE tutoring_sessions SET completion_snapshot = ?, updated_at = ? WHERE id = ?', [e.value, now, e.key]);
      }
      final rf = _rules;
      for (final id in plan.rulesStamp) {
        rf.stampSession(id);
      }
      if (plan.legacyResync.isNotEmpty) {
        final repo = AgendaRepository(db);
        for (final id in plan.legacyResync) {
          final session = repo.sessionById(id);
          final klass = session == null ? null : repo.classById(session.classId);
          if (session == null || klass == null) continue;
          syncSessionSalaryRecord(repo: repo, session: session, tutoringClass: klass, nowIso: now);
        }
      }
      db.execute('RELEASE student_reclass');
    } catch (_) {
      db.execute('ROLLBACK TO student_reclass');
      db.execute('RELEASE student_reclass');
      rethrow;
    }
  }

  /// 学生移动记录（D56，迁移 052）：每名学生追加一条只能追加的 move 事件，含写入前的原值与逐课改动。
  /// 服务器没有声明这张表时（旧服务器，D55）不写，行为与之前相同。须在写入学生与课次之前调用。
  void _recordMoves(StudentReclassPlan plan, String now) {
    if (!studentMoveEventsDeclared()) return;
    final operation = _hex(16);
    final zone = _rules.accountTimezone;
    final effective = plan.effectiveFrom;
    for (final studentId in plan.studentIds) {
      final student = db.select('SELECT institution_id, grade_level FROM tutoring_classes WHERE id = ?', [studentId]);
      if (student.isEmpty) continue;
      final changes = <Map<String, Object?>>[];
      final ids = {...plan.sessionInstitution.keys, ...plan.snapshots.keys};
      for (final r in db.select(
          'SELECT id, class_id, institution_id, completion_snapshot FROM tutoring_sessions WHERE class_id = ?', [studentId])) {
        final id = r['id'] as String;
        if (!ids.contains(id)) continue;
        final fromGrade = _snapshot(r['completion_snapshot'])['gradeLevel'];
        final toGrade = plan.snapshots.containsKey(id) ? _snapshot(plan.snapshots[id])['gradeLevel'] : fromGrade;
        changes.add({
          'sessionId': id,
          'fromInstitutionId': (r['institution_id'] as String?)?.isEmpty == true ? null : r['institution_id'],
          'toInstitutionId': plan.sessionInstitution[id] ?? r['institution_id'],
          if (fromGrade != null) 'fromGradeLevel': fromGrade,
          if (toGrade != null) 'toGradeLevel': toGrade,
        });
      }
      final keptIds = {
        for (final r in db.select('SELECT id FROM tutoring_sessions WHERE class_id = ?', [studentId])) r['id'] as String
      };
      db.execute(
          'INSERT INTO student_institution_events (id, operation_id, kind, reverses_event_id, student_id, from_institution_id, '
          'to_institution_id, from_grade_level, to_grade_level, effective_from, effective_timezone, mode, session_changes, '
          "kept_session_ids, include_settled, reason, created_at) VALUES (?, ?, 'move', NULL, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
          [
            _hex(16), operation, studentId,
            (student.first['institution_id'] as String?)?.isEmpty == true ? null : student.first['institution_id'],
            plan.targetInstitutionId, student.first['grade_level'] ?? '', plan.studentGrades[studentId] ?? student.first['grade_level'] ?? '',
            effective, zone, plan.frameworkMode ? 'framework' : 'legacy',
            jsonEncode(plan.frameworkMode ? changes : const []),
            jsonEncode([for (final k in plan.kept) if (keptIds.contains(k)) k]),
            plan.includeSettled ? 1 : 0, '学生归类', now,
          ]);
    }
  }

  /// 服务器在 bootstrap 中声明了学生移动记录表（迁移 052）。
  static bool Function() studentMoveEventsDeclared = () => false;

  static String _hex(int bytes) {
    final random = Random.secure();
    return List.generate(bytes, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  /// 学生的归属历史：按课次记录的机构连续分段（没有记录机构的旧课按学生当前机构）。
  List<StudentInstitutionInterval> history(String studentId) {
    final names = {for (final r in db.select('SELECT id, name FROM salary_institutions')) r['id']: r['name'] as String};
    final zone = _rules.accountTimezone;
    final rows = [
      for (final r in db.select(
          "SELECT s.*, c.institution_id AS class_institution_id FROM tutoring_sessions s JOIN tutoring_classes c ON c.id = s.class_id "
          "WHERE s.class_id = ? AND s.status = 'completed'",
          [studentId]))
        Map<String, Object?>.of(r)
    ];
    final dated = [
      for (final r in rows)
        (
          date: _sessionDate(r, zone),
          institution: (r['institution_id'] is String && (r['institution_id'] as String).isNotEmpty
              ? r['institution_id']
              : r['class_institution_id']) as String?
        )
    ]..sort((a, b) => a.date.compareTo(b.date));
    final out = <StudentInstitutionInterval>[];
    for (final d in dated) {
      final last = out.isEmpty ? null : out.last;
      if (last != null && last.institutionId == d.institution) {
        out[out.length - 1] = StudentInstitutionInterval(
            last.institutionId, last.institutionName, last.from, d.date, last.lessons + 1);
      } else {
        out.add(StudentInstitutionInterval(
            d.institution, names[d.institution] ?? '未归属机构', d.date, d.date, 1));
      }
    }
    return out;
  }
}
