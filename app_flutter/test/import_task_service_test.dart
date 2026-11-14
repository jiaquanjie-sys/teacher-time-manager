import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/import_task_repository.dart';
import 'package:teacher_time_manager/domain/models/import_task.dart';
import 'package:teacher_time_manager/domain/services/import_parsers.dart';
import 'package:teacher_time_manager/domain/services/import_task_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late ImportTaskService service;

  setUpAll(() async {
    await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
  });

  setUp(() async {
    final repoRoot = findRepoRoot();
    expect(repoRoot, isNotNull);
    final scripts = await FilesystemMigrationSource(repoRoot!).loadAll();
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, scripts);
    service = ImportTaskService(
      ImportTaskRepository(db),
      clock: FixedAppClock(DateTime(2026, 8, 10)),
    );
  });

  tearDown(() => db.dispose());

  group('parsers I-010/I-011/I-013', () {
    final reference = DateTime(2026, 8, 10);

    test('relative dates and durations', () {
      expect(parseDateFromLine('明天交教案', reference).deadline, '2026-08-11');
      expect(parseDateFromLine('后天开会', reference).deadline, '2026-08-12');
      expect(parseDurationFromLine('约2小时').minutes, 120);
      expect(parseDurationFromLine('1.5h').minutes, 90);
      expect(parseDurationFromLine('90分钟').minutes, 90);
      expect(parseDurationFromLine('半天').minutes, 240);
      expect(classifyType('完成教案').parsedType, ImportParsedType.study);
      expect(classifyType('辅导小明').parsedType, ImportParsedType.tutoring);
    });

    test('下周五解析到下一周周五', () {
      // 2026-08-10 是周一，下周五 = 2026-08-21
      expect(parseDateFromLine('下周五前完成实训报告批改 约2小时', reference).deadline, '2026-08-21');
    });

    test('I-020 CSV header mapping', () {
      final rows = parseCsvOrLines(
        '标题,截止,时长,类型\n批改作业,2026-08-15,60,学习',
        reference,
      );
      expect(rows, hasLength(1));
      expect(rows.first.parsedTitle, '批改作业');
      expect(rows.first.parsedDeadline, '2026-08-15');
      expect(rows.first.parsedDurationMinutes, 60);
      expect(rows.first.parsedType, ImportParsedType.study);
    });
  });

  test('I-030 preview does not write study projects until confirm', () {
    final batch = service.importFromText('下周五前完成实训报告批改 约2小时');
    expect(batch.status, ImportBatchStatus.preview);
    final before = db.select('SELECT COUNT(*) AS c FROM study_projects');
    expect(before.first['c'], 0);

    final preview = service.previewBatch(batch.id);
    expect(preview, isNotEmpty);
    expect(preview.first.parsedType, ImportParsedType.study);

    final result = service.confirmBatch(batch.id, [
      ImportItemEdit(
        id: preview.first.id,
        userConfirmed: true,
        parsedTitle: preview.first.parsedTitle,
        parsedDeadline: preview.first.parsedDeadline,
        parsedDurationMinutes: preview.first.parsedDurationMinutes,
        parsedType: preview.first.parsedType,
        parsedCategory: preview.first.parsedCategory,
      ),
    ]);
    expect(result.created, 1);
    final after = db.select('SELECT COUNT(*) AS c FROM study_projects');
    expect(after.first['c'], 1);

    expect(
      () => service.confirmBatch(batch.id, const []),
      throwsA(isA<AppException>().having((e) => e.code, 'code', 'I-030')),
    );
  });

  test('I-003 empty text is rejected', () {
    expect(
      () => service.importFromText('   '),
      throwsA(isA<AppException>().having((e) => e.code, 'code', 'I-003')),
    );
  });
}
