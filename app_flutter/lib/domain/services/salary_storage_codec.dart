import 'dart:convert';
import '../models/tutoring.dart';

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

double _bonusJsonDouble(dynamic value, [double fallback = 0]) {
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
        final afterHours = _bonusJsonDouble(row['afterHours']);
        final addPerHour = _bonusJsonDouble(row['addPerHour']);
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
        newSignConverted: _bonusJsonDouble(flatRaw['newSignConverted']),
        newSignUnconverted: _bonusJsonDouble(flatRaw['newSignUnconverted']),
        expandConverted: _bonusJsonDouble(flatRaw['expandConverted']),
        expandUnconverted: _bonusJsonDouble(flatRaw['expandUnconverted']),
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

