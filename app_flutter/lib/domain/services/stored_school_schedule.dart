import '../../data/repositories/agenda_repository.dart';
import '../models/school_schedule.dart';
import 'teaching_week.dart';

/// Read-only projection of retained school schedules for conflicts/reminders.
class StoredSchoolSchedule {
  const StoredSchoolSchedule(this.repo);
  final AgendaRepository repo;
  List<ScheduleEntryWithCourse> getScheduleForDate(DateTime date) {
    final semester=repo.activeSemester();
    if(semester==null)return const [];
    final week=computeTeachingWeek(date,semester);
    if(week==null)return const [];
    return repo.listEntries(week).where((entry)=>entry.dayOfWeek==date.weekday).toList();
  }
}
