import 'dart:convert';

enum TutoringRecurrence { weekly, biweekly, once, dates }

enum LessonType { regular, trial }

enum TutoringSessionStatus { scheduled, completed, cancelled, rescheduled }

class InstitutionGradeRate {
  const InstitutionGradeRate({
    required this.gradeLevel,
    required this.gradeLabel,
    required this.hourlyRate,
    required this.trialRate,
    required this.conversionRewardHours,
    required this.sortOrder,
    this.billingGradeLevel = '',
  });

  final String gradeLevel;
  final String gradeLabel;
  final double hourlyRate;
  final double trialRate;
  final double conversionRewardHours;
  final int sortOrder;

  /// 计费归并 key。非空时，该年级的课时归并到此 key 对应的复杂薪资档位计算。
  /// 空字符串表示使用自身 gradeLevel。
  final String billingGradeLevel;

  /// 实际用于复杂薪资计算的 key。
  String get effectiveBillingGradeLevel =>
      billingGradeLevel.trim().isEmpty ? gradeLevel : billingGradeLevel;
}

class ComplexSalaryBaseTier {
  const ComplexSalaryBaseTier({
    required this.ratioMin,
    required this.ratioMax,
    required this.baseSalary,
  });

  final double ratioMin;
  final double ratioMax;
  final double baseSalary;
}

class ComplexSalaryLadderTier {
  const ComplexSalaryLadderTier({
    required this.fromHour,
    required this.toHour,
    this.hourlyRate = 0,
  });

  /// 总课时区间起点（含任务课时本身时，只对超过任务课时的部分计费）。
  final double fromHour;
  final double? toHour;

  /// 该区间默认单价；未配置年级单价时使用。
  final double hourlyRate;
}

class ComplexSalaryGradeRate {
  const ComplexSalaryGradeRate({
    required this.gradeLevel,
    required this.gradeLabel,
    required this.countsAsSenior,
    required this.rates,
  });

  final String gradeLevel;
  final String gradeLabel;
  final bool countsAsSenior;

  /// 与 [ComplexSalaryRule.ladderTiers] 按下标对齐的年级单价。
  final List<double> rates;
}

class ComplexSalaryRule {
  const ComplexSalaryRule({
    required this.enabled,
    required this.taskHours,
    required this.baseTiers,
    this.ladderTiers = const [],
    this.gradeRates = const [],
  });

  final bool enabled;
  final double taskHours;
  final List<ComplexSalaryBaseTier> baseTiers;
  final List<ComplexSalaryLadderTier> ladderTiers;
  final List<ComplexSalaryGradeRate> gradeRates;

  bool get isUsable => enabled && taskHours >= 0 && baseTiers.isNotEmpty;

  ComplexSalaryRule copyWith({bool? enabled}) {
    return ComplexSalaryRule(
      enabled: enabled ?? this.enabled,
      taskHours: taskHours,
      baseTiers: baseTiers,
      ladderTiers: ladderTiers,
      gradeRates: gradeRates,
    );
  }
}

class StudentHourBonusTier {
  const StudentHourBonusTier({
    required this.afterHours,
    required this.addPerHour,
  });

  final double afterHours;
  final double addPerHour;
}

class StudentHourBonusTrialFlat {
  const StudentHourBonusTrialFlat({
    required this.newSignConverted,
    required this.newSignUnconverted,
    required this.expandConverted,
    required this.expandUnconverted,
  });

  final double newSignConverted;
  final double newSignUnconverted;
  final double expandConverted;
  final double expandUnconverted;
}

class StudentHourBonusRule {
  const StudentHourBonusRule({
    required this.enabled,
    required this.tiers,
    this.trialFlat,
  });

  final bool enabled;
  final List<StudentHourBonusTier> tiers;
  final StudentHourBonusTrialFlat? trialFlat;

  bool get isUsable => enabled && tiers.isNotEmpty;

  bool get hasTrialFlat => trialFlat != null;
}

class SalaryInstitution {
  const SalaryInstitution({
    required this.id,
    required this.name,
    required this.teacherName,
    required this.isDefault,
    required this.gradeRates,
    this.salaryRuleKind = 'grade_hourly',
    this.overtimeBonusEnabled = false,
    this.overtimeBonusPerHour = 0,
    this.overtimeBonusScope = 'excess_only',
    this.monthlyHourQuota,
    this.complexSalaryRule,
    this.studentHourBonusRule,
    this.lessonDurationPresets = const [40, 45, 60, 80, 90, 120],
    this.calcMode = 'legacy',
    this.publicCode = '',
    this.deletionState = '',
  });

  final String id;
  final String name;
  final String teacherName;
  final bool isDefault;
  final List<InstitutionGradeRate> gradeRates;

  /// 主规则类型存储值：`grade_hourly` | `fulltime` | `student_hour_bonus`。
  final String salaryRuleKind;

  final bool overtimeBonusEnabled;
  final double overtimeBonusPerHour;

  /// `excess_only` | `all_hours`
  final String overtimeBonusScope;
  final double? monthlyHourQuota;
  final ComplexSalaryRule? complexSalaryRule;

  /// 仅 [salaryRuleKind] = student_hour_bonus 时使用。
  final StudentHourBonusRule? studentHourBonusRule;

  /// 该机构常用课时长度（分钟），排课表单点选预设。
  final List<int> lessonDurationPresets;

  /// 服务器分配的机构编号。空字符串表示还没有编号。
  final String publicCode;

  /// 删除完成后为 `completed`。空字符串表示机构仍在使用。
  final String deletionState;

  /// `legacy`（旧算法）或 `rules`（规则包计薪）。
  final String calcMode;
  bool get rulesMode => calcMode == 'rules';
}

