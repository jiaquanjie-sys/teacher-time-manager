import 'dart:convert';

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

const defaultInstitutionId = 'inst-default';
const customInstitutionKey = '__custom__';

typedef InstitutionRateLookup = Map<String, Map<String, double>>;

bool isSeniorGradeLevel(String gradeLevel) =>
    gradeLevel == 'senior_1' ||
    gradeLevel == 'senior_2' ||
    gradeLevel == 'senior_3';

Map<String, dynamic>? complexSalaryRuleToJsonMap(ComplexSalaryRule? rule) {
  if (rule == null) return null;
  return {
    'enabled': rule.enabled,
    'taskHours': rule.taskHours,
    'baseTiers': [
      for (final tier in rule.baseTiers)
        {
          'ratioMin': tier.ratioMin,
          'ratioMax': tier.ratioMax,
          'baseSalary': tier.baseSalary,
        },
    ],
    'ladderTiers': [
      for (final tier in rule.ladderTiers)
        {
          'fromHour': tier.fromHour,
          'toHour': tier.toHour,
          'hourlyRate': tier.hourlyRate,
        },
    ],
    'gradeRates': [
      for (final row in rule.gradeRates)
        {
          'gradeLevel': row.gradeLevel,
          'gradeLabel': row.gradeLabel,
          'countsAsSenior': row.countsAsSenior,
          'rates': row.rates,
        },
    ],
  };
}

String encodeComplexSalaryRule(ComplexSalaryRule? rule) {
  final json = complexSalaryRuleToJsonMap(rule);
  return json == null ? '' : jsonEncode(json);
}

double _jsonDouble(dynamic value, [double fallback = 0]) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? fallback;
}

List<double> _jsonDoubleList(dynamic value) {
  if (value is! List) return const [];
  return [for (final item in value) _jsonDouble(item)];
}

ComplexSalaryRule defaultComplexSalaryRule() {
  return const ComplexSalaryRule(
    enabled: true,
    taskHours: 50,
    baseTiers: [
      ComplexSalaryBaseTier(ratioMin: 0, ratioMax: 0.3, baseSalary: 3500),
      ComplexSalaryBaseTier(ratioMin: 0.3, ratioMax: 1, baseSalary: 4000),
    ],
    ladderTiers: [
      ComplexSalaryLadderTier(fromHour: 50, toHour: 80, hourlyRate: 0),
      ComplexSalaryLadderTier(fromHour: 80, toHour: 100, hourlyRate: 0),
      ComplexSalaryLadderTier(fromHour: 100, toHour: null, hourlyRate: 0),
    ],
    gradeRates: [
      ComplexSalaryGradeRate(
        gradeLevel: 'elementary',
        gradeLabel: '小学',
        countsAsSenior: false,
        rates: [65, 80, 85],
      ),
      ComplexSalaryGradeRate(
        gradeLevel: 'junior_high',
        gradeLabel: '初中',
        countsAsSenior: false,
        rates: [80, 90, 95],
      ),
      ComplexSalaryGradeRate(
        gradeLevel: 'senior_1',
        gradeLabel: '高一',
        countsAsSenior: true,
        rates: [100, 105, 110],
      ),
      ComplexSalaryGradeRate(
        gradeLevel: 'senior_2',
        gradeLabel: '高二',
        countsAsSenior: true,
        rates: [110, 115, 120],
      ),
      ComplexSalaryGradeRate(
        gradeLevel: 'senior_3',
        gradeLabel: '高三',
        countsAsSenior: true,
        rates: [115, 120, 125],
      ),
    ],
  );
}

