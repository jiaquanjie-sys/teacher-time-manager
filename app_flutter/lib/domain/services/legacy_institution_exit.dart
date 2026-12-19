import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/transaction.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

/// 旧机构按 calc_mode 识别，不按名称或固定 ID。
bool isLegacyInstitutionRow(Map<String, Object?> row) {
  final mode = '${row['calc_mode'] ?? 'legacy'}'.trim();
  final deletion = '${row['deletion_state'] ?? ''}'.trim();
  return mode != 'rules' && deletion != 'completed';
}

class LegacyExitPreview {
  const LegacyExitPreview({
    required this.sourceInstitutionId,
    required this.sourceName,
    required this.targetInstitutionId,
    required this.studentCount,
    required this.sessionCount,
    required this.unrecordedCount,
    required this.scheduleCount,
    required this.frozenRecordCount,
    required this.frozenAmount,
    required this.settledCount,
    required this.unsettledCount,
    required this.monthlyNet,
    required this.pendingRewards,
    required this.blockers,
    required this.mapping,
  });

  final String sourceInstitutionId;
  final String sourceName;
  final String? targetInstitutionId;
  final int studentCount;
  final int sessionCount;
  final int unrecordedCount;
  final int scheduleCount;
  final int frozenRecordCount;
  final double frozenAmount;
  final int settledCount;
  final int unsettledCount;
  final Map<String, double> monthlyNet;
  final List<Map<String, Object?>> pendingRewards;
  final List<String> blockers;
  final Map<String, Object?> mapping;

  bool get canDelete => blockers.isEmpty;
}

