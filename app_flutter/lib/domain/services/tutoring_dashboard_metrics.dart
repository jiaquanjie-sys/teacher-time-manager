import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/services/conversion_reward_service.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/models/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/pending_rules_salary.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';

typedef _LessonBucket = String;

const _bucketNoShow = 'noShow';
const _bucketFormal = 'formal';
const _bucketTrial = 'trial';
const _bucketReward = 'conversionReward';

class _Cell {
  int sessionCount = 0;
  double hours = 0;
  double salary = 0;
}

class _Accumulator {
  _Accumulator(this.gradeLabel);

  String gradeLabel;
  final noShow = _Cell();
  final noShowDetails = <String>[];
  final formal = _Cell();
  final trial = _Cell();
  final conversionReward = _Cell();
  final rewardDetails = <String>[];

  _Cell of(_LessonBucket bucket) {
    return switch (bucket) {
      _bucketNoShow => noShow,
      _bucketTrial => trial,
      _bucketReward => conversionReward,
      _ => formal,
    };
  }

  bool get hasData =>
      noShow.sessionCount > 0 ||
      formal.sessionCount > 0 ||
      trial.sessionCount > 0 ||
      conversionReward.sessionCount > 0 ||
      formal.hours > 0 ||
      trial.hours > 0 ||
      conversionReward.hours > 0 ||
      formal.salary > 0 ||
      trial.salary > 0 ||
      conversionReward.salary > 0;
}

typedef _InstitutionMap = Map<String, Map<String, _Accumulator>>;

String _gradeRateKey(String gradeLevel, String rateKind) =>
    '$gradeLevel\x1f$rateKind';

String _institutionKeyForClass(TutoringClass tutoringClass) {
  if (hasCustomHourlyRate(tutoringClass.customHourlyRate)) {
    return customInstitutionKey;
  }
  return tutoringClass.institutionId ?? defaultInstitutionId;
}

const presetInstitutionIds = {'inst-default', 'inst-ruixue'};

/// 旧预置机构都已删除，或已带服务器编号改用新规则后，薪资明细不再加「（新规则）」。
/// 「（旧算法）」和「按新规则计算」说明保持原样。
bool presetCleanupFinished(Iterable<SalaryInstitution> institutions) {
  for (final item in institutions) {
    if (!presetInstitutionIds.contains(item.id)) continue;
    if (item.deletionState == 'completed') continue;
    if (item.rulesMode && item.publicCode.trim().isNotEmpty) continue;
    return false;
  }
  return true;
}

String institutionDisplayName(
  SalaryInstitution item,
  Iterable<SalaryInstitution> institutions,
) {
  if (item.deletionState == 'completed') return '已删除机构';
  if (!item.rulesMode) return '${item.name}（旧算法）';
  if (presetCleanupFinished(institutions)) return item.name;
  return '${item.name}（新规则）';
}

String _institutionNameForKey(
    String institutionId, List<SalaryInstitution> institutions, [Map<String,String> names = const {}]) {
  if (names.containsKey(institutionId)) return names[institutionId]!;
  if (institutionId == customInstitutionKey) return '自定义单价';
  final item = institutions.where((item) => item.id == institutionId).firstOrNull;
  if (item == null) return institutionId;
  return institutionDisplayName(item, institutions);
}

void _addToBucket(
  _InstitutionMap map, {
  required String institutionId,
  required String gradeLevel,
  required String gradeLabel,
  required String rateKind,
  required _LessonBucket bucket,
  required int sessionCount,
  required double hours,
  required double salary,
  String? rewardDetail,
}) {
  final institutionMap = map.putIfAbsent(institutionId, () => {});
  final key = _gradeRateKey(gradeLevel, rateKind);
  final row = institutionMap.putIfAbsent(key, () => _Accumulator(gradeLabel));
  if (row.gradeLabel.isEmpty) row.gradeLabel = gradeLabel;
  final cell = row.of(bucket);
  cell.sessionCount += sessionCount;
  cell.hours += hours;
  cell.salary += salary;
  if (rewardDetail != null) {
    if (bucket == _bucketNoShow) {
      row.noShowDetails.add(rewardDetail);
    } else {
      row.rewardDetails.add(rewardDetail);
    }
  }
}

TutoringGradeCellStats _toCell(_Cell cell) {
  return TutoringGradeCellStats(
    sessionCount: cell.sessionCount,
    hours: roundMoney(cell.hours),
    salary: roundMoney(cell.salary),
  );
}

List<TutoringGradeBreakdownRow> _institutionMapToGradeRows(
  Map<String, _Accumulator> institutionMap,
) {
  final rows = <TutoringGradeBreakdownRow>[];
  for (final entry in institutionMap.entries) {
    final row = entry.value;
    if (!row.hasData) continue;
    final separator = entry.key.indexOf('\x1f');
    final gradeLevel = entry.key.substring(0, separator);
    final rateKind = entry.key.substring(separator + 1);
    if (rateKind != hourlyRateKindStandard &&
        rateKind != hourlyRateKindCustom) {
      continue;
    }
    rows.add(
      TutoringGradeBreakdownRow(
        gradeLevel: gradeLevel,
        label: row.gradeLabel.isEmpty ? gradeLevel : row.gradeLabel,
        rateKind: rateKind,
        noShow: _toCell(row.noShow),
        noShowDetails: List.unmodifiable(row.noShowDetails),
        formal: _toCell(row.formal),
        trial: _toCell(row.trial),
        conversionReward: _toCell(row.conversionReward),
        rewardDetails: List.unmodifiable(row.rewardDetails),
      ),
    );
  }
  _sortBreakdownRows(rows);
  return rows;
}

int _complexSalaryRowRank(String gradeLevel) {
  if (gradeLevel.startsWith('__complex_base__')) return 0;
  if (gradeLevel.startsWith('__complex_ladder__')) return 1;
  if (gradeLevel.startsWith('__overtime__')) return 3;
  return 2;
}

void _sortBreakdownRows(List<TutoringGradeBreakdownRow> rows) {
  rows.sort((left, right) {
    final byKind = _complexSalaryRowRank(left.gradeLevel)
        .compareTo(_complexSalaryRowRank(right.gradeLevel));
    if (byKind != 0) return byKind;
    final byLabel = left.label.compareTo(right.label);
    return byLabel != 0 ? byLabel : left.rateKind.compareTo(right.rateKind);
  });
}

List<TutoringGradeBreakdownRow> _flatten(_InstitutionMap map) {
  final rows = <TutoringGradeBreakdownRow>[];
  for (final institutionMap in map.values) {
    rows.addAll(_institutionMapToGradeRows(institutionMap));
  }
  _sortBreakdownRows(rows);
  return rows;
}

