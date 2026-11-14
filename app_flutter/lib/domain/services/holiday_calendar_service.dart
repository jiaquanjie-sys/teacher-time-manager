import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/repositories/holiday_calendar_repository.dart';
import 'package:teacher_time_manager/domain/models/holiday_calendar.dart';
import 'package:teacher_time_manager/domain/services/holiday_calendar_parser.dart';

class HolidayCalendarService {
  HolidayCalendarService({
    required this.repo,
    required this.fetcher,
    this.clock = const SystemAppClock(),
  });

  final HolidayCalendarRepository repo;
  final HolidayYearFetcher fetcher;
  final AppClock clock;

  String? get syncedAt => repo.syncedAt();

  Future<HolidayCalendarSyncResult> checkDaily() => sync(force: false);

  Future<HolidayCalendarSyncResult> refreshNow() => sync(force: true);

  Future<HolidayCalendarSyncResult> sync({required bool force}) async {
    final today = clock.todayDateOnly();
    if (!force && repo.checkedDate() == today) {
      return HolidayCalendarSyncResult(
        checkedDate: today,
        writtenYears: const [],
        skippedYears: const [],
        syncedAt: repo.syncedAt(),
        alreadyCheckedToday: true,
      );
    }
    assertDatabaseWritable(repo.db);

    final years = holidayCalendarYearsAround(clock.now().year);
    final written = <int>[];
    final skipped = <int>[];
    final fetchedAt = clock.now().toUtc().toIso8601String();
    final fetched=<int,List<HolidayCalendarDay>>{};

    for (final year in years) {
      final days = parseTimorYearHolidays(year, await fetcher(year));
      if (days.isEmpty) {
        skipped.add(year);
        continue;
      }
      fetched[year]=days;
      written.add(year);
    }

    // Permission may change while awaiting the network. Nothing is committed
    // until all requests succeed and the final write check passes.
    repo.saveSync(fetched,today,fetchedAt);
    return HolidayCalendarSyncResult(
      checkedDate: today,
      writtenYears: written,
      skippedYears: skipped,
      syncedAt: written.isEmpty ? repo.syncedAt() : fetchedAt,
    );
  }
}

String formatHolidaySyncedAt(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '尚未同步';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  final local = parsed.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.year}-$month-$day $hour:$minute';
}

String holidaySyncToast(HolidayCalendarSyncResult result) {
  if (result.alreadyCheckedToday) {
    return '今日已检查过节假日日历';
  }
  if (result.wroteAny) {
    return '已更新 ${result.writtenYears.join('、')} 年节假日';
  }
  return '官方尚未公布可写入的年份，未改本地日历';
}