ComplexSalaryRule? parseComplexSalaryRule(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return null;
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map) return null;
    final baseTiers = <ComplexSalaryBaseTier>[];
    final baseRaw = decoded['baseTiers'];
    if (baseRaw is List) {
      for (final row in baseRaw) {
        if (row is! Map) continue;
        baseTiers.add(
          ComplexSalaryBaseTier(
            ratioMin: _jsonDouble(row['ratioMin']),
            ratioMax: _jsonDouble(row['ratioMax']),
            baseSalary: _jsonDouble(row['baseSalary']),
          ),
        );
      }
    }
    final ladderTiers = <ComplexSalaryLadderTier>[];
    final ladderRaw = decoded['ladderTiers'];
    if (ladderRaw is List) {
      for (final row in ladderRaw) {
        if (row is! Map) continue;
        final toValue = row['toHour'];
        ladderTiers.add(
          ComplexSalaryLadderTier(
            fromHour: _jsonDouble(row['fromHour']),
            toHour: toValue == null ? null : _jsonDouble(toValue),
            hourlyRate: _jsonDouble(row['hourlyRate']),
          ),
        );
      }
    }
    final gradeRates = <ComplexSalaryGradeRate>[];
    final gradeRaw = decoded['gradeRates'];
    if (gradeRaw is List) {
      for (final row in gradeRaw) {
        if (row is! Map) continue;
        gradeRates.add(
          ComplexSalaryGradeRate(
            gradeLevel: '${row['gradeLevel'] ?? ''}'.trim(),
            gradeLabel: '${row['gradeLabel'] ?? ''}'.trim(),
            countsAsSenior: row['countsAsSenior'] == true,
            rates: _jsonDoubleList(row['rates']),
          ),
        );
      }
    }
    return ComplexSalaryRule(
      enabled: decoded['enabled'] != false,
      taskHours: _jsonDouble(decoded['taskHours']),
      baseTiers: sortedComplexSalaryBaseTiers(baseTiers),
      ladderTiers: sortedComplexSalaryLadderTiers(ladderTiers),
      gradeRates: gradeRates,
    );
  } catch (_) {
    return null;
  }
}

List<ComplexSalaryBaseTier> sortedComplexSalaryBaseTiers(
  List<ComplexSalaryBaseTier> tiers,
) =>
    [...tiers]..sort((a, b) => a.ratioMin.compareTo(b.ratioMin));

List<ComplexSalaryLadderTier> sortedComplexSalaryLadderTiers(
  List<ComplexSalaryLadderTier> tiers,
) =>
    [...tiers]..sort((a, b) => a.fromHour.compareTo(b.fromHour));

class ComplexSalaryMonthInput {
  const ComplexSalaryMonthInput({
    required this.yearMonth,
    required this.completedHours,
    required this.seniorHours,
    required this.sessionCount,
    this.hoursByGrade = const {},
  });

  final String yearMonth;
  final double completedHours;
  final double seniorHours;
  final int sessionCount;
  final Map<String, double> hoursByGrade;
}

class ComplexSalaryLadderStepDetail {
  const ComplexSalaryLadderStepDetail({
    required this.fromHour,
    required this.toHour,
    required this.hours,
    required this.hourlyRate,
    required this.amount,
    this.gradeLabel = '',
  });

  final double fromHour;
  final double? toHour;
  final double hours;
  final double hourlyRate;
  final double amount;
  final String gradeLabel;
}

class ComplexSalaryBreakdown {
  const ComplexSalaryBreakdown({
    required this.yearMonth,
    required this.taskHours,
    required this.completedHours,
    required this.seniorHours,
    required this.seniorRatio,
    required this.reachedTaskHours,
    required this.matchedBaseTier,
    required this.baseSalary,
    required this.excessHours,
    required this.ladderSteps,
    required this.ladderPay,
    required this.totalSalary,
    required this.sessionCount,
    this.taskCoveredByGrade = const {},
    this.leftoverByGrade = const {},
  });

  final String yearMonth;
  final double taskHours;
  final double completedHours;
  final double seniorHours;
  final double seniorRatio;
  final bool reachedTaskHours;
  final ComplexSalaryBaseTier? matchedBaseTier;
  final double baseSalary;
  final double excessHours;
  final List<ComplexSalaryLadderStepDetail> ladderSteps;
  final double ladderPay;
  final double totalSalary;
  final int sessionCount;

