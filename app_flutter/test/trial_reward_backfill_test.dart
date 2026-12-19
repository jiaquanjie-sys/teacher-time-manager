import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<MigrationScript> scripts;

  setUpAll(() async {
    scripts = await FilesystemMigrationSource(findRepoRoot()!).loadAll();
  });

  test('migration 063 backfills reliable trials and paid rewards without guessing or settling', () {
    final db = sqlite3.openInMemory()..execute('PRAGMA foreign_keys=ON');
    addTearDown(db.dispose);
    const MigrationRunner().run(db, scripts.where((s) => s.version <= 62).toList());
    db.execute('''
INSERT INTO salary_institutions(id,name,created_at,updated_at) VALUES('inst-synth','合成机构','t','t');
INSERT INTO tutoring_classes(id,name,subject,grade_level,institution_id,created_at,updated_at)
  VALUES('pool','试听课·高一','试听','高一','inst-synth','t','t');
INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,lesson_type,notes,institution_id,created_at,updated_at)
  VALUES('trial-ok','pool','2026-12-12T15:00:00.000Z','completed','trial','小明｜周末','inst-synth','t','t');
INSERT INTO salary_records(id,session_id,calculated_amount,adjusted_amount,is_settled,created_at)
  VALUES('pay-ok','trial-ok',24.75,24.75,0,'t');
INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,lesson_type,notes,institution_id,created_at,updated_at)
  VALUES('trial-odd','pool','2026-12-12T16:00:00.000Z','scheduled','trial','试听课','inst-synth','t','t');
INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,lesson_type,notes,institution_id,created_at,updated_at)
  VALUES('reward-paid','pool','2026-12-01T01:00:00.000Z','completed','regular','试听转化奖励：小明','inst-synth','t','t');
INSERT INTO salary_records(id,session_id,calculated_amount,is_settled,created_at)
  VALUES('pay-reward','reward-paid',50,0,'t');
INSERT INTO tutoring_sessions(id,class_id,scheduled_at,status,lesson_type,notes,institution_id,created_at,updated_at)
  VALUES('reward-open','pool','2026-12-02T01:00:00.000Z','scheduled','regular','试听转化奖励待发','inst-synth','t','t');
''');

    final backfill = scripts.where((s) => s.version == 63).toList();
    const MigrationRunner().run(db, backfill);
    const MigrationRunner().run(db, backfill);
    for (final statement in backfill.single.sql.split(';')) {
      final sql = statement.trim();
      if (!sql.contains('INSERT') && !sql.contains('CREATE')) continue;
      db.execute(sql);
    }

    final trial = db.select('SELECT * FROM trial_lessons').map((r) => r).toList();
    expect(trial, hasLength(1));
    expect(trial.single['id'], 'tl-trial-ok');
    expect(trial.single['session_id'], 'trial-ok');
    expect(trial.single['student_name'], '小明');
    expect(trial.single['grade_level'], '高一');
    expect(trial.single['institution_id'], 'inst-synth');
    expect(db.select("SELECT class_id FROM tutoring_sessions WHERE id='trial-ok'").single['class_id'], 'pool');
    expect(db.select("SELECT calculated_amount, adjusted_amount, is_settled FROM salary_records WHERE id='pay-ok'").single.values,
        [24.75, 24.75, 0]);
    expect(db.select("SELECT COUNT(*) n FROM trial_lessons WHERE session_id='trial-odd'").single['n'], 0);

    final rewards = db.select('SELECT * FROM salary_rewards ORDER BY id').toList();
    expect(rewards, hasLength(1));
    expect(rewards.single['id'], 'rw-reward-paid');
    expect(rewards.single['source_session_id'], 'reward-paid');
    expect(rewards.single['amount'], 50);
    expect(db.select("SELECT id FROM tutoring_sessions WHERE id='reward-paid'"), hasLength(1));
    expect(db.select("SELECT COUNT(*) n FROM salary_rewards WHERE source_session_id='reward-open'").single['n'], 0);
    expect(db.select('SELECT MAX(version) v FROM schema_version').single['v'], 63);
  });
}
