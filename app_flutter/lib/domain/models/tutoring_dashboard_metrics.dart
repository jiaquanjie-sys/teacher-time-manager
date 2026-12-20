class TutoringGradeCellStats {
  const TutoringGradeCellStats({
    required this.sessionCount,
    required this.hours,
    required this.salary,
  });

  final int sessionCount;
  final double hours;
  final double salary;

  static const empty = TutoringGradeCellStats(
    sessionCount: 0,
    hours: 0,
    salary: 0,
  );
}

class TutoringGradeBreakdownRow {
  const TutoringGradeBreakdownRow({
    required this.gradeLevel,
    required this.label,
    required this.rateKind,
    required this.formal,
    required this.trial,
    required this.conversionReward,
    this.rewardDetails = const [],
    this.noShow = TutoringGradeCellStats.empty,
    this.noShowDetails = const [],
  });

  final String gradeLevel;
  final String label;
  final String rateKind;
  final TutoringGradeCellStats formal;
  final TutoringGradeCellStats trial;
  final TutoringGradeCellStats conversionReward;
  final List<String> rewardDetails;
  final TutoringGradeCellStats noShow;
  final List<String> noShowDetails;
}

class TutoringInstitutionBreakdownGroup {
  const TutoringInstitutionBreakdownGroup({
    required this.institutionId,
    required this.institutionName,
    required this.grades,
    this.overtimeBonusSalary,
  });

  final String institutionId;
  final String institutionName;
  final List<TutoringGradeBreakdownRow> grades;
  final double? overtimeBonusSalary;
}

class TutoringDashboardMetrics {
  const TutoringDashboardMetrics({
    this.projectionWarnings = const [],
    required this.currency,
    required this.projectedSalary,
    required this.projectedHours,
    required this.earnedSalary,
    required this.earnedHours,
    required this.projectedSalaryBreakdown,
    required this.projectedHoursBreakdown,
    required this.earnedSalaryBreakdown,
    required this.earnedHoursBreakdown,
    required this.projectedSalaryBreakdownByInstitution,
    required this.projectedHoursBreakdownByInstitution,
    required this.earnedSalaryBreakdownByInstitution,
    required this.earnedHoursBreakdownByInstitution,
    this.pendingEstimateSalary = 0,
    this.expectedRewardSalary = 0,
    this.expectedTotalSalary = 0,
  });

  final String currency;
  final List<String> projectionWarnings;
  final double projectedSalary;
  final double projectedHours;
  final double earnedSalary;
  final double earnedHours;
  final List<TutoringGradeBreakdownRow> projectedSalaryBreakdown;
  final List<TutoringGradeBreakdownRow> projectedHoursBreakdown;
  final List<TutoringGradeBreakdownRow> earnedSalaryBreakdown;
  final List<TutoringGradeBreakdownRow> earnedHoursBreakdown;
  final List<TutoringInstitutionBreakdownGroup>
      projectedSalaryBreakdownByInstitution;
  final List<TutoringInstitutionBreakdownGroup>
      projectedHoursBreakdownByInstitution;
  final List<TutoringInstitutionBreakdownGroup>
      earnedSalaryBreakdownByInstitution;
  final List<TutoringInstitutionBreakdownGroup>
      earnedHoursBreakdownByInstitution;
  final double pendingEstimateSalary;
  final double expectedRewardSalary;
  final double expectedTotalSalary;

  static const empty = TutoringDashboardMetrics(
    currency: 'CNY',
    projectedSalary: 0,
    projectedHours: 0,
    earnedSalary: 0,
    earnedHours: 0,
    projectedSalaryBreakdown: [],
    projectedHoursBreakdown: [],
    earnedSalaryBreakdown: [],
    earnedHoursBreakdown: [],
    projectedSalaryBreakdownByInstitution: [],
    projectedHoursBreakdownByInstitution: [],
    earnedSalaryBreakdownByInstitution: [],
    earnedHoursBreakdownByInstitution: [],
  );
}