class TutoringClass {
  const TutoringClass({
    required this.id,
    required this.name,
    required this.subject,
    required this.gradeLevel,
    required this.customHourlyRate,
    required this.institutionId,
    required this.defaultDurationMinutes,
    required this.defaultLocation,
    required this.province,
    required this.city,
    required this.textbookVersionPreset,
    required this.textbookVersionCustom,
    required this.academicPerformance,
    required this.schoolProgress,
    required this.isActive,
    this.blockFillColor,
    this.blockAccentColor,
  });

  final String id;
  final String name;
  final String subject;
  final String gradeLevel;
  final double? customHourlyRate;
  final String? institutionId;
  final int defaultDurationMinutes;
  final String defaultLocation;
  final String province;
  final String city;
  final String textbookVersionPreset;
  final String textbookVersionCustom;
  final String academicPerformance;
  final String schoolProgress;
  final bool isActive;
  final String? blockFillColor;
  final String? blockAccentColor;

  /// 统计历史课次时使用课次保留的机构，不改变学生当前归属。
  TutoringClass atInstitution(String? value, {String? historicalGrade}) => TutoringClass(
      id:id,name:name,subject:subject,gradeLevel:historicalGrade ?? gradeLevel,
      customHourlyRate:customHourlyRate,institutionId:value,
      defaultDurationMinutes:defaultDurationMinutes,defaultLocation:defaultLocation,
      province:province,city:city,textbookVersionPreset:textbookVersionPreset,
      textbookVersionCustom:textbookVersionCustom,academicPerformance:academicPerformance,
      schoolProgress:schoolProgress,isActive:isActive,
      blockFillColor:blockFillColor,blockAccentColor:blockAccentColor);
}

class TutoringSchedule {
  const TutoringSchedule({
    required this.id,
    required this.classId,
    required this.dayOfWeek,
    required this.startTime,
    required this.endTime,
    required this.effectiveFrom,
    required this.effectiveTo,
    required this.recurrence,
    this.selectedDates = const [],
  });

  final String id;
  final String classId;
  final int dayOfWeek;
  final String startTime;
  final String endTime;
  final String effectiveFrom;
  final String? effectiveTo;
  final TutoringRecurrence recurrence;
  final List<String> selectedDates;
}

class TutoringSession {
  const TutoringSession({
    required this.id,
    required this.classId,
    required this.scheduledAt,
    required this.actualStart,
    required this.actualEnd,
    required this.status,
    required this.durationMinutes,
    required this.lessonType,
    required this.occurrenceKey,
    required this.notes,
    required this.linkedScheduleId,
    required this.completionSnapshot,
    this.trialKind,
  });

  final String id;
  final String classId;
  final String scheduledAt;
  final String? actualStart;
  final String? actualEnd;
  final TutoringSessionStatus status;
  final int? durationMinutes;
  final LessonType lessonType;
  final String? occurrenceKey;
  final String notes;
  final String? linkedScheduleId;
  final String? completionSnapshot;

  /// A finalized regular lesson whose student did not attend.
  bool get isNoShow {
    if (status != TutoringSessionStatus.completed ||
        lessonType != LessonType.regular) return false;
    try {
      return (jsonDecode(completionSnapshot ?? '{}') as Map)['attendance'] ==
          'no_show';
    } catch (_) {
      return false;
    }
  }

  /// 试听类型：`new_sign`（新签）/ `expand`（扩科）；正式课为 null。
  final String? trialKind;
}

class SalaryRecord {
  const SalaryRecord({
    required this.id,
    required this.sessionId,
    required this.calculatedAmount,
    required this.adjustedAmount,
    required this.isSettled,
  });

  final String id;
  final String sessionId;
  final double calculatedAmount;
  final double? adjustedAmount;
  final bool isSettled;
}

class ScheduleOccurrence {
  const ScheduleOccurrence({
    required this.schedule,
    required this.dateOnly,
    required this.start,
    required this.end,
    required this.occurrenceKey,
  });

  final TutoringSchedule schedule;
  final String dateOnly;
  final DateTime start;
  final DateTime end;
  final String occurrenceKey;
}

class TimeBlock {
  const TimeBlock({
    required this.id,
    required this.sourceEntityId,
    required this.start,
    required this.end,
  });

  final String id;
  final String sourceEntityId;
  final String start;
  final String end;
}

TutoringRecurrence parseRecurrence(String raw) {
  return switch (raw) {
    'biweekly' => TutoringRecurrence.biweekly,
    'once' => TutoringRecurrence.once,
    'dates' => TutoringRecurrence.dates,
    _ => TutoringRecurrence.weekly,
  };
}

String recurrenceToSql(TutoringRecurrence value) {
  return switch (value) {
    TutoringRecurrence.weekly => 'weekly',
    TutoringRecurrence.biweekly => 'biweekly',
    TutoringRecurrence.once => 'once',
    TutoringRecurrence.dates => 'dates',
  };
}

TutoringSessionStatus parseSessionStatus(String raw) {
  return switch (raw) {
    'completed' => TutoringSessionStatus.completed,
    'cancelled' => TutoringSessionStatus.cancelled,
    'rescheduled' => TutoringSessionStatus.rescheduled,
    _ => TutoringSessionStatus.scheduled,
  };
}

String sessionStatusToSql(TutoringSessionStatus value) {
  return switch (value) {
    TutoringSessionStatus.scheduled => 'scheduled',
    TutoringSessionStatus.completed => 'completed',
    TutoringSessionStatus.cancelled => 'cancelled',
    TutoringSessionStatus.rescheduled => 'rescheduled',
  };
}

LessonType parseLessonType(String raw) {
  return raw == 'trial' ? LessonType.trial : LessonType.regular;
}

String lessonTypeToSql(LessonType value) {
  return value == LessonType.trial ? 'trial' : 'regular';
}
