import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';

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



bool isGradeLevel(String value) => gradeHourlyRates.containsKey(value);

double roundMoney(double value) => (value * 100).round() / 100;

double effectiveRecordAmount(double calculatedAmount, double? adjustedAmount) {
  return adjustedAmount ?? calculatedAmount;
}

const invalidCustomHourlyRateMessage = '自定义时薪须为有限、非负数字';
const unassignedStudentScheduleMessage = '请设置自定义时薪，或选择机构';

bool hasCustomHourlyRate(double? customHourlyRate) {
  return customHourlyRate != null &&
      customHourlyRate.isFinite &&
      customHourlyRate >= 0;
}

/// 空白、非数字、负数和非有限值都拒绝，不能变成空时薪后再去套别的价格。
({double? value, String? error}) parseCustomHourlyRateText(String raw) {
  final text = raw.trim();
  if (text.isEmpty) {
    return (value: null, error: invalidCustomHourlyRateMessage);
  }
  final value = double.tryParse(text);
  if (!hasCustomHourlyRate(value)) {
    return (value: null, error: invalidCustomHourlyRateMessage);
  }
  return (value: value, error: null);
}

/// 已有机构的学生保持原校验。没有机构时，只有有效自定义时薪可以排课或记课。
void requireLessonStudentReady(TutoringClass? student) {
  if (student == null) return;
  final institution = student.institutionId?.trim() ?? '';
  if (institution.isNotEmpty) return;
  if (hasCustomHourlyRate(student.customHourlyRate)) return;
  throw const AppException(unassignedStudentScheduleMessage);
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

double calculateBasicSessionSalary({
  required double hourlyRate,
  required int durationMinutes,
}) {
  if (!hasCustomHourlyRate(hourlyRate)) {
    throw const AppException(invalidCustomHourlyRateMessage);
  }
  return roundMoney(hourlyRate * (durationMinutes / 60));
}