  /// 任务课时优先覆盖的正式课课时（客单价从低到高）。
  final Map<String, double> taskCoveredByGrade;

  /// 覆盖任务课时后，进入阶梯计费的剩余课时。
  final Map<String, double> leftoverByGrade;
}

class ComplexSalaryDisplayLine {
  const ComplexSalaryDisplayLine({
    required this.key,
    required this.label,
    required this.amount,
  });

  final String key;
  final String label;
  final double amount;
}

class ComplexSalaryTaskSplit {
  const ComplexSalaryTaskSplit({
    required this.coveredByGrade,
    required this.leftoverByGrade,
  });

  final Map<String, double> coveredByGrade;
  final Map<String, double> leftoverByGrade;
}

ComplexSalaryBaseTier? matchComplexSalaryBaseTier(
  ComplexSalaryRule rule,
  double seniorRatio,
) {
  final tiers = sortedComplexSalaryBaseTiers(rule.baseTiers);
  for (var i = 0; i < tiers.length; i++) {
    final tier = tiers[i];
    final max = tier.ratioMax;
    final isLast = i == tiers.length - 1;
    final hit = seniorRatio >= tier.ratioMin &&
        (seniorRatio < max || (isLast && seniorRatio <= max));
    if (hit) return tier;
  }
  return null;
}

double complexSalaryBandHours({
  required double fromHour,
  required double? toHour,
  required double taskHours,
  required double completedHours,
}) {
  if (completedHours <= taskHours) return 0;
  final bandEnd = toHour ?? completedHours;
  final start = taskHours > fromHour ? taskHours : fromHour;
  final end = completedHours < bandEnd ? completedHours : bandEnd;
  final hours = end - start;
  return hours > 0 ? hours : 0;
}

double _gradeRateForBand({
  required ComplexSalaryRule rule,
  required String gradeLevel,
  required int bandIndex,
  required double fallback,
}) {
  for (final row in rule.gradeRates) {
    if (row.gradeLevel != gradeLevel) continue;
    if (bandIndex >= 0 && bandIndex < row.rates.length)
      return row.rates[bandIndex];
  }
  return fallback;
}

/// 将学生的 gradeLevel 归一化为复杂薪资规则中实际使用的计费 key。
///
/// 逻辑（优先级从高到低）：
/// 1. 在机构 gradeRates 里找到该 key，若其 billingGradeLevel 非空则直接使用
/// 2. 精确匹配：key 已在规则 gradeRates 中 → 原样返回
/// 3. 无匹配 → 原样返回（该课时将被忽略）
String normalizeComplexSalaryGradeLevel(
  String gradeLevel,
  ComplexSalaryRule rule, {
  List<InstitutionGradeRate> institutionGradeRates = const [],
}) {
  // 优先：读机构年级上配置的计费归并 key
  if (institutionGradeRates.isNotEmpty) {
    final instRate = institutionGradeRates
        .where((r) => r.gradeLevel == gradeLevel)
        .firstOrNull;
    if (instRate != null) {
      final billing = instRate.effectiveBillingGradeLevel;
      return billing;
    }
  }

  // 精确匹配规则 key
  final knownKeys = {for (final r in rule.gradeRates) r.gradeLevel};
  if (knownKeys.contains(gradeLevel)) return gradeLevel;

  return gradeLevel;
}

bool isRegularFormalTutoringSession(TutoringSession session) {
  if (session.isNoShow) return false;
  if (session.lessonType == LessonType.trial) return false;
  return !isConversionRewardSession(
    lessonType: lessonTypeToSql(session.lessonType),
    notes: session.notes,
  );
}

String complexSalaryGradeLabel(ComplexSalaryRule rule, String gradeLevel) {
  for (final row in rule.gradeRates) {
    if (row.gradeLevel != gradeLevel) continue;
    final label = row.gradeLabel.trim();
    return label.isEmpty ? gradeLevel : label;
  }
  return gradeLevel;
}

