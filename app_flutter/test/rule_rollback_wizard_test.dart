import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_rollback.dart';

void main() {
  test('rollback wizard path cannot restore the legacy algorithm', () async {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    const MigrationRunner().run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    final service = RuleRollbackService(real: db, copy: db, pristine: db);
    expect(
      () => service.applyToCopy(
        institutions: {'inst-default'},
        groups: const {},
        items: const [],
        operationId: 'wizard-rollback-forbidden',
      ),
      throwsA(isA<AppException>().having(
        (error) => error.message,
        'message',
        contains('不能回退到旧算法'),
      )),
    );
  });
}
