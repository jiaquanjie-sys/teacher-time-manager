import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_rollback.dart';

/// 旧机构退出后禁止回退到旧算法。历史迁移文件仍保留，供老库升级。
void main() {
  late Database db;

  setUp(() async {
    db = sqlite3.openInMemory();
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
  });
  tearDown(() => db.dispose());

  test('rollback to the legacy algorithm is rejected', () {
    final service = RuleRollbackService(real: db, copy: db, pristine: db);
    expect(
      () => service.applyToCopy(
        institutions: {'inst-default'},
        groups: const {},
        items: const [],
        operationId: 'rollback-forbidden',
      ),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        contains('不能回退到旧算法'),
      )),
    );
    expect(
      db.select("SELECT calc_mode FROM salary_institutions WHERE id = 'inst-default'").single['calc_mode'],
      isNot('rules'),
    );
  });
}