/// 客单价：该年级第一档超额单价，用于决定任务课时先覆盖哪些正式课。
double complexSalaryGradeUnitPrice(ComplexSalaryRule rule, String gradeLevel) {
  for (final row in rule.gradeRates) {
    if (row.gradeLevel != gradeLevel) continue;
    if (row.rates.isEmpty) return double.infinity;
    return row.rates.first;
  }
  return double.infinity;
}

List<MapEntry<String, double>> gradesByCheapestUnitPrice(
  ComplexSalaryRule rule,
  Map<String, double> hoursByGrade,
) {
  final entries = [
    for (final entry in hoursByGrade.entries)
      if (entry.value > 0.0001) entry,
  ];
  entries.sort((left, right) {
    final byPrice = complexSalaryGradeUnitPrice(rule, left.key)
        .compareTo(complexSalaryGradeUnitPrice(rule, right.key));
    if (byPrice != 0) return byPrice;
    return left.key.compareTo(right.key);
  });
  return entries;
}

ComplexSalaryTaskSplit splitComplexSalaryTaskHours({
  required ComplexSalaryRule rule,
  required Map<String, double> hoursByGrade,
}) {
  var remaining = rule.taskHours;
  final leftover = <String, double>{};
  final covered = <String, double>{};
  for (final entry in gradesByCheapestUnitPrice(rule, hoursByGrade)) {
    final hours = entry.value;
    if (remaining <= 0) {
      leftover[entry.key] = roundMoney(hours);
      covered[entry.key] = 0;
      continue;
    }
    if (hours <= remaining) {
      remaining = roundMoney(remaining - hours);
      leftover[entry.key] = 0;
      covered[entry.key] = roundMoney(hours);
    } else {
      leftover[entry.key] = roundMoney(hours - remaining);
      covered[entry.key] = roundMoney(remaining);
      remaining = 0;
    }
  }
  return ComplexSalaryTaskSplit(
    coveredByGrade: covered,
    leftoverByGrade: leftover,
  );
}

int? _ladderBandIndexAt(List<ComplexSalaryLadderTier> bands, double cursor) {
  for (var i = 0; i < bands.length; i++) {
    final band = bands[i];
    final toHour = band.toHour;
    if (cursor >= band.fromHour && (toHour == null || cursor < toHour)) {
      return i;
    }
  }
  return null;
}

double? _nextLadderBandStart(
    List<ComplexSalaryLadderTier> bands, double cursor) {
  double? next;
  for (final band in bands) {
    if (band.fromHour <= cursor) continue;
    if (next == null || band.fromHour < next) next = band.fromHour;
  }
  return next;
}

String formatComplexSalaryBandLabel(double fromHour, double? toHour) {
  if (toHour == null) return '${fromHour.toStringAsFixed(0)}h+';
  return '${fromHour.toStringAsFixed(0)}–${toHour.toStringAsFixed(0)}h';
}

List<ComplexSalaryDisplayLine> complexSalaryDisplayLines(
  ComplexSalaryBreakdown breakdown, {
  bool prefixMonth = false,
}) {
  final prefix = prefixMonth ? '${breakdown.yearMonth} ' : '';
  final ratioPct = (breakdown.seniorRatio * 100).toStringAsFixed(1);
  return [
    ComplexSalaryDisplayLine(
      key: '__complex_base__:${breakdown.yearMonth}',
      label: '$prefix底薪（高中占比 $ratioPct%）',
      amount: breakdown.baseSalary,
    ),
    for (final step in breakdown.ladderSteps)
      ComplexSalaryDisplayLine(
        key: '__complex_ladder__:${breakdown.yearMonth}:'
            '${formatComplexSalaryBandLabel(step.fromHour, step.toHour)}:'
            '${step.gradeLabel}',
        label:
            '$prefix${formatComplexSalaryBandLabel(step.fromHour, step.toHour)} · '
            '${step.gradeLabel.isEmpty ? '' : '${step.gradeLabel} '}'
            '${step.hours.toStringAsFixed(2)}h × ¥${step.hourlyRate.toStringAsFixed(0)}',
        amount: step.amount,
      ),
  ];
}

