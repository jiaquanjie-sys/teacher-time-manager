import 'dart:convert';

import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';

const customTextbookVersion = '__custom__';

class StudentAgendaProfileMeta {
  const StudentAgendaProfileMeta({
    this.classId,
    this.province,
    this.city,
    this.textbookVersion,
    this.academicPerformance,
    this.schoolProgress,
  });

  final String? classId;
  final String? province;
  final String? city;
  final String? textbookVersion;
  final String? academicPerformance;
  final String? schoolProgress;

  AgendaBlockMeta toAgendaMeta() {
    return AgendaBlockMeta(
      classId: classId,
      province: province,
      city: city,
      textbookVersion: textbookVersion,
      academicPerformance: academicPerformance,
      schoolProgress: schoolProgress,
    );
  }
}

class TutoringAgendaDisplayFields {
  const TutoringAgendaDisplayFields({
    this.className,
    this.gradeLevel,
    this.subject,
    this.location,
    required this.profile,
  });

  final String? className;
  final String? gradeLevel;
  final String? subject;
  final String? location;
  final StudentAgendaProfileMeta profile;
}

String? _textbookVersion(String preset, String custom) {
  final trimmedPreset = preset.trim();
  final trimmedCustom = custom.trim();
  if (trimmedPreset == customTextbookVersion ||
      (trimmedPreset.isEmpty && trimmedCustom.isNotEmpty)) {
    return trimmedCustom.isEmpty ? null : trimmedCustom;
  }
  if (trimmedPreset.isNotEmpty) return trimmedPreset;
  return null;
}

StudentAgendaProfileMeta buildStudentAgendaProfileMeta(
    TutoringClass? tutoringClass) {
  if (tutoringClass == null) {
    return const StudentAgendaProfileMeta();
  }
  final province = tutoringClass.province.trim();
  final city = tutoringClass.city.trim();
  final academic = tutoringClass.academicPerformance.trim();
  final progress = tutoringClass.schoolProgress.trim();
  return StudentAgendaProfileMeta(
    classId: tutoringClass.id,
    province: province.isEmpty ? null : province,
    city: city.isEmpty ? null : city,
    textbookVersion: _textbookVersion(
      tutoringClass.textbookVersionPreset,
      tutoringClass.textbookVersionCustom,
    ),
    academicPerformance: academic.isEmpty ? null : academic,
    schoolProgress: progress.isEmpty ? null : progress,
  );
}

Map<String, dynamic>? parseCompletionSnapshot(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) {
      return decoded.map((key, value) => MapEntry(key.toString(), value));
    }
  } catch (_) {}
  return null;
}

String buildCompletionSnapshotJson(TutoringClass tutoringClass,
    {bool noShow = false}) {
  return jsonEncode({
    if (noShow) 'attendance': 'no_show',
    'gradeLevel': tutoringClass.gradeLevel,
    'className': tutoringClass.name,
    'subject': tutoringClass.subject,
    'province': tutoringClass.province,
    'city': tutoringClass.city,
    'textbookVersionPreset': tutoringClass.textbookVersionPreset,
    'textbookVersionCustom': tutoringClass.textbookVersionCustom,
    'academicPerformance': tutoringClass.academicPerformance,
    'schoolProgress': tutoringClass.schoolProgress,
  });
}

TutoringAgendaDisplayFields tutoringAgendaDisplayFields(
  TutoringSession? session,
  TutoringClass? tutoringClass,
  String completionStatus,
) {
  final currentGrade = tutoringClass?.gradeLevel.trim();
  final grade =
      (currentGrade == null || currentGrade.isEmpty) ? null : currentGrade;

  if (completionStatus == 'completed' && session?.completionSnapshot != null) {
    final snapshot = parseCompletionSnapshot(session!.completionSnapshot);
    if (snapshot != null) {
      String? trimField(String key) {
        final value = snapshot[key]?.toString().trim();
        return (value == null || value.isEmpty) ? null : value;
      }

      final preset = snapshot['textbookVersionPreset']?.toString() ?? '';
      final custom = snapshot['textbookVersionCustom']?.toString() ?? '';
      return TutoringAgendaDisplayFields(
        className: trimField('className') ?? tutoringClass?.name,
        gradeLevel: grade ?? trimField('gradeLevel'),
        subject: trimField('subject') ?? tutoringClass?.subject,
        location: tutoringClass?.defaultLocation,
        profile: StudentAgendaProfileMeta(
          classId: tutoringClass?.id,
          province: trimField('province'),
          city: trimField('city'),
          textbookVersion: _textbookVersion(preset, custom),
          academicPerformance: trimField('academicPerformance'),
          schoolProgress: trimField('schoolProgress'),
        ),
      );
    }
  }

  return TutoringAgendaDisplayFields(
    className: tutoringClass?.name,
    gradeLevel: grade,
    subject: tutoringClass?.subject,
    location: tutoringClass?.defaultLocation,
    profile: buildStudentAgendaProfileMeta(tutoringClass),
  );
}
