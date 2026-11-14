import 'package:sqlite3/sqlite3.dart';
import '../data/repositories/agenda_repository.dart';
import '../domain/services/home_dashboard_service.dart';
import 'mobile_event.dart';

/// Uses the desktop aggregator, including school overrides and rescheduling.
List<MobileEvent> projectMobileEvents(Database db, DateTime now) {
  final repo = AgendaRepository(db),
      dashboard = HomeDashboardService(AgendaRepository(db));
  final events = <String, MobileEvent>{};
  for (var offset = 0; offset < 9; offset++) {
    final week = dashboard.loadWeek(
        anchor: DateTime(now.year, now.month, now.day + offset * 7));
    for (final day in week.days) {
      for (final b in day.blocks) {
        String notes = '';
        if (b.meta?.customTaskId != null) {
          final rows = db.select(
              'SELECT notes,status FROM custom_tasks WHERE id=?',
              [b.meta!.customTaskId]);
          if (rows.isNotEmpty) {
            if (rows.first['status'] == 'skipped') continue;
            notes = rows.first['notes'] as String? ?? '';
          }
        } else if (b.meta?.sessionId != null) {
          notes = repo.sessionById(b.meta!.sessionId!)?.notes ?? '';
        }
        final event = MobileEvent.fromBlock(b, notes: notes);
        events[event.id] = event;
      }
    }
  }
  return events.values.toList()..sort((a, b) => a.start.compareTo(b.start));
}
