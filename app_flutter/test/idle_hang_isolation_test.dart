import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/sync_progress_guard.dart';

void main() {
  test('persistent conflicts pause without unbounded upload attempts', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    db.execute('CREATE TABLE tasks(id TEXT PRIMARY KEY,name TEXT NOT NULL)');
    final store = RecordSyncStore(db)..install({'tasks': ['id']});
    store.initialize({'generation': 'g', 'cursor': 0, 'records': []});
    db.execute("INSERT INTO tasks VALUES('a','local')");
    var attempts = 0;
    while (!store.uploadPaused && attempts < 30) {
      attempts++;
      store.accept({
        'generation': 'g',
        'conflicts': [
          {
            'table': 'tasks',
            'key': '["a"]',
            'version': 2,
            'row': {'id': 'a', 'name': 'remote'}
          }
        ],
      });
    }
    expect(store.uploadPaused, isTrue);
    expect(attempts, lessThanOrEqualTo(SyncProgressGuard.batchRetryLimit));
    expect(store.conflicts, isNotEmpty);
    expect(db.select("SELECT name FROM tasks WHERE id='a'").single['name'],
        'local');
  });
}
