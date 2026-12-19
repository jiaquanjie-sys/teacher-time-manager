import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/mobile/mobile_event.dart';
import 'package:teacher_time_manager/mobile/mobile_projection.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'mobile projection follows desktop edits, completion, deletion and offline JSON',
      () async {
    final db = sqlite3.openInMemory();
    addTearDown(db.dispose);
    const MigrationRunner()
        .run(db, await FilesystemMigrationSource(findRepoRoot()!).loadAll());
    final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)), now = DateTime(2026, 10, 14, 8);
    void task(String id, int hour, CustomTaskStatus status) =>
        repo.upsertCustomTask(
            id: id,
            typeLabel: '备课',
            title: id,
            color: '#176B61',
            scheduledAt: DateTime(2026, 10, 14, hour).toUtc().toIso8601String(),
            durationMinutes: 60,
            status: status,
            notes: '会议室 A',
            nowIso: now.toUtc().toIso8601String());
    task('planned', 10, CustomTaskStatus.planned);
    task('done', 11, CustomTaskStatus.done);
    task('skipped', 12, CustomTaskStatus.skipped);
    final old = projectMobileEvents(db, now);
    expect(old.length, 2);
    expect(old.first.notes, '会议室 A');
    expect(reminderEvents(old, now, 10).map((e) => e.title), ['备课 · planned']);
    final cache = [
      for (final j
          in jsonDecode(jsonEncode(old.map((e) => e.toJson()).toList()))
              as List)
        MobileEvent.fromJson(Map<String, dynamic>.from(j as Map))
    ];
    expect(cache.first.start, old.first.start);
    expect(cache.first.notificationId, old.first.notificationId);
    task('planned', 14, CustomTaskStatus.planned);
    final changed = projectMobileEvents(db, now);
    expect(changed.last.start.hour, 14);
    expect(upcomingChanged(old, changed, now), true);
    repo.deleteCustomTask('planned');
    expect(reminderEvents(projectMobileEvents(db, now), now, 10), isEmpty);
  });
  test('expired reminders, completed tasks and beyond horizon never schedule',
      () {
    final now = DateTime(2026, 10, 14, 8);
    MobileEvent e(String id, DateTime start, {bool done = false}) =>
        MobileEvent(
            id: id,
            title: id,
            start: start,
            end: start.add(const Duration(hours: 1)),
            category: '任务',
            completed: done);
    final past = e('past', now.subtract(const Duration(hours: 2)));
    final future = e('next', now.add(const Duration(hours: 1)));
    expect(
        reminderEvents([
          past,
          future,
          e('done', future.start, done: true),
          e('far', now.add(const Duration(days: 8)))
        ], now, 10),
        [future]);
    expect(upcomingChanged([past, future], [future], now), false);
    expect(upcomingChanged([future], [], now), true);
  });
}