int _institutionSortRank(
    String institutionId, List<SalaryInstitution> institutions) {
  if (institutionId == customInstitutionKey) return 10000;
  final institution =
      institutions.where((item) => item.id == institutionId).firstOrNull;
  if (institution?.isDefault == true) return 0;
  return 100;
}

List<TutoringInstitutionBreakdownGroup> _toInstitutionGroups(
  _InstitutionMap map,
  List<SalaryInstitution> institutions, [
  Map<String, double>? overtimeByInstitution,
  Map<String, String> extraNames = const {},
]) {
  final groups = <TutoringInstitutionBreakdownGroup>[];
  final seen = <String>{};
  for (final entry in map.entries) {
    final grades = _institutionMapToGradeRows(entry.value);
    final overtime = overtimeByInstitution?[entry.key] ?? 0;
    if (grades.isEmpty && overtime <= 0) continue;
    seen.add(entry.key);
    groups.add(
      TutoringInstitutionBreakdownGroup(
        institutionId: entry.key,
        institutionName: _institutionNameForKey(entry.key, institutions, extraNames),
        grades: grades,
        overtimeBonusSalary: overtime > 0 ? overtime : null,
      ),
    );
  }
  if (overtimeByInstitution != null) {
    for (final entry in overtimeByInstitution.entries) {
      if (entry.value <= 0 || seen.contains(entry.key)) continue;
      groups.add(
        TutoringInstitutionBreakdownGroup(
          institutionId: entry.key,
          institutionName: _institutionNameForKey(entry.key, institutions, extraNames),
          grades: const [],
          overtimeBonusSalary: entry.value,
        ),
      );
    }
  }
  groups.sort((left, right) {
    final rank = _institutionSortRank(left.institutionId, institutions) -
        _institutionSortRank(right.institutionId, institutions);
    if (rank != 0) return rank;
    return left.institutionName.compareTo(right.institutionName);
  });
  return groups;
}

List<TutoringGradeBreakdownRow> _overtimeRows(
  Map<String, double> overtimeByInstitution,
  List<SalaryInstitution> institutions,
) {
  return [
    for (final entry in overtimeByInstitution.entries)
      if (entry.value > 0)
        TutoringGradeBreakdownRow(
          gradeLevel: '__overtime__:${entry.key}',
          label: '${_institutionNameForKey(entry.key, institutions)} · 超课时奖励',
          rateKind: hourlyRateKindStandard,
          formal: TutoringGradeCellStats(
            sessionCount: 0,
            hours: 0,
            salary: entry.value,
          ),
          trial: TutoringGradeCellStats.empty,
          conversionReward: TutoringGradeCellStats.empty,
        ),
  ];
}

double _sumBreakdown(_InstitutionMap map, String field) {
  var total = 0.0;
  for (final institutionMap in map.values) {
    for (final row in institutionMap.values) {
      if (field == 'hours') {
        total +=
            row.formal.hours + row.trial.hours + row.conversionReward.hours;
      } else {
        total += row.noShow.salary +
            row.formal.salary +
            row.trial.salary +
            row.conversionReward.salary;
      }
    }
  }
  return roundMoney(total);
}

_LessonBucket _lessonBucket(TutoringSession session) {
  if (session.isNoShow) return _bucketNoShow;
  if (session.lessonType == LessonType.trial) return _bucketTrial;
  if (isConversionRewardSession(
    lessonType: lessonTypeToSql(session.lessonType),
    notes: session.notes,
  )) {
    return _bucketReward;
  }
  return _bucketFormal;
}

bool _sessionAnchoredInPeriod(
    TutoringSession session, DateTime start, DateTime end) {
  if (session.status == TutoringSessionStatus.cancelled) return false;
  final raw = session.status == TutoringSessionStatus.completed
      ? (session.actualStart ?? session.scheduledAt)
      : session.scheduledAt;
  final at = DateTime.tryParse(raw)?.toLocal();
  if (at == null) return false;
  return !at.isBefore(start) && at.isBefore(end);
}

bool sessionBelongsToTutoringPeriod(
  TutoringSession session,
  DateTime start,
  DateTime end,
) {
  if (session.status != TutoringSessionStatus.completed ||
      session.durationMinutes == null) {
    return false;
  }
  final at =
      DateTime.tryParse(session.actualStart ?? session.scheduledAt)?.toLocal();
  if (at == null) return false;
  return !at.isBefore(start) && at.isBefore(end);
}

double _resolveRewardHours(
  TutoringSession session,
  TutoringClass tutoringClass,
  List<SalaryInstitution> institutions,
) {
  final fromNotes = extractConversionRewardHours(session.notes);
  if (fromNotes != null) return fromNotes;
  final config = resolveConversionRewardHours(
    tutoringClass.institutionId,
    tutoringClass.gradeLevel,
    institutions,
  );
  if (config > 0) return config;
  final minutes = session.durationMinutes;
  if (minutes == null) return 0;
  return (minutes / 60 * 100).round() / 100;
}

double _rewardSalary(
  TutoringSession session,
  TutoringClass tutoringClass,
  List<SalaryInstitution> institutions,
  double? institutionHourlyRate,
) {
  return calculateConversionRewardSalary(
    gradeLevel: tutoringClass.gradeLevel,
    rewardHours: _resolveRewardHours(session, tutoringClass, institutions),
    customHourlyRate: tutoringClass.customHourlyRate,
    institutionHourlyRate: institutionHourlyRate,
  );
}

bool _classUsesComplexSalary(
  TutoringClass tutoringClass,
  List<SalaryInstitution> institutions,
) {
  final institutionId = tutoringClass.institutionId ?? defaultInstitutionId;
  final institution =
      institutions.where((item) => item.id == institutionId).firstOrNull;
  return institution?.complexSalaryRule?.isUsable == true;
}

double _calculatePeriodSalary({
  required List<TutoringSession> sessions,
  required List<SalaryRecord> records,
  required List<TutoringClass> classes,
  required List<SalaryInstitution> institutions,
  required DateTime start,
  required DateTime end,
  double complexSalaryTotal = 0,
  Set<String> rulesPriced = const {},
  Set<String> replacedSessions = const {},
  TutoringClass? Function(TutoringSession)? resolveClass,
}) {
  final sessionById = {for (final item in sessions) item.id: item};
  final classById = {for (final item in classes) item.id: item};
  var adjusted = 0.0;
  for (final record in records) {
    final session = sessionById[record.sessionId];
    if (session == null ||
        !sessionBelongsToTutoringPeriod(session, start, end)) {
      continue;
    }
    if (replacedSessions.contains(session.id)) continue;
    final tutoringClass = resolveClass == null ? classById[session.classId] : resolveClass(session);
    if (tutoringClass != null &&
        isRegularFormalTutoringSession(session) &&
        !rulesPriced.contains(session.id) &&
        _classUsesComplexSalary(tutoringClass, institutions)) {
      continue;
    }
    adjusted +=
        effectiveRecordAmount(record.calculatedAmount, record.adjustedAmount);
  }
  final periodSessions = [
    for (final session in sessions)
      if (sessionBelongsToTutoringPeriod(session, start, end) &&
          !rulesPriced.contains(session.id))
        session,
  ];
  adjusted +=
      computeInstitutionOvertimeBonus(institutions, classes, periodSessions,resolveClass:resolveClass);
  return roundMoney(adjusted + complexSalaryTotal);
}

