import 'package:crypto/crypto.dart';
import 'dart:convert';
import '../domain/models/agenda.dart';

class MobileEvent {
  const MobileEvent(
      {required this.id,
      required this.title,
      required this.start,
      required this.end,
      required this.category,
      this.location = '',
      this.notes = '',
      this.completed = false});
  final String id, title, category, location, notes;
  final DateTime start, end;
  final bool completed;
  int get notificationId {
    final bytes = sha256.convert(utf8.encode(id)).bytes;
    return ((bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3]) &
        0x7fffffff;
  }

  factory MobileEvent.fromBlock(AgendaBlock b, {String notes = ''}) =>
      MobileEvent(
          id: '${b.category.name}:${b.id}:${b.meta?.occurrenceKey ?? b.start}',
          title: b.title,
          start: DateTime.parse(b.start).toLocal(),
          end: DateTime.parse(b.end).toLocal(),
          category: switch (b.category) {
            AgendaCategory.school => '学校课程',
            AgendaCategory.tutoring => '课外辅导',
            AgendaCategory.custom => b.meta?.typeLabel ?? '任务',
          },
          location: b.meta?.location ?? '',
          notes: notes,
          completed: b.meta?.completionStatus == 'completed' ||
              b.meta?.sessionStatus == 'completed');
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'start': start.toUtc().toIso8601String(),
        'end': end.toUtc().toIso8601String(),
        'category': category,
        'location': location,
        'notes': notes,
        'completed': completed
      };
  factory MobileEvent.fromJson(Map<String, dynamic> j) => MobileEvent(
      id: j['id'] as String,
      title: j['title'] as String,
      start: DateTime.parse(j['start'] as String).toLocal(),
      end: DateTime.parse(j['end'] as String).toLocal(),
      category: j['category'] as String,
      location: j['location'] as String? ?? '',
      notes: j['notes'] as String? ?? '',
      completed: j['completed'] == true);
}

List<MobileEvent> reminderEvents(
        List<MobileEvent> events, DateTime now, int lead) =>
    events
        .where((e) =>
            !e.completed &&
            e.start.subtract(Duration(minutes: lead)).isAfter(now) &&
            e.start.isBefore(now.add(const Duration(days: 7))))
        .take(300)
        .toList();

bool upcomingChanged(
    List<MobileEvent> old, List<MobileEvent> next, DateTime now) {
  // Midnight rollover must not report expired tasks as remote deletions.
  final until = now.add(const Duration(days: 7));
  String relevant(List<MobileEvent> events) => jsonEncode(events
      .where((e) => e.end.isAfter(now) && e.start.isBefore(until))
      .map((e) => e.toJson())
      .toList());
  return relevant(old) != relevant(next);
}