double computeComplexSalarySeniorHours({
  required ComplexSalaryRule rule,
  required Map<String, double> hoursByGrade,
  required double fallbackSeniorHours,
}) {
  if (rule.gradeRates.isEmpty) return fallbackSeniorHours;
  final known = {for (final row in rule.gradeRates) row.gradeLevel: row};
  var senior = 0.0;
  for (final entry in hoursByGrade.entries) {
    final row = known[entry.key];
    if (row != null) {
      if (row.countsAsSenior) senior += entry.value;
    } else if (isSeniorGradeLevel(entry.key)) {
      senior += entry.value;
    }
  }
  return senior;
}

List<ComplexSalaryLadderStepDetail> _ladderStepsByBandRate(
  ComplexSalaryRule rule,
  double completedHours,
) {
  final bands = sortedComplexSalaryLadderTiers(rule.ladderTiers);
  final steps = <ComplexSalaryLadderStepDetail>[];
  for (final band in bands) {
    final hoursInBand = complexSalaryBandHours(
      fromHour: band.fromHour,
      toHour: band.toHour,
      taskHours: rule.taskHours,
      completedHours: completedHours,
    );
    if (hoursInBand <= 0) continue;
    steps.add(
      ComplexSalaryLadderStepDetail(
        fromHour: band.fromHour,
        toHour: band.toHour,
        hours: roundMoney(hoursInBand),
        hourlyRate: band.hourlyRate,
        amount: roundMoney(hoursInBand * band.hourlyRate),
      ),
    );
  }
  return steps;
}

List<ComplexSalaryLadderStepDetail> computeComplexSalaryLadderSteps(
  ComplexSalaryRule rule,
  double completedHours, {
  Map<String, double> hoursByGrade = const {},
  Map<String, double>? leftoverByGrade,
}) {
  final bands = sortedComplexSalaryLadderTiers(rule.ladderTiers);
  if (completedHours <= rule.taskHours || bands.isEmpty) return const [];
  final leftover = leftoverByGrade ??
      splitComplexSalaryTaskHours(rule: rule, hoursByGrade: hoursByGrade)
          .leftoverByGrade;
  final useCheapestFirst = rule.gradeRates.isNotEmpty && leftover.isNotEmpty;
  if (!useCheapestFirst) {
    return _ladderStepsByBandRate(rule, completedHours);
  }

  final leftoverEntries = gradesByCheapestUnitPrice(rule, leftover);
  final steps = <ComplexSalaryLadderStepDetail>[];
  var cursor = rule.taskHours;
  const eps = 0.0001;

  for (final entry in leftoverEntries) {
    var remaining = entry.value;
    while (remaining > eps && cursor < completedHours - eps) {
      var bandIndex = _ladderBandIndexAt(bands, cursor);
      if (bandIndex == null) {
        final jump = _nextLadderBandStart(bands, cursor);
        if (jump == null || jump >= completedHours) break;
        cursor = jump;
        continue;
      }
      final band = bands[bandIndex];
      final bandEnd = band.toHour ?? completedHours;
      final cap = completedHours < bandEnd ? completedHours : bandEnd;
      final space = cap - cursor;
      if (space <= eps) {
        cursor = cap;
        continue;
      }
      final take = remaining < space ? remaining : space;
      final rate = _gradeRateForBand(
        rule: rule,
        gradeLevel: entry.key,
        bandIndex: bandIndex,
        fallback: band.hourlyRate,
      );
      steps.add(
        ComplexSalaryLadderStepDetail(
          fromHour: band.fromHour,
          toHour: band.toHour,
          hours: roundMoney(take),
          hourlyRate: rate,
          amount: roundMoney(take * rate),
          gradeLabel: complexSalaryGradeLabel(rule, entry.key),
        ),
      );
      remaining = roundMoney(remaining - take);
      cursor = roundMoney(cursor + take);
    }
  }
  return steps;
}

