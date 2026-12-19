import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/app/workspace_access.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/platform/desktop_capability.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/notification_repository.dart';
import 'package:teacher_time_manager/data/repositories/stats_source_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/models/notification.dart';
import 'package:teacher_time_manager/domain/services/basic_workspace_controller.dart';
import 'package:teacher_time_manager/domain/services/notification_service.dart';
import 'package:teacher_time_manager/domain/services/notification_scheduler.dart';
class OpenAccess implements WorkspaceAccess {
 @override bool get canWrite=>true;
 @override String? get denialMessage=>null;
 @override void assertCanWrite(){}
}
class PendingDesktop extends UnsupportedDesktopCapability {
 final pending=Completer<void>();
 @override Future<void> notify({required String title,required String body})=>pending.future;
}
void main(){
 late Database db;late BasicWorkspaceController controller;late NotificationService service;late UserSettingsRepository settings;
 setUp(() async {
  db=sqlite3.openInMemory();const MigrationRunner().run(db,await FilesystemMigrationSource(findRepoRoot()!).loadAll());
  controller=BasicWorkspaceController(db,access:OpenAccess());settings=UserSettingsRepository(db);
  service=NotificationService(jobs:NotificationRepository(db),agenda:controller.repo,settings:settings,source:StatsSourceRepository(db));
 });
 tearDown(()=>db.dispose());
 test('tutoring reminders work without school semester',(){
  final student=controller.saveStudent(name:'Synthetic',subject:'',hourlyRate:100);
  controller.schedule(classId:student.id,date:'2026-12-20',start:'10:00',end:'11:30',recurrence:TutoringRecurrence.once);
  service.scheduleJobs(from:DateTime(2026,12,20),to:DateTime(2026,12,21),now:DateTime(2026,12,20,8));
  expect(service.jobs.listJobs().where((j)=>j.eventType==tutoringBeforeEvent),hasLength(1));
 });
 test('stopped scheduler does not mark notification after asynchronous delivery',() async {
  final now=DateTime(2026,12,20,9,30);
  service.jobs.upsertJob(UpsertNotificationJobInput(id:'synthetic',ruleId:tutoringBeforeRuleId,eventType:'synthetic',fireAt:now.toUtc().toIso8601String(),payload:const NotificationPayload(title:'Synthetic',body:'',sourceModule:'tutoring',sourceEntityId:'synthetic')),nowIso:now.toUtc().toIso8601String());
  final desktop=PendingDesktop();final scheduler=NotificationScheduler(service:service,settings:settings,desktop:desktop,clock:FixedAppClock(now));
  // Avoid regeneration of the deliberately synthetic pending job.
  final run=scheduler.runTick();scheduler.stop();desktop.pending.complete();await run;
  expect(service.jobs.listJobs().single.status,'pending');
 });
}
