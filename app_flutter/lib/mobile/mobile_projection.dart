import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';
import '../data/repositories/agenda_repository.dart';
import '../domain/services/home_dashboard_service.dart';
import '../domain/services/period_timetable.dart';
import 'mobile_calendar.dart';
import 'mobile_event.dart';

/// Uses the desktop aggregator, including school overrides and rescheduling.
///
/// Without [from] and [to], this stays on the current week and the next eight
/// weeks so reminders keep their existing horizon. A caller can ask for another
/// span when the phone opens a date outside that cache.
List<MobileEvent> projectMobileEvents(Database db, DateTime now,
    {DateTime? from, DateTime? to}) {
  final repo = AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db)),
      dashboard = HomeDashboardService(repo, salary: OfficialSalaryOperations(repo));
  final semester = repo.activeSemester();
  final institutions = {
    for (final item in repo.listSalaryInstitutions()) item.id: item
  };
  final slots = _savedPeriodSlots(db);
  final events = <String, MobileEvent>{};
  void absorb(DateTime anchor) {
    final week = dashboard.loadWeek(anchor: anchor);
    for (final day in week.days) {
      for (final block in day.blocks) {
        String notes = '';
        if (block.meta?.customTaskId != null) {
          final rows = db.select(
              'SELECT notes,status FROM custom_tasks WHERE id=?',
              [block.meta!.customTaskId]);
          if (rows.isNotEmpty) {
            if (rows.first['status'] == 'skipped') continue;
            notes = rows.first['notes'] as String? ?? '';
          }
        } else if (block.meta?.sessionId != null) {
          notes = repo.sessionById(block.meta!.sessionId!)?.notes ?? '';
        }
        var event = MobileEvent.fromBlock(block,
            notes: notes,
            teachingWeek: week.teachingWeek,
            semesterName: semester?.name ?? '');
        final institution = institutions[event.institutionId];
        if (institution != null && event.institution.isEmpty) {
          event = event.copyWith(institution: institution.name);
        }
        event = applyInstitutionPay(event, institution);
        final period = exactPeriodLabel(_hhmm(event.start), _hhmm(event.end), slots);
        if (period != null) event = event.copyWith(periodLabel: period);
        events[event.id] = event;
      }
    }
  }

  if (from == null || to == null) {
    for (var offset = 0; offset < 9; offset++) {
      absorb(DateTime(now.year, now.month, now.day + offset * 7));
    }
  } else {
    var cursor = mondayOf(from);
    final last = dateOnly(to);
    while (!cursor.isAfter(last)) {
      absorb(cursor);
      cursor = cursor.add(const Duration(days: 7));
    }
  }
  return events.values.toList()..sort((a, b) => a.start.compareTo(b.start));
}

String _hhmm(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

List<PeriodSlot> _savedPeriodSlots(Database db) {
  try {
    final rows = db.select(
        'SELECT school_period_timetable_json AS timetable FROM user_preferences LIMIT 1');
    if (rows.isEmpty) return const [];
    final raw = rows.first['timetable'] as String? ?? '';
    if (!raw.contains('"slots"')) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! Map || decoded['slots'] is! List || (decoded['slots'] as List).isEmpty) {
      return const [];
    }
    return parseSchoolPeriodTimetableJson(raw).slots;
  } catch (_) {
    return const [];
  }
}