class LegacyInstitutionExitService {
  LegacyInstitutionExitService(this.db, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final Database db;
  final DateTime Function() _now;

  List<Map<String, Object?>> legacyInstitutions() {
    return [
      for (final row in db.select(
          'SELECT id, name, calc_mode, user_visible, deletion_state FROM salary_institutions ORDER BY name'))
        if (isLegacyInstitutionRow(Map<String, Object?>.from(row)))
          Map<String, Object?>.from(row),
    ];
  }

  List<Map<String, Object?>> rulesTargets() {
    return [
      for (final row in db.select(
          "SELECT id, name FROM salary_institutions WHERE calc_mode = 'rules' AND IFNULL(deletion_state, '') != 'completed' AND user_visible = 1 ORDER BY name"))
        Map<String, Object?>.from(row),
    ];
  }

  LegacyExitPreview preview({
    required String sourceInstitutionId,
    String? targetInstitutionId,
    Map<String, String> gradeMapping = const {},
    bool unassignRemaining = false,
    bool deletePendingRewards = false,
  }) {
    final source = _institution(sourceInstitutionId);
    if (!isLegacyInstitutionRow(source)) {
      throw const AppException('只能退出仍处于旧算法状态的机构');
    }
    if (targetInstitutionId != null && targetInstitutionId.trim().isNotEmpty) {
      _assertRulesTarget(targetInstitutionId);
    }
    final sessions = _sessionsOf(sourceInstitutionId);
    final records = _recordsOf(sessions);
    final pending = _pendingRewards(sourceInstitutionId, sessions);
    final blockers = <String>[
      if (pending.isNotEmpty && !deletePendingRewards)
        '还有未确定金额的奖励，不能完成删除',
      if (!unassignRemaining &&
          (targetInstitutionId == null || targetInstitutionId.trim().isEmpty))
        '请选择目标规则机构',
    ];
    if (targetInstitutionId != null && targetInstitutionId.trim().isNotEmpty) {
      blockers.addAll(_mappingBlockers(
        sourceInstitutionId: sourceInstitutionId,
        targetInstitutionId: targetInstitutionId,
        gradeMapping: gradeMapping,
        sessions: sessions,
      ));
    }
    final monthly = <String, double>{};
    var frozenAmount = 0.0;
    var settled = 0;
    var unsettled = 0;
    for (final record in records) {
      final amount =
          ((record['adjusted_amount'] ?? record['calculated_amount']) as num)
              .toDouble();
      frozenAmount += amount;
      if ((record['is_settled'] as int? ?? 0) == 1) {
        settled++;
      } else {
        unsettled++;
      }
      final session = sessions.firstWhere((item) => item['id'] == record['session_id']);
      final stamp = '${session['actual_start'] ?? session['scheduled_at'] ?? ''}';
      final month = stamp.length >= 7 ? stamp.substring(0, 7) : 'unknown';
      monthly[month] = (monthly[month] ?? 0) + amount;
    }
    return LegacyExitPreview(
      sourceInstitutionId: sourceInstitutionId,
      sourceName: '${source['name']}',
      targetInstitutionId: targetInstitutionId,
      studentCount: _classesOf(sourceInstitutionId).length,
      sessionCount: sessions.length,
      unrecordedCount: sessions
          .where((row) =>
              row['status'] == 'scheduled' || row['status'] == 'rescheduled')
          .length,
      scheduleCount: db
          .select(
            'SELECT COUNT(*) n FROM tutoring_schedules WHERE class_id IN (SELECT id FROM tutoring_classes WHERE institution_id = ?)',
            [sourceInstitutionId],
          )
          .first['n'] as int,
      frozenRecordCount: records.length,
      frozenAmount: frozenAmount,
      settledCount: settled,
      unsettledCount: unsettled,
      monthlyNet: monthly,
      pendingRewards: pending,
      blockers: blockers,
      mapping: {
        'sourceInstitutionId': sourceInstitutionId,
        'targetInstitutionId': targetInstitutionId,
        'gradeMapping': gradeMapping,
        'unassignRemaining': unassignRemaining,
        'deletePendingRewards': deletePendingRewards,
      },
    );
  }

  String backupTo(String directory) {
    Directory(directory).createSync(recursive: true);
    final path =
        '$directory/legacy-exit-${_now().toUtc().millisecondsSinceEpoch}.db';
    db.execute('VACUUM INTO ?', [path]);
    return path;
  }

  /// 在当前库执行退出。调用方必须先备份，并只对测试库或副本操作真实转换前的验证。
  LegacyExitPreview apply({
    required String sourceInstitutionId,
    required String targetInstitutionId,
    Map<String, String> gradeMapping = const {},
    String? backupPath,
  }) {
    final existingJob = db.select(
      "SELECT state FROM legacy_institution_exit_jobs WHERE id = ?",
      ['legacy-exit-$sourceInstitutionId'],
    );
    if (existingJob.isNotEmpty && existingJob.first['state'] == 'completed') {
      return LegacyExitPreview(
        sourceInstitutionId: sourceInstitutionId,
        sourceName: '${_institution(sourceInstitutionId)['name']}',
        targetInstitutionId: targetInstitutionId,
        studentCount: 0,
        sessionCount: 0,
        unrecordedCount: 0,
        scheduleCount: 0,
        frozenRecordCount: db
            .select(
              "SELECT COUNT(*) n FROM legacy_institution_exit_items WHERE job_id = ? AND kind = 'salary_record'",
              ['legacy-exit-$sourceInstitutionId'],
            )
            .first['n'] as int,
        frozenAmount: 0,
        settledCount: 0,
        unsettledCount: 0,
        monthlyNet: const {},
        pendingRewards: const [],
        blockers: const [],
        mapping: {
          'sourceInstitutionId': sourceInstitutionId,
          'targetInstitutionId': targetInstitutionId,
          'gradeMapping': gradeMapping,
        },
      );
    }
    final preview = this.preview(
      sourceInstitutionId: sourceInstitutionId,
      targetInstitutionId: targetInstitutionId,
      gradeMapping: gradeMapping,
    );
    if (preview.blockers.isNotEmpty) {
      throw AppException(preview.blockers.first);
    }
    final nowIso = _now().toUtc().toIso8601String();
    final jobId = 'legacy-exit-$sourceInstitutionId';
    return inTransaction(db, () {
      db.execute(
        'INSERT INTO legacy_institution_exit_jobs(id, source_institution_id, target_institution_id, state, mapping_json, preview_json, backup_path, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET target_institution_id=excluded.target_institution_id, state=excluded.state, mapping_json=excluded.mapping_json, preview_json=excluded.preview_json, backup_path=excluded.backup_path, updated_at=excluded.updated_at',
        [
          jobId,
          sourceInstitutionId,
          targetInstitutionId,
          'converting',
          jsonEncode(preview.mapping),
          jsonEncode({
            'studentCount': preview.studentCount,
            'sessionCount': preview.sessionCount,
            'frozenRecordCount': preview.frozenRecordCount,
            'frozenAmount': preview.frozenAmount,
            'settledCount': preview.settledCount,
            'unsettledCount': preview.unsettledCount,
            'monthlyNet': preview.monthlyNet,
          }),
          backupPath,
          nowIso,
          nowIso,
        ],
      );
      db.execute(
        "UPDATE tutoring_sessions SET institution_id = ? WHERE (institution_id IS NULL OR institution_id = '') AND class_id IN (SELECT id FROM tutoring_classes WHERE institution_id = ?)",
        [sourceInstitutionId, sourceInstitutionId],
      );
      db.execute(
        "UPDATE tutoring_sessions SET institution_id = ? WHERE status NOT IN ('scheduled', 'rescheduled') AND class_id IN (SELECT id FROM tutoring_classes WHERE institution_id = ?)",
        [sourceInstitutionId, sourceInstitutionId],
      );
      _freezeHistory(jobId, sourceInstitutionId, preview);
      _transferUnrecorded(
        sourceInstitutionId: sourceInstitutionId,
        targetInstitutionId: targetInstitutionId,
        gradeMapping: gradeMapping,
        nowIso: nowIso,
      );
      final after = this.preview(
        sourceInstitutionId: sourceInstitutionId,
        targetInstitutionId: targetInstitutionId,
        gradeMapping: gradeMapping,
      );
      if (after.unrecordedCount > 0 || after.scheduleCount > 0) {
        throw const AppException('未记课程或排课尚未转移完成，已取消本次退出');
      }
      if (after.pendingRewards.isNotEmpty) {
        throw const AppException('还有未确定金额的奖励，不能完成删除');
      }
      _assertConserved(preview, sourceInstitutionId);
      db.execute(
        "UPDATE salary_institutions SET user_visible = 0, deletion_state = 'completed', updated_at = ? WHERE id = ?",
        [nowIso, sourceInstitutionId],
      );
      db.execute(
        "UPDATE legacy_institution_exit_jobs SET state = 'completed', updated_at = ? WHERE id = ?",
        [nowIso, jobId],
      );
      return preview;
    });
  }

  /// 删除未确定奖励，把仍挂在来源机构的数据改成无机构单纯数据，并冻结历史金额。
  /// 已转到其他规则机构的学生保持原归属；其未记课程回到该学生当前规则机构。
  LegacyExitPreview applyPlainDataExit({
    required String sourceInstitutionId,
    String? backupPath,
  }) {
    final existingJob = db.select(
      "SELECT state FROM legacy_institution_exit_jobs WHERE id = ?",
      ['legacy-exit-$sourceInstitutionId'],
    );
    if (existingJob.isNotEmpty && existingJob.first['state'] == 'completed') {
      return previewAfterCompleted(sourceInstitutionId);
    }
    final preview = this.preview(
      sourceInstitutionId: sourceInstitutionId,
      unassignRemaining: true,
      deletePendingRewards: true,
    );
    if (preview.blockers.isNotEmpty) {
      throw AppException(preview.blockers.first);
    }
    final nowIso = _now().toUtc().toIso8601String();
    final jobId = 'legacy-exit-$sourceInstitutionId';
    return inTransaction(db, () {
      db.execute(
        'INSERT INTO legacy_institution_exit_jobs(id, source_institution_id, target_institution_id, state, mapping_json, preview_json, backup_path, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(id) DO UPDATE SET target_institution_id=excluded.target_institution_id, state=excluded.state, mapping_json=excluded.mapping_json, preview_json=excluded.preview_json, backup_path=excluded.backup_path, updated_at=excluded.updated_at',
        [
          jobId,
          sourceInstitutionId,
          null,
          'converting',
          jsonEncode(preview.mapping),
          jsonEncode({
            'studentCount': preview.studentCount,
            'sessionCount': preview.sessionCount,
            'frozenRecordCount': preview.frozenRecordCount,
            'frozenAmount': preview.frozenAmount,
            'settledCount': preview.settledCount,
            'unsettledCount': preview.unsettledCount,
            'monthlyNet': preview.monthlyNet,
          }),
          backupPath,
          nowIso,
          nowIso,
        ],
      );
      _deletePendingRewards(sourceInstitutionId, nowIso);
      if (_pendingRewards(sourceInstitutionId, _sessionsOf(sourceInstitutionId))
          .isNotEmpty) {
        throw const AppException('还有未确定金额的奖励，不能完成删除');
      }
      _freezeHistory(jobId, sourceInstitutionId, preview);
      _restoreMovedStudentUnrecorded(sourceInstitutionId, nowIso);
      _unassignRemaining(sourceInstitutionId, nowIso);
      final leftoverClasses = _classesOf(sourceInstitutionId);
      final leftoverSchedules = db
          .select(
            'SELECT COUNT(*) n FROM tutoring_schedules WHERE class_id IN (SELECT id FROM tutoring_classes WHERE institution_id = ?)',
            [sourceInstitutionId],
          )
          .first['n'] as int;
      if (leftoverClasses.isNotEmpty || leftoverSchedules > 0) {
        throw const AppException('来源机构名下数据尚未改成单纯数据，已取消本次退出');
      }
      _assertConserved(preview, sourceInstitutionId);
      db.execute(
        "UPDATE salary_institutions SET name = '已删除机构', user_visible = 0, is_default = 0, deletion_state = 'completed', updated_at = ? WHERE id = ?",
        [nowIso, sourceInstitutionId],
      );
      db.execute(
        "UPDATE legacy_institution_exit_jobs SET state = 'completed', updated_at = ? WHERE id = ?",
        [nowIso, jobId],
      );
      return preview;
    });
  }

  LegacyExitPreview previewAfterCompleted(String sourceInstitutionId) {
    return LegacyExitPreview(
      sourceInstitutionId: sourceInstitutionId,
      sourceName: '${_institution(sourceInstitutionId)['name']}',
      targetInstitutionId: null,
      studentCount: 0,
      sessionCount: 0,
      unrecordedCount: 0,
      scheduleCount: 0,
      frozenRecordCount: db
          .select(
            "SELECT COUNT(*) n FROM legacy_institution_exit_items WHERE job_id = ? AND kind = 'salary_record'",
            ['legacy-exit-$sourceInstitutionId'],
          )
          .first['n'] as int,
      frozenAmount: 0,
      settledCount: 0,
      unsettledCount: 0,
      monthlyNet: const {},
      pendingRewards: const [],
      blockers: const [],
      mapping: {
        'sourceInstitutionId': sourceInstitutionId,
        'unassignRemaining': true,
        'deletePendingRewards': true,
      },
    );
  }

  void _deletePendingRewards(String sourceInstitutionId, String nowIso) {
    for (final session in _sessionsOf(sourceInstitutionId)) {
      if (session['lesson_type'] != 'trial') continue;
      final notes = '${session['notes'] ?? ''}';
      if (notes.contains('｜奖励禁用') || isTrialConversionRewardGranted(notes)) {
        continue;
      }
      final pending = isTrialConversionRewardPending(notes) ||
          (notes.contains(trialConversionPrefix) &&
              extractConvertedClassId(notes) != null &&
              !isTrialConversionRewardGranted(notes) &&
              !isTrialConversionRewardPending(notes));
      if (!pending) continue;
      db.execute(
        'UPDATE tutoring_sessions SET notes = ?, updated_at = ? WHERE id = ?',
        [disablePendingTrialConversionReward(notes), nowIso, session['id']],
      );
    }
  }

  void _restoreMovedStudentUnrecorded(String sourceInstitutionId, String nowIso) {
    db.execute(
      "UPDATE tutoring_sessions SET institution_id = ("
      "SELECT c.institution_id FROM tutoring_classes c WHERE c.id = tutoring_sessions.class_id"
      "), updated_at = ? "
      "WHERE status IN ('scheduled', 'rescheduled') "
      "AND institution_id = ? "
      "AND class_id IN ("
      "SELECT c.id FROM tutoring_classes c "
      "JOIN salary_institutions i ON i.id = c.institution_id "
      "WHERE IFNULL(c.institution_id, '') != ? AND i.calc_mode = 'rules'"
      ")",
      [nowIso, sourceInstitutionId, sourceInstitutionId],
    );
  }

  void _unassignRemaining(String sourceInstitutionId, String nowIso) {
    db.execute(
      "UPDATE tutoring_sessions SET institution_id = NULL, updated_at = ? "
      "WHERE class_id IN (SELECT id FROM tutoring_classes WHERE institution_id = ?)",
      [nowIso, sourceInstitutionId],
    );
    db.execute(
      'UPDATE tutoring_classes SET institution_id = NULL, updated_at = ? WHERE institution_id = ?',
      [nowIso, sourceInstitutionId],
    );
    if (_table('trial_lessons')) {
      db.execute(
        'UPDATE trial_lessons SET institution_id = NULL, updated_at = ? WHERE institution_id = ?',
        [nowIso, sourceInstitutionId],
      );
    }
    if (_table('salary_payroll_student_institutions')) {
      db.execute(
        "DELETE FROM salary_payroll_student_institutions WHERE institution_id = ? "
        "AND student_id NOT IN (SELECT id FROM tutoring_classes WHERE institution_id IS NOT NULL AND institution_id != '')",
        [sourceInstitutionId],
      );
    }
  }

  void _freezeHistory(
    String jobId,
    String sourceInstitutionId,
    LegacyExitPreview preview,
  ) {
    final sessions = _sessionsOf(sourceInstitutionId);
    for (final record in _recordsOf(sessions)) {
      db.execute(
        'UPDATE salary_records SET legacy_frozen = 1 WHERE id = ?',
        [record['id']],
      );
      db.execute(
        'INSERT OR IGNORE INTO legacy_institution_exit_items(job_id, kind, source_id, amount, settled, payload_json) VALUES (?, ?, ?, ?, ?, ?)',
        [
          jobId,
          'salary_record',
          record['id'],
          record['adjusted_amount'] ?? record['calculated_amount'],
          record['is_settled'],
          jsonEncode({
            'sessionId': record['session_id'],
            'calculatedAmount': record['calculated_amount'],
            'adjustedAmount': record['adjusted_amount'],
            'settledAt': record['settled_at'],
          }),
        ],
      );
    }
    if (_table('salary_rewards')) {
      for (final reward in db.select(
          'SELECT * FROM salary_rewards WHERE institution_id = ?',
          [sourceInstitutionId])) {
        db.execute(
          'INSERT OR IGNORE INTO legacy_institution_exit_items(job_id, kind, source_id, amount, settled, payload_json) VALUES (?, ?, ?, ?, ?, ?)',
          [
            jobId,
            'salary_reward',
            reward['id'],
            reward['amount'],
            0,
            jsonEncode(Map<String, Object?>.from(reward)),
          ],
        );
      }
    }
    if (_table('salary_reversals')) {
      for (final reversal in db.select('SELECT * FROM salary_reversals')) {
        db.execute(
          'INSERT OR IGNORE INTO legacy_institution_exit_items(job_id, kind, source_id, amount, settled, payload_json) VALUES (?, ?, ?, ?, ?, ?)',
          [
            jobId,
            'salary_reversal',
            reversal['id'],
            reversal['amount'] ?? reversal['amount_fen'],
            1,
            jsonEncode(Map<String, Object?>.from(reversal)),
          ],
        );
      }
    }
  }

  void _transferUnrecorded({
    required String sourceInstitutionId,
    required String targetInstitutionId,
    required Map<String, String> gradeMapping,
    required String nowIso,
  }) {
    final classes = _classesOf(sourceInstitutionId);
    for (final klass in classes) {
      final grade = '${klass['grade_level']}';
      final mapped = gradeMapping[grade] ?? grade;
      db.execute(
        'UPDATE tutoring_classes SET institution_id = ?, grade_level = ?, updated_at = ? WHERE id = ?',
        [targetInstitutionId, mapped, nowIso, klass['id']],
      );
    }
    db.execute(
      "UPDATE tutoring_sessions SET institution_id = ?, updated_at = ? "
      "WHERE status IN ('scheduled', 'rescheduled') AND ("
      "institution_id = ? OR class_id IN (SELECT id FROM tutoring_classes WHERE institution_id = ?))",
      [
        targetInstitutionId,
        nowIso,
        sourceInstitutionId,
        targetInstitutionId,
      ],
    );
  }

  void _assertConserved(LegacyExitPreview before, String sourceInstitutionId) {
    final jobId = 'legacy-exit-$sourceInstitutionId';
    final items = db.select(
      "SELECT amount, settled FROM legacy_institution_exit_items WHERE job_id = ? AND kind = 'salary_record'",
      [jobId],
    );
    if (items.length != before.frozenRecordCount) {
      throw const AppException('历史金额笔数在退出后不一致，已取消');
    }
    var amount = 0.0;
    var settled = 0;
    for (final item in items) {
      amount += (item['amount'] as num?)?.toDouble() ?? 0;
      if ((item['settled'] as int? ?? 0) == 1) settled++;
    }
    if ((amount - before.frozenAmount).abs() > 0.001 ||
        settled != before.settledCount) {
      throw const AppException('历史金额或结算状态在退出后不一致，已取消');
    }
    final frozen = db.select(
      'SELECT COUNT(*) n, ROUND(SUM(COALESCE(adjusted_amount, calculated_amount)), 2) amount FROM salary_records WHERE legacy_frozen = 1 AND id IN (SELECT source_id FROM legacy_institution_exit_items WHERE job_id = ? AND kind = \'salary_record\')',
      [jobId],
    ).first;
    if ((frozen['n'] as int) != before.frozenRecordCount) {
      throw const AppException('冻结后的历史薪资笔数不一致，已取消');
    }
  }

  List<String> _mappingBlockers({
    required String sourceInstitutionId,
    required String targetInstitutionId,
    required Map<String, String> gradeMapping,
    required List<Map<String, Object?>> sessions,
  }) {
    final reasons = <String>[];
    final targetGrades = {
      for (final row in db.select(
          'SELECT grade_level FROM salary_institution_grade_rates WHERE institution_id = ?',
          [targetInstitutionId]))
        '${row['grade_level']}',
    };
    final needed = <String>{
      for (final klass in _classesOf(sourceInstitutionId)) '${klass['grade_level']}',
    };
    for (final grade in needed) {
      final mapped = gradeMapping[grade] ?? grade;
      if (targetGrades.isNotEmpty && !targetGrades.contains(mapped)) {
        reasons.add('缺少年级映射：$grade');
      }
    }
    if (!RulesInstitutionService.frameworkSupported) {
      reasons.add(rulesInstitutionUnconfirmedMessage);
    } else {
      final usable = RulesInstitutionService.usableForNewStudents(
        AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)),
      );
      if (!usable.any((item) => item.id == targetInstitutionId)) {
        reasons.add('目标机构规则绑定不可用');
      }
    }
    return reasons;
  }

  void _assertRulesTarget(String institutionId) {
    final row = _institution(institutionId);
    if ('${row['calc_mode']}' != 'rules') {
      throw const AppException('目标机构必须是规则机构');
    }
  }

  Map<String, Object?> _institution(String id) {
    final rows = db.select('SELECT * FROM salary_institutions WHERE id = ?', [id]);
    if (rows.isEmpty) throw const AppException('机构不存在');
    return Map<String, Object?>.from(rows.first);
  }

  List<Map<String, Object?>> _classesOf(String institutionId) => [
        for (final row in db.select(
            'SELECT * FROM tutoring_classes WHERE institution_id = ?',
            [institutionId]))
          Map<String, Object?>.from(row),
      ];

  List<Map<String, Object?>> _sessionsOf(String institutionId) {
    final classIds = {
      for (final row in _classesOf(institutionId)) '${row['id']}',
    };
    return [
      for (final row in db.select('SELECT * FROM tutoring_sessions'))
        if (row['institution_id'] == institutionId ||
            classIds.contains(row['class_id']))
          Map<String, Object?>.from(row),
    ];
  }

  List<Map<String, Object?>> _recordsOf(List<Map<String, Object?>> sessions) {
    final ids = {for (final session in sessions) '${session['id']}'};
    return [
      for (final row in db.select('SELECT * FROM salary_records'))
        if (ids.contains(row['session_id'])) Map<String, Object?>.from(row),
    ];
  }

  List<Map<String, Object?>> _pendingRewards(
    String institutionId,
    List<Map<String, Object?>> sessions,
  ) {
    final pending = <Map<String, Object?>>[];
    for (final session in sessions) {
      if (session['lesson_type'] != 'trial') continue;
      final notes = '${session['notes'] ?? ''}';
      if (notes.contains('｜奖励禁用')) {
        continue;
      } else if (isTrialConversionRewardPending(notes) &&
          !isTrialConversionRewardGranted(notes)) {
        pending.add({
          'type': 'trial_conversion_pending',
          'sessionId': session['id'],
          'status': session['status'],
          'hours': extractTrialConversionRewardPendingHours(notes),
          'notes': notes,
        });
      } else if (notes.contains(trialConversionPrefix) &&
          extractConvertedClassId(notes) != null &&
          !isTrialConversionRewardGranted(notes) &&
          !isTrialConversionRewardPending(notes)) {
        pending.add({
          'type': 'trial_conversion_unmarked',
          'sessionId': session['id'],
          'status': session['status'],
          'notes': notes,
        });
      }
    }
    if (_table('salary_obligations')) {
      for (final row in db.select(
          "SELECT id, status, remaining FROM salary_obligations WHERE institution_id = ? AND status = 'active'",
          [institutionId])) {
        pending.add({
          'type': 'rules_obligation_active',
          'sessionId': row['id'],
          'remaining': row['remaining'],
        });
      }
    }
    return pending;
  }

  bool _table(String name) => db
      .select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [name])
      .isNotEmpty;
}