ComplexSalaryBreakdown? computeComplexSalaryBreakdown({
  required SalaryInstitution institution,
  required ComplexSalaryMonthInput input,
}) {
  final rule = institution.complexSalaryRule;
  if (rule == null || !rule.isUsable) return null;
  final completedHours = roundMoney(input.completedHours);
  final seniorHours = roundMoney(
    computeComplexSalarySeniorHours(
      rule: rule,
      hoursByGrade: input.hoursByGrade,
      fallbackSeniorHours: input.seniorHours,
    ),
  );
  final seniorRatio = completedHours <= 0 ? 0.0 : seniorHours / completedHours;
  final reachedTaskHours = completedHours >= rule.taskHours;
  final matchedBaseTier = matchComplexSalaryBaseTier(rule, seniorRatio);
  final baseSalary =
      completedHours <= 0 ? 0.0 : roundMoney(matchedBaseTier?.baseSalary ?? 0);
  final excessHours = completedHours <= rule.taskHours
      ? 0.0
      : roundMoney(completedHours - rule.taskHours);
  final split = splitComplexSalaryTaskHours(
    rule: rule,
    hoursByGrade: input.hoursByGrade,
  );
  final ladderSteps = computeComplexSalaryLadderSteps(
    rule,
    completedHours,
    hoursByGrade: input.hoursByGrade,
    leftoverByGrade: split.leftoverByGrade,
  );
  final ladderPay = roundMoney(
    ladderSteps.fold<double>(0, (sum, item) => sum + item.amount),
  );
  return ComplexSalaryBreakdown(
    yearMonth: input.yearMonth,
    taskHours: rule.taskHours,
    completedHours: completedHours,
    seniorHours: seniorHours,
    seniorRatio: seniorRatio,
    reachedTaskHours: reachedTaskHours,
    matchedBaseTier: matchedBaseTier,
    baseSalary: baseSalary,
    excessHours: excessHours,
    ladderSteps: ladderSteps,
    ladderPay: ladderPay,
    totalSalary: roundMoney(baseSalary + ladderPay),
    sessionCount: input.sessionCount,
    taskCoveredByGrade: split.coveredByGrade,
    leftoverByGrade: split.leftoverByGrade,
  );
}

Map<String, SalaryInstitution> institutionById(
    List<SalaryInstitution> institutions) {
  return {for (final item in institutions) item.id: item};
}

List<InstitutionGradeRate> sortedInstitutionGradeRates(
    SalaryInstitution? institution) {
  if (institution == null) return const [];
  final rates = [...institution.gradeRates]
    ..sort((left, right) => left.sortOrder.compareTo(right.sortOrder));
  return rates;
}

List<({String value, String label, double hourlyRate, double trialRate})>
    gradeOptionsForInstitution(
  String? institutionId,
  List<SalaryInstitution> institutions,
) {
  final institution =
      institutionById(institutions)[institutionId ?? defaultInstitutionId];
  return [
    for (final row in sortedInstitutionGradeRates(institution))
      (
        value: row.gradeLevel,
        label: row.gradeLabel,
        hourlyRate: row.hourlyRate,
        trialRate: row.trialRate,
      ),
  ];
}

List<({String gradeLevel, String label, List<T> students})>
    groupStudentsByGrade<T extends TutoringClass>(
  List<T> students,
  SalaryInstitution? institution,
  String Function(String gradeLevel) gradeLabelFn,
) {
  final bucket = <String, List<T>>{};
  for (final student in students) {
    bucket.putIfAbsent(student.gradeLevel, () => []).add(student);
  }
  final groups = [
    for (final entry in bucket.entries)
      (
        gradeLevel: entry.key,
        label: gradeLabelFn(entry.key),
        students: (List<T>.from(entry.value)
          ..sort((a, b) => a.name.compareTo(b.name))),
      ),
  ];
  groups.sort((left, right) {
    final leftOrder = institution?.gradeRates
            .where((item) => item.gradeLevel == left.gradeLevel)
            .map((item) => item.sortOrder)
            .firstOrNull ??
        0;
    final rightOrder = institution?.gradeRates
            .where((item) => item.gradeLevel == right.gradeLevel)
            .map((item) => item.sortOrder)
            .firstOrNull ??
        0;
    if (rightOrder != leftOrder) return rightOrder.compareTo(leftOrder);
    return left.label.compareTo(right.label);
  });
  return groups;
}

