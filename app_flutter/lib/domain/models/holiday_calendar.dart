class HolidayCalendarDay {
  const HolidayCalendarDay({
    required this.dateKey,
    required this.year,
    required this.kind,
    this.name,
  });

  final String dateKey;
  final int year;
  final String kind;
  final String? name;
}

class HolidayCalendarSyncResult {
  const HolidayCalendarSyncResult({
    required this.checkedDate,
    required this.writtenYears,
    required this.skippedYears,
    this.syncedAt,
    this.alreadyCheckedToday = false,
  });

  final String checkedDate;
  final List<int> writtenYears;
  final List<int> skippedYears;
  final String? syncedAt;
  final bool alreadyCheckedToday;

  bool get wroteAny => writtenYears.isNotEmpty;
}

typedef HolidayYearFetcher = Future<String> Function(int year);