class _ComplexMonthHours {
  final hoursByGrade = <String, double>{};
  var sessionCount = 0;

  void add(String gradeLevel, double hours) {
    hoursByGrade[gradeLevel] = (hoursByGrade[gradeLevel] ?? 0) + hours;
    sessionCount += 1;
  }
}

void _addComplexMonthHours(
  Map<String, Map<String, _ComplexMonthHours>> sink, {
  required String institutionId,
  required DateTime at,
  required String gradeLevel,
  required double hours,
}) {
  final yearMonth = '${at.year}-${at.month.toString().padLeft(2, '0')}';
  final byMonth = sink.putIfAbsent(institutionId, () => {});
  final bucket = byMonth.putIfAbsent(yearMonth, () => _ComplexMonthHours());
  bucket.add(gradeLevel, hours);
}

void _injectComplexSalaryLines(
  _InstitutionMap map, {
  required String institutionId,
  required ComplexSalaryBreakdown breakdown,
  required bool prefixMonth,
}) {
  for (final line
      in complexSalaryDisplayLines(breakdown, prefixMonth: prefixMonth)) {
    if (line.amount <= 0) continue;
    _addToBucket(
      map,
      institutionId: institutionId,
      gradeLevel: line.key,
      gradeLabel: line.label,
      rateKind: hourlyRateKindStandard,
      bucket: _bucketFormal,
      sessionCount: 0,
      hours: 0,
      salary: line.amount,
    );
  }
}

void _addClassMetrics({
  _InstitutionMap? salary,
  _InstitutionMap? hours,
  required TutoringClass tutoringClass,
  required List<SalaryInstitution> institutions,
  required String rateKind,
  required _LessonBucket bucket,
  required int sessionCount,
  required double hourValue,
  required double salaryValue,
  TutoringSession? rewardSession,
}) {
  final rewardAt = rewardSession == null
      ? null
      : DateTime.tryParse(
              rewardSession.actualStart ?? rewardSession.scheduledAt)
          ?.toLocal();
  final rewardHours = rewardSession == null
      ? 0.0
      : _resolveRewardHours(rewardSession, tutoringClass, institutions);
  final rewardDetail = bucket == _bucketNoShow && rewardSession != null
      ? '${tutoringClass.name} · ${tutoringClass.subject}\n鸽子课时间：${rewardAt?.toString().substring(0, 16) ?? "日期未知"}\n原排课时长：${((rewardSession.durationMinutes ?? 0) / 60).toStringAsFixed(2)} 小时\n半价课费：¥${salaryValue.toStringAsFixed(2)}'
      : bucket == _bucketReward && rewardSession != null
          ? '${tutoringClass.name} · ${tutoringClass.subject}\n奖励入账：${rewardAt == null ? "日期未知" : "${rewardAt.year}-${rewardAt.month.toString().padLeft(2, '0')}-${rewardAt.day.toString().padLeft(2, '0')}"}\n奖励课时：${rewardHours.toStringAsFixed(2)} 小时${salary != null ? "\n奖励金额：¥${salaryValue.toStringAsFixed(2)}" : ""}'
          : null;
  final sourceInstitution = tutoringClass.institutionId;
  final rulesInstitution = institutions.where((i) => i.id == sourceInstitution && i.rulesMode).firstOrNull;
  final institutionId = rulesInstitution?.id ?? _institutionKeyForClass(tutoringClass);
  final institution = institutions
      .where((item) =>
          item.id == (tutoringClass.institutionId ?? defaultInstitutionId))
      .firstOrNull;
  final gradeLabel =
      institutionGradeLabel(tutoringClass.gradeLevel, institution);
  if (salary != null) {
    _addToBucket(
      salary,
      institutionId: institutionId,
      gradeLevel: tutoringClass.gradeLevel,
      gradeLabel: gradeLabel,
      rateKind: rateKind,
      bucket: bucket,
      sessionCount: sessionCount,
      hours: 0,
      salary: salaryValue,
      rewardDetail: rewardDetail,
    );
  }
  if (hours != null) {
    _addToBucket(
      hours,
      institutionId: institutionId,
      gradeLevel: tutoringClass.gradeLevel,
      gradeLabel: gradeLabel,
      rateKind: rateKind,
      bucket: bucket,
      sessionCount: sessionCount,
      hours: hourValue,
      salary: 0,
      rewardDetail: rewardDetail,
    );
  }
}

/// 新规则的转化奖励兑现按旧算法同一行展示：年级 · 转化奖励，点开是学生、入账日和金额。
bool _addRulesConversionReward({
  required Map<String, Object?> line,
  required Map<String, TutoringSession> sessionById,
  required List<TutoringSession> allSessions,
  required TutoringClass? Function(TutoringSession) classForSession,
  required List<SalaryInstitution> institutions,
  required _InstitutionMap earnedSalary,
  required _InstitutionMap projectedSalary,
}) {
  final sessionId = line['sessionId'] as String?;
  if (sessionId == null) return false;
  final session = sessionById[sessionId] ??
      allSessions.where((item) => item.id == sessionId).firstOrNull;
  if (session == null) return false;
  final tutoringClass = classForSession(session);
  if (tutoringClass == null) return false;
  final amount = ((line['amountFen'] as int?) ?? 0) / 100;
  final rewardHours = (line['rewardHours'] as num?)?.toDouble() ??
      _resolveRewardHours(session, tutoringClass, institutions);
  final rewardAt =
      DateTime.tryParse(session.actualStart ?? session.scheduledAt)?.toLocal();
  final date = rewardAt == null
      ? '日期未知'
      : '${rewardAt.year}-${rewardAt.month.toString().padLeft(2, '0')}-${rewardAt.day.toString().padLeft(2, '0')}';
  final detail = '${tutoringClass.name} · ${tutoringClass.subject}\n'
      '奖励入账：$date\n'
      '奖励课时：${rewardHours.toStringAsFixed(2)} 小时\n'
      '奖励金额：¥${amount.toStringAsFixed(2)}';
  final institution = institutions
      .where((item) =>
          item.id == (tutoringClass.institutionId ?? defaultInstitutionId))
      .firstOrNull;
  final institutionId = line['institutionId'] as String? ??
      institution?.id ??
      _institutionKeyForClass(tutoringClass);
  final gradeLabel =
      institutionGradeLabel(tutoringClass.gradeLevel, institution);
  final rateKind = hourlyRateKindForClass(tutoringClass.customHourlyRate);
  for (final map in [earnedSalary, projectedSalary]) {
    _addToBucket(
      map,
      institutionId: institutionId,
      gradeLevel: tutoringClass.gradeLevel,
      gradeLabel: gradeLabel,
      rateKind: rateKind,
      bucket: _bucketReward,
      sessionCount: 1,
      hours: 0,
      salary: amount,
      rewardDetail: detail,
    );
  }
  return true;
}

