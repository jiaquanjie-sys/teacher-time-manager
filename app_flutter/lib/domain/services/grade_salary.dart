export 'occurrence_key.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'basic_salary.dart';
export 'basic_salary.dart' hide requireLessonStudentReady;


const trialDurationMinutes = 40;

const legacyInstitutionLessonMessage = '旧机构已停止日常记课和排课，请先把未记课程转到规则机构';

/// 已有规则机构的学生可以排课或记课。旧机构停止日常经营。
/// 没有机构时，只有有效自定义时薪可以排课或记课。
void requireLessonStudentReady(
  TutoringClass? student, {
  bool? institutionRulesMode,
}) {
  if (student == null) return;
  final institution = student.institutionId?.trim() ?? '';
  if (institution.isNotEmpty) {
    if (institutionRulesMode == false) {
      throw const AppException(legacyInstitutionLessonMessage);
    }
    return;
  }
  if (hasCustomHourlyRate(student.customHourlyRate)) return;
  throw const AppException(unassignedStudentScheduleMessage);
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
  return calculateBasicSessionSalary(hourlyRate: hourlyRate, durationMinutes: durationMinutes);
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

