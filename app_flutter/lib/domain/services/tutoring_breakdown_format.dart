import 'package:teacher_time_manager/domain/models/tutoring_dashboard_metrics.dart';

enum TutoringBreakdownMode { salary, hours }

class BreakdownLine {
  const BreakdownLine(
      {required this.label,
      required this.value,
      this.rewardDetails = const []});

  final String label;
  final String value;
  final List<String> rewardDetails;
}

class InstitutionBreakdownView {
  const InstitutionBreakdownView({
    required this.institutionId,
    required this.institutionName,
    required this.totalValue,
    required this.gradeLines,
  });

  final String institutionId;
  final String institutionName;
  final String totalValue;
  final List<BreakdownLine> gradeLines;
}

String formatTutoringHours(double hours) => '${hours.toStringAsFixed(2)} 小时';

String formatTutoringSalary(double amount, String currency) {
  final suffix = currency == 'CNY' ? '' : ' $currency';
  return '¥${amount.toStringAsFixed(2)}$suffix';
}

String _rateKindLabel(String rateKind) =>
    rateKind == 'custom' ? '自定义单价' : '统一单价';

List<BreakdownLine> _gradeLinesForRow(
  TutoringGradeBreakdownRow row,
  TutoringBreakdownMode mode,
  String currency,
) {
  final lines = <BreakdownLine>[];
  final rateLabel = _rateKindLabel(row.rateKind);
  if (mode == TutoringBreakdownMode.salary) {
    if (row.noShow.sessionCount > 0) {
      lines.add(BreakdownLine(
          label: '${row.label} · 鸽子课 · 半价课费',
          value: formatTutoringSalary(row.noShow.salary, currency),
          rewardDetails: row.noShowDetails));
    }
    if (row.gradeLevel.startsWith('__overtime__:') ||
        row.gradeLevel.startsWith('__complex_')) {
      lines.add(
        BreakdownLine(
          label: row.label,
          value: formatTutoringSalary(row.formal.salary, currency),
        ),
      );
      return lines;
    }
    if (row.formal.salary > 0) {
      lines.add(
        BreakdownLine(
          label: '${row.label} · 正式课 · $rateLabel',
          value: formatTutoringSalary(row.formal.salary, currency),
        ),
      );
    }
    if (row.trial.salary > 0) {
      lines.add(
        BreakdownLine(
          label: '${row.label} · 试听课 · $rateLabel',
          value: formatTutoringSalary(row.trial.salary, currency),
        ),
      );
    }
    if (row.conversionReward.salary > 0) {
      lines.add(
        BreakdownLine(
          label: '${row.label} · 转化奖励 · $rateLabel',
          rewardDetails: row.rewardDetails,
          value: formatTutoringSalary(row.conversionReward.salary, currency),
        ),
      );
    }
    return lines;
  }
  if (row.formal.hours > 0) {
    lines.add(
      BreakdownLine(
        label: '${row.label} · 正式课 · $rateLabel',
        value: formatTutoringHours(row.formal.hours),
      ),
    );
  }
  if (row.trial.hours > 0) {
    lines.add(
      BreakdownLine(
        label: '${row.label} · 试听课 · $rateLabel',
        value: formatTutoringHours(row.trial.hours),
      ),
    );
  }
  if (row.conversionReward.hours > 0) {
    lines.add(
      BreakdownLine(
        label: '${row.label} · 转化奖励 · $rateLabel',
        rewardDetails: row.rewardDetails,
        value: formatTutoringHours(row.conversionReward.hours),
      ),
    );
  }
  return lines;
}

double _institutionTotal(
  TutoringInstitutionBreakdownGroup group,
  TutoringBreakdownMode mode,
) {
  var total = 0.0;
  for (final row in group.grades) {
    if (mode == TutoringBreakdownMode.salary) {
      total += row.noShow.salary +
          row.formal.salary +
          row.trial.salary +
          row.conversionReward.salary;
    } else {
      total += row.formal.hours + row.trial.hours + row.conversionReward.hours;
    }
  }
  if (mode == TutoringBreakdownMode.salary) {
    total += group.overtimeBonusSalary ?? 0;
  }
  return total;
}

List<BreakdownLine> buildBreakdownLines(
  List<TutoringGradeBreakdownRow> rows,
  TutoringBreakdownMode mode,
  String currency,
) {
  return [
    for (final row in rows) ..._gradeLinesForRow(row, mode, currency),
  ];
}

List<InstitutionBreakdownView> buildInstitutionBreakdownViews(
  List<TutoringInstitutionBreakdownGroup> groups,
  TutoringBreakdownMode mode,
  String currency,
) {
  return [
    for (final group in groups)
      InstitutionBreakdownView(
        institutionId: group.institutionId,
        institutionName: group.institutionName,
        totalValue: mode == TutoringBreakdownMode.salary
            ? formatTutoringSalary(_institutionTotal(group, mode), currency)
            : formatTutoringHours(_institutionTotal(group, mode)),
        gradeLines: [
          for (final row in group.grades)
            ..._gradeLinesForRow(row, mode, currency),
          if (mode == TutoringBreakdownMode.salary &&
              (group.overtimeBonusSalary ?? 0) > 0)
            BreakdownLine(
              label: '超课时奖励',
              value: formatTutoringSalary(group.overtimeBonusSalary!, currency),
            ),
        ],
      ),
  ];
}