/// 对照 Vue `buildTutoringDashboardMetrics`：按自然月/年汇总总量与已上，并给出机构年级明细。
TutoringDashboardMetrics buildTutoringDashboardMetrics({
  required AgendaRepository repo,
  required TutoringStatsPeriod period,
}) {
  final bounds = resolveTutoringStatsBounds(period);
  final start = bounds.start;
  final end = bounds.end;
  final startIso = start.toUtc().toIso8601String();
  final endIso = end.toUtc().toIso8601String();

  repairMissingConversionRewards(
      repo, DateTime.now().toUtc().toIso8601String());
  final classes = repo.listClasses();
  final institutions = repo.listSalaryInstitutions();
  final sessions = repo.listSessions(fromIso: startIso, toIso: endIso);
  final schedules = repo.listSchedules();
  final blocks = repo.getTutoringBlocks(start: start, end: end);
  final scheduleIds = {
    for (final block in blocks) block.sourceEntityId,
    for (final schedule in schedules) schedule.id,
  };
  final allSessions = <TutoringSession>[
    ...{
      for (final session in [
        ...sessions,
        ...repo.listSessions(linkedScheduleIds: scheduleIds),
        ...repo.listSessions(lessonType: 'trial'),
        if (RulesScope.hasLegacyPayroll(repo.db)) ...repo.listSessions(),
      ])
        session.id: session,
    }.values,
  ];
  // 规则模式机构：已计价的课用服务器确认或本机预览的金额，不再按旧算法估价或计月度金额。
  final rulesScope = RulesScope.of(repo.db);
  final rules = rulesScope.isEmpty ? null : RulesFramework(repo.db);
  final rulesSalaries = rules?.sessionSalaries() ?? const {};
  final rulesPriced = {
    for (final s in rulesSalaries.values)
      if (s.status != 'frozen') s.sessionId
  };
  final replacedSessions = {
    for (final s in rulesSalaries.values)
      if (s.status == 'replaced') s.sessionId
  };
  final allRecords = rules == null
      ? repo.listSalaryRecords()
      : [
          for (final r in repo.listSalaryRecords())
            if (!rulesPriced.contains(r.sessionId)) r,
          ...rules.salaryRecords(salaries: rulesSalaries),
        ];
  bool legacyComplex(TutoringClass tutoringClass, TutoringSession? session) =>
      (session == null
          ? !rulesScope.classIds.contains(tutoringClass.id)
          : !rulesPriced.contains(session.id)) &&
      _classUsesComplexSalary(tutoringClass, institutions);
  bool rulesEstimate(TutoringClass tutoringClass, TutoringSession? session) =>
      rulesScope.classIds.contains(tutoringClass.id) &&
      session?.status != TutoringSessionStatus.completed;
  final records = allRecords;

  final institutionLookup = buildInstitutionRateLookup(institutions);
  bool hasSalarySource(TutoringClass student, [TutoringSession? session]) =>
      (session != null && rulesScope.classIds.contains(session.classId)) ||
      rulesScope.classIds.contains(student.id) ||
      classHasInstitutionRate(student, institutionLookup);
  final institutionTrialLookup = buildInstitutionTrialRateLookup(institutions);
  final institutionById = {for (final item in institutions) item.id: item};
  final classById = {for (final item in classes) item.id: item};
  final scheduleById = {for (final item in schedules) item.id: item};
  final recordedInstitutions = {for(final r in repo.db.select(
      "SELECT id,institution_id FROM tutoring_sessions WHERE institution_id IS NOT NULL AND institution_id != ''"))
      r['id'] as String:r['institution_id'] as String};
  TutoringClass? classForSession(TutoringSession session) {
    final student = classById[session.classId];
    final original = recordedInstitutions[session.id];
    String? grade;
    if(session.status == TutoringSessionStatus.completed) {
      try { grade = (jsonDecode(session.completionSnapshot ?? '{}') as Map)['gradeLevel'] as String?; }
      catch (_) { /* Legacy sessions may not contain a snapshot. */ }
    }
    return student?.atInstitution(original ?? student.institutionId,historicalGrade:grade);
  }
  final sessionById = {for (final item in sessions) item.id: item};
  final recordBySessionId = {for (final item in records) item.sessionId: item};

  final projectedSalaryMap = <String, Map<String, _Accumulator>>{};
  final projectedHoursMap = <String, Map<String, _Accumulator>>{};
  final earnedSalaryMap = <String, Map<String, _Accumulator>>{};
  final earnedHoursMap = <String, Map<String, _Accumulator>>{};
  final projectedComplexHours = <String, Map<String, _ComplexMonthHours>>{};
  final earnedComplexHours = <String, Map<String, _ComplexMonthHours>>{};
  final pendingRules = <Map<String,Object?>>[];
  void projectRuleLesson(TutoringClass student, String id, String at, int minutes,
      {String type = 'regular', String? trialKind}) {
    pendingRules.add({'id':id,'class_id':student.id,'scheduled_at':at,
      'actual_start':at,'status':'completed','duration_minutes':minutes,
      'lesson_type':type,'trial_kind':trialKind,'notes':'',
      'institution_id': _pendingInstitutionId(repo.db, id, student.institutionId)});
  }

  double? institutionHourly(TutoringClass tutoringClass) {
    if (hasCustomHourlyRate(tutoringClass.customHourlyRate)) return null;
    return resolveInstitutionHourlyRate(
      tutoringClass.gradeLevel,
      tutoringClass.institutionId,
      institutionLookup,
    );
  }

  double? institutionTrial(TutoringClass tutoringClass) {
    if (hasCustomHourlyRate(tutoringClass.customHourlyRate)) return null;
    return resolveInstitutionTrialRate(
      tutoringClass.gradeLevel,
      tutoringClass.institutionId,
      institutionTrialLookup,
    );
  }

  for (final session in sessions) {
    if (session.lessonType != LessonType.regular ||
        isConversionRewardSession(
          lessonType: lessonTypeToSql(session.lessonType),
          notes: session.notes,
        )) {
      continue;
    }
    if (session.status != TutoringSessionStatus.completed &&
        session.status != TutoringSessionStatus.scheduled &&
        session.status != TutoringSessionStatus.rescheduled) {
      continue;
    }
    if (!_sessionAnchoredInPeriod(session, start, end)) continue;
    final tutoringClass = classForSession(session);
    if (tutoringClass == null ||
        !hasSalarySource(tutoringClass, session)) {
      continue;
    }
    if (session.isNoShow) {
      final record = recordBySessionId[session.id];
      _addClassMetrics(
          salary: projectedSalaryMap,
          tutoringClass: tutoringClass,
          institutions: institutions,
          rateKind: hourlyRateKindForClass(tutoringClass.customHourlyRate),
          bucket: _bucketNoShow,
          rewardSession: session,
          sessionCount: 1,
          hourValue: 0,
          salaryValue: record == null || replacedSessions.contains(session.id)
              ? 0
              : effectiveRecordAmount(
                  record.calculatedAmount, record.adjustedAmount));
      continue;
    }
    final rateKind = hourlyRateKindForClass(tutoringClass.customHourlyRate);
    final durationMinutes = session.durationMinutes ??
        (tutoringClass.defaultDurationMinutes > 0
            ? tutoringClass.defaultDurationMinutes
            : 60);
    final hours = durationMinutes.clamp(1, 24 * 60) / 60;
    if (rulesEstimate(tutoringClass, session)) {
      projectRuleLesson(tutoringClass,session.id,session.scheduledAt,durationMinutes);
      _addClassMetrics(hours: projectedHoursMap, tutoringClass: tutoringClass,
          institutions: institutions, rateKind: rateKind, bucket: _bucketFormal,
          sessionCount: 1, hourValue: hours, salaryValue: 0);
      continue;
    }
    final usesComplex = legacyComplex(tutoringClass, session);
    if (usesComplex) {
      final at = DateTime.tryParse(
        session.status == TutoringSessionStatus.completed
            ? (session.actualStart ?? session.scheduledAt)
            : session.scheduledAt,
      )?.toLocal();
      if (at != null) {
        final instId = tutoringClass.institutionId ?? defaultInstitutionId;
        final inst = institutionById[instId];
        final instRule = inst?.complexSalaryRule;
        final normalizedGrade = instRule != null
            ? normalizeComplexSalaryGradeLevel(
                tutoringClass.gradeLevel,
                instRule,
                institutionGradeRates: inst?.gradeRates ?? [],
              )
            : tutoringClass.gradeLevel;
        _addComplexMonthHours(
          projectedComplexHours,
          institutionId: instId,
          at: at,
          gradeLevel: normalizedGrade,
          hours: hours,
        );
      }
    }
    final record = recordBySessionId[session.id];
    final institution =
        institutionById[tutoringClass.institutionId ?? defaultInstitutionId];
    final bonusRule = institution?.studentHourBonusRule;
    final salaryAmount = replacedSessions.contains(session.id)
        ? 0.0
        : session.status == TutoringSessionStatus.completed &&
            record != null
        ? effectiveRecordAmount(record.calculatedAmount, record.adjustedAmount)
        : calculateSessionSalary(
            gradeLevel: tutoringClass.gradeLevel,
            lessonType: 'regular',
            durationMinutes: durationMinutes < 1 ? 60 : durationMinutes,
            customHourlyRate: tutoringClass.customHourlyRate,
            institutionHourlyRate: institutionHourly(tutoringClass),
            institutionTrialRate: institutionTrial(tutoringClass),
            studentHourBonusRule: bonusRule,
            priorCompletedHours: bonusRule != null && bonusRule.isUsable
                ? priorCompletedRegularHoursFromList(
                    sessions: allSessions,
                    current: session,
                  )
                : 0,
          );
    _addClassMetrics(
      salary: projectedSalaryMap,
      hours: projectedHoursMap,
      tutoringClass: tutoringClass,
      institutions: institutions,
      rateKind: rateKind,
      bucket: _bucketFormal,
      sessionCount: 1,
      hourValue: hours,
      salaryValue: usesComplex ? 0 : salaryAmount,
    );
  }

  for (final block in blocks) {
    final blockStart = DateTime.tryParse(block.start);
    if (blockStart == null) continue;
    final occurrenceDate = toLocalDateString(blockStart);
    final occurrenceKey =
        buildOccurrenceKey(block.sourceEntityId, occurrenceDate);
    if (isOccurrenceSkipped(
          allSessions,
          occurrenceKey,
          block.sourceEntityId,
          occurrenceDate,
        ) ||
        isOccurrenceRelocated(
            allSessions, block.sourceEntityId, occurrenceDate) ||
        sessionCoversScheduleOccurrence(
          allSessions,
          block.sourceEntityId,
          occurrenceDate,
          occurrenceKey,
        )) {
      continue;
    }
    final schedule = scheduleById[block.sourceEntityId];
    if (schedule == null) continue;
    final tutoringClass = classById[schedule.classId];
    if (tutoringClass == null ||
        !hasSalarySource(tutoringClass)) {
      continue;
    }
    final durationMinutes =
        durationMinutesFromRange(block.start, block.end).clamp(1, 24 * 60);
    final hours = durationMinutes / 60;
    if (rulesEstimate(tutoringClass, null)) {
      projectRuleLesson(tutoringClass,'pending:$occurrenceKey',block.start,durationMinutes);
      _addClassMetrics(hours: projectedHoursMap, tutoringClass: tutoringClass,
          institutions: institutions,
          rateKind: hourlyRateKindForClass(tutoringClass.customHourlyRate),
          bucket: _bucketFormal, sessionCount: 1, hourValue: hours, salaryValue: 0);
      continue;
    }
    final usesComplex = legacyComplex(tutoringClass, null);
    if (usesComplex) {
      final instId2 = tutoringClass.institutionId ?? defaultInstitutionId;
      final inst2 = institutionById[instId2];
      final instRule2 = inst2?.complexSalaryRule;
      final normalizedGrade2 = instRule2 != null
          ? normalizeComplexSalaryGradeLevel(
              tutoringClass.gradeLevel,
              instRule2,
              institutionGradeRates: inst2?.gradeRates ?? [],
            )
          : tutoringClass.gradeLevel;
      _addComplexMonthHours(
        projectedComplexHours,
        institutionId: instId2,
        at: blockStart.toLocal(),
        gradeLevel: normalizedGrade2,
        hours: hours,
      );
    }
    final institution2 =
        institutionById[tutoringClass.institutionId ?? defaultInstitutionId];
    final bonusRule2 = institution2?.studentHourBonusRule;
    final phantom = TutoringSession(
      id: 'pending:$occurrenceKey',
      classId: tutoringClass.id,
      scheduledAt: block.start,
      actualStart: null,
      actualEnd: null,
      status: TutoringSessionStatus.scheduled,
      durationMinutes: durationMinutes,
      lessonType: LessonType.regular,
      occurrenceKey: occurrenceKey,
      notes: '',
      linkedScheduleId: block.sourceEntityId,
      completionSnapshot: null,
    );
    final salaryAmount = calculateSessionSalary(
      gradeLevel: tutoringClass.gradeLevel,
      lessonType: 'regular',
      durationMinutes: durationMinutes,
      customHourlyRate: tutoringClass.customHourlyRate,
      institutionHourlyRate: institutionHourly(tutoringClass),
      institutionTrialRate: institutionTrial(tutoringClass),
      studentHourBonusRule: bonusRule2,
      priorCompletedHours: bonusRule2 != null && bonusRule2.isUsable
          ? priorCompletedRegularHoursFromList(
              sessions: allSessions,
              current: phantom,
            )
          : 0,
    );
    _addClassMetrics(
      salary: projectedSalaryMap,
      hours: projectedHoursMap,
      tutoringClass: tutoringClass,
      institutions: institutions,
      rateKind: hourlyRateKindForClass(tutoringClass.customHourlyRate),
      bucket: _bucketFormal,
      sessionCount: 1,
      hourValue: hours,
      salaryValue: usesComplex ? 0 : salaryAmount,
    );
  }

  for (final session in sessions) {
    if (session.lessonType != LessonType.trial ||
        session.status == TutoringSessionStatus.cancelled) {
      continue;
    }
    final at = DateTime.tryParse(session.actualStart ?? session.scheduledAt)
        ?.toLocal();
    if (at == null || at.isBefore(start) || !at.isBefore(end)) continue;
    final tutoringClass = classForSession(session);
    if (tutoringClass == null ||
        !hasSalarySource(tutoringClass, session)) {
      continue;
    }
    final durationMinutes = session.durationMinutes ?? trialDurationMinutes;
    final institution3 =
        institutionById[tutoringClass.institutionId ?? defaultInstitutionId];
    final hours = institution3?.studentHourBonusRule?.hasTrialFlat == true
        ? 0.0
        : trialCountedHours(durationMinutes);
    if (rulesEstimate(tutoringClass, session)) {
      projectRuleLesson(tutoringClass,session.id,session.scheduledAt,durationMinutes,
          type:'trial',trialKind:session.trialKind);
      _addClassMetrics(hours: projectedHoursMap, tutoringClass: tutoringClass,
          institutions: institutions,
          rateKind: hourlyRateKindForClass(tutoringClass.customHourlyRate),
          bucket: _bucketTrial, sessionCount: 1, hourValue: hours, salaryValue: 0);
      continue;
    }
    final rulesRecord =
        rulesPriced.contains(session.id) ? recordBySessionId[session.id] : null;
    final salaryAmount = replacedSessions.contains(session.id)
        ? 0.0
        : rulesRecord != null
        ? rulesRecord.calculatedAmount
        : calculateSessionSalary(
      gradeLevel: tutoringClass.gradeLevel,
      lessonType: 'trial',
      durationMinutes: durationMinutes,
      customHourlyRate: tutoringClass.customHourlyRate,
      institutionHourlyRate: institutionHourly(tutoringClass),
      institutionTrialRate: institutionTrial(tutoringClass),
      studentHourBonusRule: institution3?.studentHourBonusRule,
      trialKind: session.trialKind,
      trialConverted: isTrialSessionConverted(session.notes),
    );
    _addClassMetrics(
      salary: projectedSalaryMap,
      hours: projectedHoursMap,
      tutoringClass: tutoringClass,
      institutions: institutions,
      rateKind: hourlyRateKindForClass(tutoringClass.customHourlyRate),
      bucket: _bucketTrial,
      sessionCount: 1,
      hourValue: hours,
      salaryValue: salaryAmount,
    );
  }

  for (final session in sessions) {
    if (!sessionBelongsToTutoringPeriod(session, start, end)) continue;
    if (session.status != TutoringSessionStatus.completed ||
        !isConversionRewardSession(
          lessonType: lessonTypeToSql(session.lessonType),
          notes: session.notes,
        )) {
      continue;
    }
    final tutoringClass = classForSession(session);
    if (tutoringClass == null ||
        !hasSalarySource(tutoringClass, session)) {
      continue;
    }
    final record =
        records.where((item) => item.sessionId == session.id).firstOrNull;
    final salaryAmount = replacedSessions.contains(session.id)
        ? 0.0
        : record != null
        ? effectiveRecordAmount(record.calculatedAmount, record.adjustedAmount)
        : _rewardSalary(session, tutoringClass, institutions,
            institutionHourly(tutoringClass));
    _addClassMetrics(
      salary: projectedSalaryMap,
      hours: projectedHoursMap,
      tutoringClass: tutoringClass,
      institutions: institutions,
      rateKind: hourlyRateKindForClass(tutoringClass.customHourlyRate),
      bucket: _bucketReward,
      rewardSession: session,
      sessionCount: 1,
      hourValue: _resolveRewardHours(session, tutoringClass, institutions),
      salaryValue: salaryAmount,
    );
  }

  for (final record in records) {
    final session = sessionById[record.sessionId];
    if (session == null ||
        !sessionBelongsToTutoringPeriod(session, start, end)) {
      continue;
    }
    final tutoringClass = classForSession(session);
    if (tutoringClass == null ||
        !hasSalarySource(tutoringClass, session)) {
      continue;
    }
    final bucket = _lessonBucket(session);
    final skipFormalSalary =
        bucket == _bucketFormal && legacyComplex(tutoringClass, session);
    var amount =
        effectiveRecordAmount(record.calculatedAmount, record.adjustedAmount);
    if (replacedSessions.contains(session.id)) amount = 0;
    if (bucket == _bucketReward &&
        record.adjustedAmount == null &&
        record.calculatedAmount <= 0) {
      amount = _rewardSalary(
        session,
        tutoringClass,
        institutions,
        institutionHourly(tutoringClass),
      );
    }
    if (skipFormalSalary) continue;
    _addClassMetrics(
      salary: earnedSalaryMap,
      tutoringClass: tutoringClass,
      institutions: institutions,
      rateKind: hourlyRateKindForClass(tutoringClass.customHourlyRate),
      bucket: bucket,
      rewardSession: session,
      sessionCount: 1,
      hourValue: 0,
      salaryValue: amount,
    );
  }

  for (final session in sessions) {
    if (!sessionBelongsToTutoringPeriod(session, start, end)) continue;
    final tutoringClass = classForSession(session);
    if (tutoringClass == null ||
        !hasSalarySource(tutoringClass, session)) {
      continue;
    }
    final bucket = _lessonBucket(session);
    final durationMinutes = session.durationMinutes ?? 0;
    final instForHours =
        institutionById[tutoringClass.institutionId ?? defaultInstitutionId];
    final hours = switch (bucket) {
      _bucketNoShow => 0.0,
      _bucketTrial => instForHours?.studentHourBonusRule?.hasTrialFlat == true
          ? 0.0
          : trialCountedHours(durationMinutes),
      _bucketReward =>
        _resolveRewardHours(session, tutoringClass, institutions),
      _ => durationMinutes / 60,
    };
    if (bucket == _bucketFormal && legacyComplex(tutoringClass, session)) {
      final at = DateTime.tryParse(session.actualStart ?? session.scheduledAt)
          ?.toLocal();
      if (at != null) {
        final instId3 = tutoringClass.institutionId ?? defaultInstitutionId;
        final inst3 = institutionById[instId3];
        final instRule3 = inst3?.complexSalaryRule;
        final normalizedGrade3 = instRule3 != null
            ? normalizeComplexSalaryGradeLevel(
                tutoringClass.gradeLevel,
                instRule3,
                institutionGradeRates: inst3?.gradeRates ?? [],
              )
            : tutoringClass.gradeLevel;
        _addComplexMonthHours(
          earnedComplexHours,
          institutionId: instId3,
          at: at,
          gradeLevel: normalizedGrade3,
          hours: hours,
        );
      }
    }
    _addClassMetrics(
      hours: earnedHoursMap,
      tutoringClass: tutoringClass,
      institutions: institutions,
      rateKind: hourlyRateKindForClass(tutoringClass.customHourlyRate),
      bucket: bucket,
      rewardSession: session,
      sessionCount: 1,
      hourValue: hours,
      salaryValue: 0,
    );
  }

  final prefixMonth = period.scope == TutoringStatsScope.year;
  var complexEarnedTotal = 0.0;
  for (final institution in institutions) {
    final rule = institution.complexSalaryRule;
    if (rule == null || !rule.isUsable) continue;
    final earnedMonths = earnedComplexHours[institution.id] ?? const {};
    final projectedMonths = projectedComplexHours[institution.id] ?? const {};
    final yearMonths = {...earnedMonths.keys, ...projectedMonths.keys}.toList()
      ..sort();
    for (final yearMonth in yearMonths) {
      final earnedBucket = earnedMonths[yearMonth];
      if (earnedBucket != null && earnedBucket.hoursByGrade.isNotEmpty) {
        final breakdown = computeComplexSalaryBreakdown(
          institution: institution,
          input: ComplexSalaryMonthInput(
            yearMonth: yearMonth,
            completedHours: earnedBucket.hoursByGrade.values
                .fold<double>(0, (sum, item) => sum + item),
            seniorHours: 0,
            sessionCount: earnedBucket.sessionCount,
            hoursByGrade: earnedBucket.hoursByGrade,
          ),
        );
        if (breakdown != null && breakdown.totalSalary > 0) {
          complexEarnedTotal += breakdown.totalSalary;
          _injectComplexSalaryLines(
            earnedSalaryMap,
            institutionId: institution.id,
            breakdown: breakdown,
            prefixMonth: prefixMonth,
          );
        }
      }
      final projectedBucket = projectedMonths[yearMonth];
      if (projectedBucket != null && projectedBucket.hoursByGrade.isNotEmpty) {
        final breakdown = computeComplexSalaryBreakdown(
          institution: institution,
          input: ComplexSalaryMonthInput(
            yearMonth: yearMonth,
            completedHours: projectedBucket.hoursByGrade.values
                .fold<double>(0, (sum, item) => sum + item),
            seniorHours: 0,
            sessionCount: projectedBucket.sessionCount,
            hoursByGrade: projectedBucket.hoursByGrade,
          ),
        );
        if (breakdown != null && breakdown.totalSalary > 0) {
          _injectComplexSalaryLines(
            projectedSalaryMap,
            institutionId: institution.id,
            breakdown: breakdown,
            prefixMonth: prefixMonth,
          );
        }
      }
    }
  }

  final earnedHoursTotal = _sumBreakdown(earnedHoursMap, 'hours');
  String localDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final ruleExtras = rules?.periodAndRewardBreakdown(localDate(start), localDate(end),
      sessionIdsInRange: {for (final s in sessions) if (sessionBelongsToTutoringPeriod(s, start, end)) s.id}) ?? const [];
  final extraNames = <String,String>{};
  if (rules != null) {
    for (final g in repo.db.select('SELECT id,name FROM salary_calculation_groups')) {
      extraNames['group:${g['id']}'] = '计薪组 · ${g['name']}';
    }
  }
  for (final line in ruleExtras) {
    if (line['conversionReward'] == true &&
        _addRulesConversionReward(
          line: line,
          sessionById: sessionById,
          allSessions: allSessions,
          classForSession: classForSession,
          institutions: institutions,
          earnedSalary: earnedSalaryMap,
          projectedSalary: projectedSalaryMap,
        )) {
      continue;
    }
    for (final map in [earnedSalaryMap, projectedSalaryMap]) {
      _addToBucket(map, institutionId: line['institutionId'] as String? ?? '规则奖励',
          gradeLevel: '__rules__:${line['lineId']}', gradeLabel: '${line['label']}',
          rateKind: hourlyRateKindStandard, bucket: _bucketFormal,
          sessionCount: 0, hours: 0, salary: (line['amountFen'] as int) / 100);
    }
  }
  final projection = rules?.projectSalary(pendingRules,
      {for(final s in sessions) if(sessionBelongsToTutoringPeriod(s,start,end)) s.id,
       for(final r in pendingRules) r['id'] as String},localDate(start),localDate(end));
  final projections = projection?.deltas ?? const <String,int>{};
  if (projection != null && projection.complete) {
    for (final entry in projections.entries) {
      _addToBucket(projectedSalaryMap,institutionId:entry.key,
          gradeLevel:'__rules_projection__',gradeLabel:'待上课程及期间奖励预估',
          rateKind:hourlyRateKindStandard,bucket:_bucketFormal,sessionCount:1,
          hours:0,salary:entry.value/100);
    }
  }
  const taskSalaryKey = 'task-salary';
  extraNames[taskSalaryKey] = '任务薪资';
  var earnedTaskSalary = 0.0;
  for (final task in repo.listCustomTasks()) {
    final amount = task.payableSalary;
    if (amount <= 0 || task.status == CustomTaskStatus.skipped) continue;
    final at = DateTime.tryParse(task.scheduledAt)?.toLocal();
    if (at == null) continue;
    final planned = DateTime(at.year, at.month, at.day);
    if (planned.isBefore(start) || !planned.isBefore(end)) continue;
    final detail =
        '${task.title}\n计划日期：${toLocalDateString(at)}\n任务薪资：¥${amount.toStringAsFixed(2)}';
    _addToBucket(
      projectedSalaryMap,
      institutionId: taskSalaryKey,
      gradeLevel: '__task_salary__',
      gradeLabel: '任务薪资',
      rateKind: hourlyRateKindStandard,
      bucket: _bucketFormal,
      sessionCount: 0,
      hours: 0,
      salary: amount,
      rewardDetail: detail,
    );
    if (task.status != CustomTaskStatus.done) continue;
    earnedTaskSalary += amount;
    _addToBucket(
      earnedSalaryMap,
      institutionId: taskSalaryKey,
      gradeLevel: '__task_salary__',
      gradeLabel: '任务薪资',
      rateKind: hourlyRateKindStandard,
      bucket: _bucketFormal,
      sessionCount: 0,
      hours: 0,
      salary: amount,
      rewardDetail: detail,
    );
  }

  final earnedSalaryTotal = _calculatePeriodSalary(
        sessions: sessions,
        records: records,
        classes: classes,
        resolveClass: classForSession,
        institutions: institutions,
        start: start,
        end: end,
        complexSalaryTotal: complexEarnedTotal,
        rulesPriced: rulesPriced,
        replacedSessions: replacedSessions,
      ) +
      ruleExtras.fold<int>(0, (sum, line) => sum + (line['amountFen'] as int)) / 100 +
      // 部分回退时保留的兑现原账（D18）：旧算法不再另记这笔奖励课。
      RulesFramework.keptRedemptionTotal(repo.db, {
        for (final s in sessions)
          if (sessionBelongsToTutoringPeriod(s, start, end)) s.id
      }) +
      earnedTaskSalary;
  final projectedHoursTotal = _sumBreakdown(projectedHoursMap, 'hours');
  final projectedSalaryTotal = _sumBreakdown(projectedSalaryMap, 'salary');

  final periodSessions = [
    for (final session in sessions)
      if (sessionBelongsToTutoringPeriod(session, start, end) &&
          !rulesPriced.contains(session.id))
        session,
  ];
  final overtimeByInstitution = {
    for (final item in computeInstitutionOvertimeBonusDetails(
      institutions,
      classes,
      periodSessions,
      resolveClass: classForSession,
    ))
      item.institutionId: item.bonus,
  };
  final pendingEstimateSalary = _pendingLessonEstimate(
    rules: rules,
    pendingRules: pendingRules,
    projectionComplete: projection == null || projection.complete,
    fallback: projectedSalaryTotal - earnedSalaryTotal,
  );
  final expectedRewardSalary =
      (projectedSalaryTotal - earnedSalaryTotal) - pendingEstimateSalary;

  return TutoringDashboardMetrics(
    projectionWarnings: {
      if (projection != null && !projection.complete)
        '规则预估尚未完成（${projection.outcome}）',
      for (final issue in projection?.issues ?? const <Map<String,Object?>>[])
        '${issue['message'] ?? '规则预估失败'}（${issue['code'] ?? 'E_SALARY_PROJECTION'}）',
    }.toList(),
    currency: 'CNY',
    projectedSalary: projectedSalaryTotal,
    projectedHours: projectedHoursTotal,
    earnedSalary: earnedSalaryTotal,
    earnedHours: earnedHoursTotal,
    projectedSalaryBreakdown: _flatten(projectedSalaryMap),
    projectedHoursBreakdown: _flatten(projectedHoursMap),
    earnedSalaryBreakdown: [
      ..._flatten(earnedSalaryMap),
      ..._overtimeRows(overtimeByInstitution, institutions),
    ],
    earnedHoursBreakdown: _flatten(earnedHoursMap),
    projectedSalaryBreakdownByInstitution: _toInstitutionGroups(
      projectedSalaryMap,
      institutions,
      null,
      extraNames,
    ),
    projectedHoursBreakdownByInstitution: _toInstitutionGroups(
      projectedHoursMap,
      institutions,
    ),
    earnedSalaryBreakdownByInstitution: _toInstitutionGroups(
      earnedSalaryMap,
      institutions,
      overtimeByInstitution,
      extraNames,
    ),
    earnedHoursBreakdownByInstitution: _toInstitutionGroups(
      earnedHoursMap,
      institutions,
    ),
    pendingEstimateSalary: pendingEstimateSalary,
    expectedRewardSalary: expectedRewardSalary,
    expectedTotalSalary:
        earnedSalaryTotal + pendingEstimateSalary + expectedRewardSalary,
  );
}

