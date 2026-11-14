import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';

/// 「全职薪资计算」界面文案（兼职/全职切换型机构的全职模式名称）。
const fulltimeSalaryDisplayName = '全职薪资计算';

/// 机构薪资主规则类型：一机构绑定一种，互不覆盖、互不污染。
///
/// 新增机构时：
/// 1. 选定（或新增）一个 [InstitutionSalaryRuleKind]；
/// 2. 只实现该类型专属配置面与算薪路径；
/// 3. 不要往其它类型的编辑 UI / 默认值里塞本类型字段。
enum InstitutionSalaryRuleKind {
  /// 年级时薪；可配超课时；年级表含试听单价与转化奖励课时。无全职切换。
  gradeHourly('grade_hourly'),

  /// 文小星：默认兼职（年级时薪 + 超课时）；可开关「全职薪资计算」。
  /// 关闭全职 = 兼职规则；开启全职 = 底薪 + 任务课时阶梯。
  parttimeFulltime('parttime_fulltime'),

  /// 学生终身累计课时加价 + 试听一口价（睿学教育）。
  studentHourBonus('student_hour_bonus');

  const InstitutionSalaryRuleKind(this.storageValue);

  final String storageValue;

  static const storageGradeHourly = 'grade_hourly';
  static const storageParttimeFulltime = 'parttime_fulltime';

  /// 历史误标为独占 fulltime 的存储值，解析时归入 [parttimeFulltime]。
  static const storageFulltimeLegacy = 'fulltime';
  static const storageStudentHourBonus = 'student_hour_bonus';

  String get displayName => switch (this) {
        InstitutionSalaryRuleKind.gradeHourly => '年级时薪',
        InstitutionSalaryRuleKind.parttimeFulltime => '兼职/全职',
        InstitutionSalaryRuleKind.studentHourBonus => '累计课时加价',
      };

  String get shortDescription => switch (this) {
        InstitutionSalaryRuleKind.gradeHourly => '按年级正式时薪计费；可配超课时奖金；试听/转化按年级表。',
        InstitutionSalaryRuleKind.parttimeFulltime =>
          '默认兼职（年级时薪+超课时）；可开启「$fulltimeSalaryDisplayName」。关闭后立刻回到兼职。',
        InstitutionSalaryRuleKind.studentHourBonus =>
          '按学生累计课时加价；试听一口价（新签/扩科 × 是否转化）。',
      };

  InstitutionSalaryRuleCapabilities get capabilities =>
      InstitutionSalaryRuleCapabilities.forKind(this);
}

class InstitutionSalaryRuleCapabilities {
  const InstitutionSalaryRuleCapabilities({
    required this.showOvertimeBonus,
    required this.showFulltimeToggle,
    required this.showStudentHourBonusSummary,
    required this.showGradeTrialRate,
    required this.showGradeConversionReward,
    required this.allowEmptyGradeRates,
    required this.forceFulltimeEnabled,
  });

  final bool showOvertimeBonus;

  /// 是否展示「全职薪资计算」开关与编辑块（可关回兼职）。
  final bool showFulltimeToggle;
  final bool showStudentHourBonusSummary;
  final bool showGradeTrialRate;
  final bool showGradeConversionReward;
  final bool allowEmptyGradeRates;

  /// true 时保存必须启用全职（当前无此类型；保留字段便于扩展）。
  final bool forceFulltimeEnabled;

  static InstitutionSalaryRuleCapabilities forKind(
    InstitutionSalaryRuleKind kind,
  ) {
    return switch (kind) {
      InstitutionSalaryRuleKind.gradeHourly =>
        const InstitutionSalaryRuleCapabilities(
          showOvertimeBonus: true,
          showFulltimeToggle: false,
          showStudentHourBonusSummary: false,
          showGradeTrialRate: true,
          showGradeConversionReward: true,
          allowEmptyGradeRates: false,
          forceFulltimeEnabled: false,
        ),
      InstitutionSalaryRuleKind.parttimeFulltime =>
        const InstitutionSalaryRuleCapabilities(
          showOvertimeBonus: true,
          showFulltimeToggle: true,
          showStudentHourBonusSummary: false,
          showGradeTrialRate: true,
          showGradeConversionReward: true,
          allowEmptyGradeRates: false,
          forceFulltimeEnabled: false,
        ),
      InstitutionSalaryRuleKind.studentHourBonus =>
        const InstitutionSalaryRuleCapabilities(
          showOvertimeBonus: false,
          showFulltimeToggle: false,
          showStudentHourBonusSummary: true,
          showGradeTrialRate: false,
          showGradeConversionReward: false,
          allowEmptyGradeRates: true,
          forceFulltimeEnabled: false,
        ),
    };
  }
}