String formatInstitutionLabel(SalaryInstitution institution) {
  if (institution.deletionState == 'completed') return '已删除机构';
  final code = institution.publicCode.trim();
  final teacher = institution.teacherName.trim();
  final name = code.isEmpty ? institution.name : '${institution.name} $code';
  if (teacher.isEmpty) return name;
  return '$name（$teacher）';
}

List<InstitutionGradeRate> defaultGradeRatesFromLegacy() {
  var index = 0;
  return [
    for (final entry in gradeHourlyRates.entries)
      InstitutionGradeRate(
        gradeLevel: entry.key,
        gradeLabel: gradeLevelLabels[entry.key] ?? entry.key,
        hourlyRate: entry.value,
        trialRate: roundMoney(entry.value / 3),
        conversionRewardHours: 0,
        sortOrder: ++index,
      ),
  ];
}

double resolveConversionRewardHours(
  String? institutionId,
  String gradeLevel,
  List<SalaryInstitution> institutions,
) {
  final institution =
      institutionById(institutions)[institutionId ?? defaultInstitutionId];
  final row = sortedInstitutionGradeRates(institution)
      .where((item) => item.gradeLevel == gradeLevel);
  return row.isEmpty ? 0 : row.first.conversionRewardHours;
}

class InstitutionOvertimeBonusDetail {
  const InstitutionOvertimeBonusDetail({
    required this.institutionId,
    required this.hours,
    required this.quota,
    required this.bonus,
  });

  final String institutionId;
  final double hours;
  final double quota;
  final double bonus;
}

List<InstitutionOvertimeBonusDetail> computeInstitutionOvertimeBonusDetails(
  List<SalaryInstitution> institutions,
  List<TutoringClass> classes,
  List<TutoringSession> sessions, {
  TutoringClass? Function(TutoringSession)? resolveClass,
}) {
  final institutionMap = institutionById(institutions);
  final classById = {for (final item in classes) item.id: item};
  final hoursByInstitution = <String, double>{};

  for (final session in sessions) {
    if (session.isNoShow ||
        session.status != TutoringSessionStatus.completed ||
        session.lessonType == LessonType.trial ||
        isConversionRewardSession(
          lessonType: lessonTypeToSql(session.lessonType),
          notes: session.notes,
        )) {
      continue;
    }
    final tutoringClass = resolveClass == null ? classById[session.classId] : resolveClass(session);
    if (tutoringClass == null ||
        hasCustomHourlyRate(tutoringClass.customHourlyRate)) {
      continue;
    }
    final institutionId = tutoringClass.institutionId ?? defaultInstitutionId;
    final hours = (session.durationMinutes ?? 0) / 60;
    hoursByInstitution[institutionId] =
        (hoursByInstitution[institutionId] ?? 0) + hours;
  }

  final details = <InstitutionOvertimeBonusDetail>[];
  for (final entry in hoursByInstitution.entries) {
    final institution = institutionMap[entry.key];
    final hours = entry.value;
    final quota = institution?.monthlyHourQuota;
    if (institution == null ||
        institution.complexSalaryRule?.isUsable == true ||
        !institution.overtimeBonusEnabled ||
        quota == null ||
        quota <= 0 ||
        hours <= quota) {
      continue;
    }
    final bonusPerHour = institution.overtimeBonusPerHour;
    final bonus = institution.overtimeBonusScope == 'all_hours'
        ? hours * bonusPerHour
        : (hours - quota) * bonusPerHour;
    details.add(
      InstitutionOvertimeBonusDetail(
        institutionId: entry.key,
        hours: hours,
        quota: quota,
        bonus: roundMoney(bonus),
      ),
    );
  }
  return details;
}