double _pendingLessonEstimate({
  required RulesFramework? rules,
  required List<Map<String, Object?>> pendingRules,
  required bool projectionComplete,
  required double fallback,
}) {
  if (rules == null || pendingRules.isEmpty) return 0;
  if (!projectionComplete) return fallback;
  try {
    final state = rules.loadState();
    final replacements = {for (final row in pendingRules) row['id']: row};
    state['sessions'] = [
      for (final row in (state['sessions'] as List).cast<Map<String, Object?>>())
        replacements.remove(row['id']) ?? row,
      ...replacements.values,
    ];
    final projected = computeSalaryState(
      state,
      packageText: rules.packageText,
      asOf: rules.today,
    );
    final amounts = pendingSessionAmounts(projected);
    var fen = 0;
    for (final row in pendingRules) {
      fen += amounts[row['id']] ?? 0;
    }
    return fen / 100;
  } catch (_) {
    return fallback;
  }
}

String? _pendingInstitutionId(Database db, String sessionId, String? fallback) {
  try {
    final rows = db.select(
      'SELECT institution_id FROM tutoring_sessions WHERE id = ?',
      [sessionId],
    );
    final stored = rows.isEmpty ? null : rows.first['institution_id'] as String?;
    if (stored != null && stored.trim().isNotEmpty) return stored;
  } on SqliteException {
    // 旧库可能没有机构列，回退到学生当前机构。
  }
  return fallback;
}

