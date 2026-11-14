import 'dart:convert';
import 'dart:math' as math;

import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';

const ruixueInstitutionId = 'inst-ruixue';

const trialKindNewSign = 'new_sign';
const trialKindExpand = 'expand';

const trialKindLabels = {
  trialKindNewSign: '新签',
  trialKindExpand: '扩科',
};

bool isTrialKind(String? value) =>
    value == trialKindNewSign || value == trialKindExpand;

String normalizeTrialKind(String? value, {String fallback = trialKindNewSign}) {
  return isTrialKind(value) ? value! : fallback;
}

String trialKindLabel(String? value) =>
    trialKindLabels[value] ?? (value == null || value.isEmpty ? '未设' : value);

StudentHourBonusRule defaultRuixueStudentHourBonusRule() {
  return const StudentHourBonusRule(
    enabled: true,
    tiers: [
      StudentHourBonusTier(afterHours: 20, addPerHour: 15),
      StudentHourBonusTier(afterHours: 40, addPerHour: 5),
    ],
    trialFlat: StudentHourBonusTrialFlat(
      newSignConverted: 80,
      newSignUnconverted: 30,
      expandConverted: 50,
      expandUnconverted: 30,
    ),
  );
}

double _jsonDouble(dynamic value, [double fallback = 0]) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? fallback;
}

StudentHourBonusRule? parseStudentHourBonusRule(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return null;
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map) return null;
    final tiers = <StudentHourBonusTier>[];
    final tiersRaw = decoded['tiers'];
    if (tiersRaw is List) {
      for (final row in tiersRaw) {
        if (row is! Map) continue;
        final afterHours = _jsonDouble(row['afterHours']);
        final addPerHour = _jsonDouble(row['addPerHour']);
        if (afterHours < 0 || addPerHour < 0) continue;
        tiers.add(
          StudentHourBonusTier(afterHours: afterHours, addPerHour: addPerHour),
        );
      }
    }
    tiers.sort((a, b) => a.afterHours.compareTo(b.afterHours));
    StudentHourBonusTrialFlat? trialFlat;
    final flatRaw = decoded['trialFlat'];
    if (flatRaw is Map) {
      trialFlat = StudentHourBonusTrialFlat(
        newSignConverted: _jsonDouble(flatRaw['newSignConverted']),
        newSignUnconverted: _jsonDouble(flatRaw['newSignUnconverted']),
        expandConverted: _jsonDouble(flatRaw['expandConverted']),
        expandUnconverted: _jsonDouble(flatRaw['expandUnconverted']),
      );
    }
    return StudentHourBonusRule(
      enabled: decoded['enabled'] == true,
      tiers: tiers,
      trialFlat: trialFlat,
    );
  } catch (_) {
    return null;
  }
}

Map<String, dynamic>? studentHourBonusRuleToJsonMap(
    StudentHourBonusRule? rule) {
  if (rule == null) return null;
  return {
    'enabled': rule.enabled,
    'tiers': [
      for (final tier in rule.tiers)
        {
          'afterHours': tier.afterHours,
          'addPerHour': tier.addPerHour,
        },
    ],
    if (rule.trialFlat != null)
      'trialFlat': {
        'newSignConverted': rule.trialFlat!.newSignConverted,
        'newSignUnconverted': rule.trialFlat!.newSignUnconverted,
        'expandConverted': rule.trialFlat!.expandConverted,
        'expandUnconverted': rule.trialFlat!.expandUnconverted,
      },
  };
}

String encodeStudentHourBonusRule(StudentHourBonusRule? rule) {
  final json = studentHourBonusRuleToJsonMap(rule);
  return json == null ? '' : jsonEncode(json);
}

double trialFlatAmountFor({
  required StudentHourBonusTrialFlat flat,
  required String? trialKind,
  required bool converted,
}) {
  final kind = normalizeTrialKind(trialKind);
  if (kind == trialKindExpand) {
    return converted ? flat.expandConverted : flat.expandUnconverted;
  }
  return converted ? flat.newSignConverted : flat.newSignUnconverted;
}

/// 累计满 [afterHours] 后的课时开始加价；多档叠加。
double studentHourBonusAt(
    double completedHoursBefore, StudentHourBonusRule rule) {
  var bonus = 0.0;
  for (final tier in rule.tiers) {
    if (completedHoursBefore >= tier.afterHours) {
      bonus += tier.addPerHour;
    }
  }
  return bonus;
}

/// 正式课：按终身累计时段分段计薪（试听不走此函数）。
double calculateStudentHourBonusSalary({
  required double baseHourlyRate,
  required int durationMinutes,
  required double priorCompletedHours,
  required StudentHourBonusRule rule,
}) {
  if (durationMinutes <= 0 || baseHourlyRate < 0) return 0;
  if (!rule.isUsable) {
    return roundMoney(baseHourlyRate * (durationMinutes / 60));
  }
  final from = math.max(0.0, priorCompletedHours);
  final to = from + durationMinutes / 60.0;
  if (to <= from) return 0;

  final points = <double>{from, to};
  for (final tier in rule.tiers) {
    if (tier.afterHours > from && tier.afterHours < to) {
      points.add(tier.afterHours);
    }
  }
  final sorted = points.toList()..sort();
  var total = 0.0;
  for (var i = 0; i < sorted.length - 1; i++) {
    final a = sorted[i];
    final b = sorted[i + 1];
    if (b <= a) continue;
    final rate = baseHourlyRate + studentHourBonusAt(a, rule);
    total += rate * (b - a);
  }
  return roundMoney(total);
}

double? resolveStudentHourBonusTrialFlat({
  required StudentHourBonusRule? rule,
  required String? trialKind,
  required bool converted,
}) {
  final flat = rule?.trialFlat;
  if (rule == null || !rule.enabled || flat == null) return null;
  return roundMoney(
    trialFlatAmountFor(
      flat: flat,
      trialKind: trialKind,
      converted: converted,
    ),
  );
}

String _fmtHours(double value) {
  if (value == value.roundToDouble()) return '${value.toInt()}';
  return value.toStringAsFixed(1);
}

/// 机构列表/编辑页展示用摘要。
String formatStudentHourBonusRuleSummary(StudentHourBonusRule rule) {
  final tierText = rule.tiers.isEmpty
      ? '无加价档'
      : rule.tiers
          .map(
            (tier) =>
                '满${_fmtHours(tier.afterHours)}h +${_fmtHours(tier.addPerHour)}/h',
          )
          .join('，');
  final flat = rule.trialFlat;
  if (flat == null) return '累计加价：$tierText';
  return '累计加价：$tierText；试听一口价 '
      '新签已转${_fmtHours(flat.newSignConverted)}/'
      '未转${_fmtHours(flat.newSignUnconverted)}，'
      '扩科已转${_fmtHours(flat.expandConverted)}/'
      '未转${_fmtHours(flat.expandUnconverted)}';
}
