import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

/// 课块可编辑的学生档案 id：正式课用 classId；已转化试听用转化学生 id。
String? editableStudentClassIdForBlock({
  required AgendaBlock block,
  required TutoringClass? Function(String id) classById,
  required TutoringSession? Function(String id) sessionById,
}) {
  if (block.category != AgendaCategory.tutoring) return null;
  if (block.meta?.lessonType == 'trial') {
    final sessionId = block.meta?.sessionId?.trim() ?? '';
    if (sessionId.isEmpty) return null;
    final session = sessionById(sessionId);
    if (session == null) return null;
    return extractConvertedClassId(session.notes);
  }
  final classId = block.meta?.classId?.trim() ?? '';
  if (classId.isEmpty) return null;
  final klass = classById(classId);
  if (klass == null) return null;
  if (isTrialPoolClass(name: klass.name, subject: klass.subject)) return null;
  return classId;
}
