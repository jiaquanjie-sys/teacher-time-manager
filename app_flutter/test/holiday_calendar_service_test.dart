import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/holiday_calendar_repository.dart';
import 'package:teacher_time_manager/domain/services/holiday_calendar_parser.dart';
import 'package:teacher_time_manager/domain/services/holiday_calendar_service.dart';

const _namedYear = '''
{
  "code": 0,
  "holiday": {
    "01-01": {
      "holiday": true,
      "name": "元旦",
      "date": "2026-01-01"
    },
    "01-04": {
      "holiday": false,
      "name": "元旦后补班",
      "date": "2026-01-04"
    },
    "01-03": {
      "holiday": true,
      "name": "",
      "date": "2026-01-03"
    }
  }
}
''';

const _emptyYear = '{"code": 0, "holiday": {}}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('parseTimorYearHolidays', () {
    test('keeps named official days and drops unnamed entries', () {
      final days = parseTimorYearHolidays(2026, _namedYear);
      expect(days, hasLength(2));
      expect(days.first.dateKey, '2026-01-01');
      expect(days.first.kind, 'holiday');
      expect(days.first.name, '元旦');
      expect(days.last.dateKey, '2026-01-04');
      expect(days.last.kind, 'workday');
    });

    test('empty official year yields no rows', () {
      expect(parseTimorYearHolidays(2027, _emptyYear), isEmpty);
    });

    test('rejects non-zero code', () {
      expect(
        () => parseTimorYearHolidays(2026, '{"code": 1, "holiday": {}}'),
        throwsA(isA<AppException>()),
      );
    });
  });

  group('HolidayCalendarService', () {
    late Database db;
    late HolidayCalendarRepository repo;

    setUpAll(() async {
      await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
    });

    setUp(() async {
      final repoRoot = findRepoRoot();
      expect(repoRoot, isNotNull);
      final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
      db = sqlite3.openInMemory();
      const MigrationRunner().run(db, scripts);
      repo = HolidayCalendarRepository(db);
    });

    tearDown(() => db.dispose());

    HolidayCalendarService serviceFor(
      Map<int, String> bodies, {
      DateTime? now,
    }) {
      return HolidayCalendarService(
        repo: repo,
        clock: FixedAppClock(now ?? DateTime(2026, 9, 19, 10)),
        fetcher: (year) async {
          final body = bodies[year];
          if (body == null) {
            throw AppException('missing $year');
          }
          return body;
        },
      );
    }

    test('writes current-1/current/+1 named days and records sync', () async {
      final service = serviceFor({
        2025: _namedYear.replaceAll('2026', '2025'),
        2026: _namedYear,
        2027: _emptyYear,
      });
      final result = await service.checkDaily();
      expect(result.alreadyCheckedToday, isFalse);
      expect(result.writtenYears, [2025, 2026]);
      expect(result.skippedYears, [2027]);
      expect(repo.countYear(2025), 2);
      expect(repo.countYear(2026), 2);
      expect(repo.countYear(2027), 0);
      expect(repo.checkedDate(), '2026-09-19');
      expect(repo.syncedAt(), isNotNull);
    });

    test('second daily check does not fetch again', () async {
      var fetches = 0;
      final service = HolidayCalendarService(
        repo: repo,
        clock: FixedAppClock(DateTime(2026, 9, 19, 10)),
        fetcher: (year) async {
          fetches += 1;
          return year == 2027 ? _emptyYear : _namedYear.replaceAll('2026', '$year');
        },
      );
      await service.checkDaily();
      expect(fetches, 3);
      final again = await service.checkDaily();
      expect(again.alreadyCheckedToday, isTrue);
      expect(fetches, 3);
    });

    test('empty official years skip write and still mark checked', () async {
      final service = serviceFor({
        2025: _emptyYear,
        2026: _emptyYear,
        2027: _emptyYear,
      });
      final result = await service.checkDaily();
      expect(result.wroteAny, isFalse);
      expect(result.skippedYears, [2025, 2026, 2027]);
      expect(repo.countYear(2026), 0);
      expect(repo.checkedDate(), '2026-09-19');
      expect(repo.syncedAt(), isNull);
    });

    test('network failure does not consume the daily check', () async {
      final service = serviceFor({2025: _namedYear});
      await expectLater(service.checkDaily(), throwsA(isA<AppException>()));
      expect(repo.checkedDate(), isNull);
      expect(repo.syncedAt(), isNull);
    });

    test('force refresh fetches even after today was checked', () async {
      var fetches = 0;
      final service = HolidayCalendarService(
        repo: repo,
        clock: FixedAppClock(DateTime(2026, 9, 19, 10)),
        fetcher: (year) async {
          fetches += 1;
          return year == 2027 ? _emptyYear : _namedYear.replaceAll('2026', '$year');
        },
      );
      await service.checkDaily();
      final forced = await service.refreshNow();
      expect(forced.alreadyCheckedToday, isFalse);
      expect(forced.writtenYears, [2025, 2026]);
      expect(fetches, 6);
    });
  });
}
