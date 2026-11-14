import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/transaction.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';

void main() {
  test('read-only mutation is rejected before callback, renewal permits writes',
      () {
    final db = sqlite3.openInMemory();
    try {
      db.execute('CREATE TABLE lessons(value INTEGER)');
      db.execute('INSERT INTO lessons VALUES(1)');
      db.execute('PRAGMA query_only=1');
      var called = false;
      expect(
          () => inTransaction(db, () {
                called = true;
                db.execute('UPDATE lessons SET value=2');
              }),
          throwsA(isA<AppException>()
              .having((e) => e.code, 'code', 'READ_ONLY')
              .having((e) => e.message, 'message', readOnlyDataMessage)));
      expect(called, isFalse);
      expect(db.select('SELECT value FROM lessons').first['value'], 1);
      db.execute('PRAGMA query_only=0');
      inTransaction(db, () => db.execute('UPDATE lessons SET value=2'));
      expect(db.select('SELECT value FROM lessons').first['value'], 2);
    } finally {
      db.dispose();
    }
  });
}