double computeInstitutionOvertimeBonus(
  List<SalaryInstitution> institutions,
  List<TutoringClass> classes,
  List<TutoringSession> sessions, {
  TutoringClass? Function(TutoringSession)? resolveClass,
}) {
  return computeInstitutionOvertimeBonusDetails(institutions, classes, sessions,resolveClass:resolveClass)
      .fold<double>(0, (sum, item) => sum + item.bonus);
}

String institutionGradeLabel(
  String gradeLevel,
  SalaryInstitution? institution,
) {
  final row =
      institution?.gradeRates.where((item) => item.gradeLevel == gradeLevel);
  final match = row == null || row.isEmpty ? null : row.first;
  final fromDb = match?.gradeLabel.trim() ?? '';
  if (fromDb.isNotEmpty) {
    return fromDb;
  }
  if (isGradeLevel(gradeLevel)) {
    return gradeLevelLabels[gradeLevel]!;
  }
  return gradeLevel;
}

/// Prefer the institution table `grade_label`; do not map only the four system defaults.
String resolveClassGradeLabel(
  String gradeLevel,
  String? institutionId,
  List<SalaryInstitution> institutions,
) {
  final institution =
      institutionById(institutions)[institutionId ?? defaultInstitutionId];
  return institutionGradeLabel(gradeLevel, institution);
}

InstitutionRateLookup buildInstitutionRateLookup(
    List<SalaryInstitution> institutions) {
  final lookup = <String, Map<String, double>>{};
  for (final institution in institutions) {
    lookup[institution.id] = {
      for (final row in institution.gradeRates) row.gradeLevel: row.hourlyRate,
    };
  }
  return lookup;
}

InstitutionRateLookup buildInstitutionTrialRateLookup(
  List<SalaryInstitution> institutions,
) {
  final lookup = <String, Map<String, double>>{};
  for (final institution in institutions) {
    lookup[institution.id] = {
      for (final row in institution.gradeRates) row.gradeLevel: row.trialRate,
    };
  }
  return lookup;
}

bool classHasInstitutionRate(
  TutoringClass tutoringClass,
  InstitutionRateLookup hourlyLookup,
) {
  if (hasCustomHourlyRate(tutoringClass.customHourlyRate)) return true;
  final institutionId = tutoringClass.institutionId?.trim() ?? '';
  if (institutionId.isEmpty) return false;
  final rate = hourlyLookup[institutionId]?[tutoringClass.gradeLevel];
  if (rate != null) return true;
  return isGradeLevel(tutoringClass.gradeLevel);
}

double? resolveInstitutionHourlyRate(
  String gradeLevel,
  String? institutionId,
  InstitutionRateLookup lookup,
) {
  final id = institutionId?.trim() ?? '';
  if (id.isEmpty) return null;
  return lookup[id]?[gradeLevel];
}

double? resolveInstitutionTrialRate(
  String gradeLevel,
  String? institutionId,
  InstitutionRateLookup lookup,
) {
  final id = institutionId?.trim() ?? '';
  if (id.isEmpty) return null;
  return lookup[id]?[gradeLevel];
}

String tutoringTitleWithInstitution(
  String? studentName,
  TutoringClass? tutoringClass,
  List<SalaryInstitution> institutions, [
  String fallback = '辅导',
]) {
  final name =
      (studentName ?? '').trim().isEmpty ? fallback : studentName!.trim();
  if (tutoringClass == null) return name;
  final institutionId = tutoringClass.institutionId?.trim() ?? '';
  if (institutionId.isEmpty) return name;
  final institution = institutionById(institutions)[institutionId];
  if (institution == null || institution.deletionState == 'completed') {
    return '$name（已删除机构）';
  }
  if (institution.name.trim().isEmpty) return name;
  return '$name（${institution.name}）';
}
