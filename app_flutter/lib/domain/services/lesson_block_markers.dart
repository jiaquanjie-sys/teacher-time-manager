import 'package:teacher_time_manager/domain/models/agenda.dart';

/// 备课状态键：有 session 用 session，否则用排课 occurrence。
String? lessonPrepKeyFor(AgendaBlock block) {
  if (block.category != AgendaCategory.tutoring) return null;
  final meta = block.meta;
  if (meta == null) return null;
  if (meta.completionStatus == 'completed') return null;
  final sessionId = meta.sessionId?.trim() ?? '';
  if (sessionId.isNotEmpty) return 'session:$sessionId';
  final scheduleId = meta.scheduleId?.trim() ?? '';
  final date = meta.occurrenceDate?.trim() ?? '';
  if (scheduleId.isNotEmpty && date.isNotEmpty) {
    return 'occurrence:$scheduleId:$date';
  }
  return null;
}

bool shouldShowTrialStar({
  required AgendaBlock block,
  required bool enabled,
}) {
  if (!enabled) return false;
  final meta = block.meta;
  if (meta == null) return false;
  if (meta.lessonType != 'trial') return false;
  return meta.completionStatus == 'completed';
}

bool shouldShowPrepBook({
  required AgendaBlock block,
  required bool enabled,
}) {
  if (!enabled) return false;
  return lessonPrepKeyFor(block) != null;
}
