import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';

const gradeHourlyRates = {
  'junior_high': 80.0,
  'senior_1': 90.0,
  'senior_2': 95.0,
  'senior_3': 100.0,
};

const gradeLevelLabels = {
  'junior_high': '初中',
  'senior_1': '高一',
  'senior_2': '高二',
  'senior_3': '高三',
};

const trialDurationMinutes = 40;

bool isGradeLevel(String value) => gradeHourlyRates.containsKey(value);

double roundMoney(double value) => (value * 100).round() / 100;

double effectiveRecordAmount(double calculatedAmount, double? adjustedAmount) {
  return adjustedAmount ?? calculatedAmount;
}

bool hasCustomHourlyRate(double? customHourlyRate) {
  return customHourlyRate != null && customHourlyRate >= 0;
}

typedef HourlyRateKind = String;

const hourlyRateKindStandard = 'standard';
const hourlyRateKindCustom = 'custom';

String hourlyRateKindForClass(double? customHourlyRate) {
  return hasCustomHourlyRate(customHourlyRate)
      ? hourlyRateKindCustom
      : hourlyRateKindStandard;
}

double resolveHourlyRate({
  required String gradeLevel,
  double? customHourlyRate,
  double? institutionHourlyRate,
}) {
  if (hasCustomHourlyRate(customHourlyRate)) {
    return customHourlyRate!;
  }
  if (institutionHourlyRate != null && institutionHourlyRate >= 0) {
    return institutionHourlyRate;
  }
  return gradeHourlyRates[gradeLevel] ?? 0;
}

double calculateSessionSalary({
  required String gradeLevel,
  required String lessonType,
  required int durationMinutes,
  double? customHourlyRate,
  double? institutionHourlyRate,
  double? institutionTrialRate,
  StudentHourBonusRule? studentHourBonusRule,
  double priorCompletedHours = 0,
  String? trialKind,
  bool trialConverted = false,
}) {
  if (lessonType == 'trial') {
    final flat = resolveStudentHourBonusTrialFlat(
      rule: studentHourBonusRule,
      trialKind: trialKind,
      converted: trialConverted,
    );
    if (flat != null) return flat;
    final hourlyRate = resolveHourlyRate(
      gradeLevel: gradeLevel,
      customHourlyRate: customHourlyRate,
      institutionHourlyRate: institutionHourlyRate,
    );
    if (!hasCustomHourlyRate(customHourlyRate) &&
        institutionTrialRate != null &&
        institutionTrialRate >= 0) {
      return roundMoney(institutionTrialRate);
    }
    return roundMoney(hourlyRate / 3);
  }
  final hourlyRate = resolveHourlyRate(
    gradeLevel: gradeLevel,
    customHourlyRate: customHourlyRate,
    institutionHourlyRate: institutionHourlyRate,
  );
  if (studentHourBonusRule != null && studentHourBonusRule.isUsable) {
    return calculateStudentHourBonusSalary(
      baseHourlyRate: hourlyRate,
      durationMinutes: durationMinutes,
      priorCompletedHours: priorCompletedHours,
      rule: studentHourBonusRule,
    );
  }
  return roundMoney(hourlyRate * (durationMinutes / 60));
}

double calculateConversionRewardSalary({
  required String gradeLevel,
  required double rewardHours,
  double? customHourlyRate,
  double? institutionHourlyRate,
}) {
  if (rewardHours <= 0) return 0;
  final hourlyRate = resolveHourlyRate(
    gradeLevel: gradeLevel,
    customHourlyRate: customHourlyRate,
    institutionHourlyRate: institutionHourlyRate,
  );
  return roundMoney(hourlyRate * rewardHours);
}

String buildOccurrenceKey(String scheduleId, String occurrenceDate) {
  return '$scheduleId:$occurrenceDate';
}