InstitutionSalaryRuleKind parseInstitutionSalaryRuleKind(String? raw) {
  switch ((raw ?? '').trim()) {
    case InstitutionSalaryRuleKind.storageParttimeFulltime:
    case InstitutionSalaryRuleKind.storageFulltimeLegacy:
      return InstitutionSalaryRuleKind.parttimeFulltime;
    case InstitutionSalaryRuleKind.storageStudentHourBonus:
      return InstitutionSalaryRuleKind.studentHourBonus;
    case InstitutionSalaryRuleKind.storageGradeHourly:
    default:
      return InstitutionSalaryRuleKind.gradeHourly;
  }
}

/// 旧库无列时的推断：仅用于迁移前兼容，新数据必须写显式 kind。
InstitutionSalaryRuleKind inferInstitutionSalaryRuleKind({
  required String id,
  ComplexSalaryRule? complexSalaryRule,
  StudentHourBonusRule? studentHourBonusRule,
}) {
  if (id == ruixueInstitutionId ||
      (studentHourBonusRule != null && studentHourBonusRule.enabled)) {
    return InstitutionSalaryRuleKind.studentHourBonus;
  }
  // 文小星默认机构：兼职/全职切换型（不论当前是否开着全职）。
  if (id == defaultInstitutionId || complexSalaryRule != null) {
    return InstitutionSalaryRuleKind.parttimeFulltime;
  }
  return InstitutionSalaryRuleKind.gradeHourly;
}

/// 按规则类型整理保存载荷，避免 A 机构字段写进 B 机构。
({
  bool overtimeBonusEnabled,
  double overtimeBonusPerHour,
  String overtimeBonusScope,
  double? monthlyHourQuota,
  ComplexSalaryRule? complexSalaryRule,
  StudentHourBonusRule? studentHourBonusRule,
  List<InstitutionGradeRate> gradeRates,
}) sanitizeInstitutionSalaryPayload({
  required InstitutionSalaryRuleKind ruleKind,
  required bool overtimeBonusEnabled,
  required double overtimeBonusPerHour,
  required String overtimeBonusScope,
  required double? monthlyHourQuota,
  required ComplexSalaryRule? complexSalaryRule,
  required StudentHourBonusRule? studentHourBonusRule,
  required List<InstitutionGradeRate> gradeRates,
}) {
  final caps = ruleKind.capabilities;
  final rates = [
    for (final rate in gradeRates)
      InstitutionGradeRate(
        gradeLevel: rate.gradeLevel,
        gradeLabel: rate.gradeLabel,
        hourlyRate: rate.hourlyRate,
        trialRate: caps.showGradeTrialRate ? rate.trialRate : 0,
        conversionRewardHours:
            caps.showGradeConversionReward ? rate.conversionRewardHours : 0,
        sortOrder: rate.sortOrder,
        billingGradeLevel: rate.billingGradeLevel,
      ),
  ];

  switch (ruleKind) {
    case InstitutionSalaryRuleKind.gradeHourly:
      return (
        overtimeBonusEnabled: overtimeBonusEnabled,
        overtimeBonusPerHour: overtimeBonusPerHour,
        overtimeBonusScope: overtimeBonusScope,
        monthlyHourQuota: monthlyHourQuota,
        complexSalaryRule: null,
        studentHourBonusRule: null,
        gradeRates: rates,
      );
    case InstitutionSalaryRuleKind.parttimeFulltime:
      // 保留兼职字段 + 全职规则（enabled 可为 false）。
      final rule = complexSalaryRule ??
          defaultComplexSalaryRule().copyWith(enabled: false);
      return (
        overtimeBonusEnabled: overtimeBonusEnabled,
        overtimeBonusPerHour: overtimeBonusPerHour,
        overtimeBonusScope: overtimeBonusScope,
        monthlyHourQuota: monthlyHourQuota,
        complexSalaryRule: rule,
        studentHourBonusRule: null,
        gradeRates: rates,
      );
    case InstitutionSalaryRuleKind.studentHourBonus:
      return (
        overtimeBonusEnabled: false,
        overtimeBonusPerHour: 0,
        overtimeBonusScope: 'excess_only',
        monthlyHourQuota: null,
        complexSalaryRule: null,
        studentHourBonusRule:
            studentHourBonusRule ?? defaultRuixueStudentHourBonusRule(),
        gradeRates: rates,
      );
  }
}
