enum TutoringStatsScope { month, year }

class TutoringStatsPeriod {
  const TutoringStatsPeriod({
    required this.scope,
    required this.value,
  });

  final TutoringStatsScope scope;

  /// month: `YYYY-MM`；year: `YYYY`
  final String value;
}

String formatTutoringMonthValue(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  return '${date.year}-$month';
}

String formatTutoringYearValue(DateTime date) => '${date.year}';

TutoringStatsPeriod defaultTutoringStatsPeriod([DateTime? date]) {
  final now = date ?? DateTime.now();
  return TutoringStatsPeriod(
    scope: TutoringStatsScope.month,
    value: formatTutoringMonthValue(now),
  );
}

List<int> buildTutoringYearOptions([DateTime? anchor, int pastYears = 5]) {
  final current = (anchor ?? DateTime.now()).year;
  return [
    for (var year = current - pastYears + 1; year <= current + 1; year++) year
  ];
}

({DateTime start, DateTime end}) resolveTutoringStatsBounds(
    TutoringStatsPeriod period) {
  if (period.scope == TutoringStatsScope.year) {
    final year = int.parse(period.value);
    return (start: DateTime(year, 1, 1), end: DateTime(year + 1, 1, 1));
  }
  final parts = period.value.split('-');
  final year = int.parse(parts[0]);
  final month = int.parse(parts[1]);
  return (start: DateTime(year, month, 1), end: DateTime(year, month + 1, 1));
}

String tutoringStatsPeriodLabel(TutoringStatsPeriod period) {
  if (period.scope == TutoringStatsScope.year) {
    return '${period.value} 年';
  }
  final parts = period.value.split('-');
  return '${parts[0]} 年 ${int.parse(parts[1])} 月';
}

TutoringStatsPeriod tutoringStatsPeriodForScope({
  required TutoringStatsScope scope,
  required DateTime now,
}) {
  return TutoringStatsPeriod(
    scope: scope,
    value: scope == TutoringStatsScope.year
        ? formatTutoringYearValue(now)
        : formatTutoringMonthValue(now),
  );
}
