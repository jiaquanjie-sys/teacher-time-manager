import 'dart:ui';

import 'package:teacher_time_manager/domain/services/student_block_colors.dart';

class StudentChipTone {
  const StudentChipTone({
    required this.background,
    required this.border,
    required this.color,
  });

  final Color background;
  final Color border;
  final Color color;
}

const _studentTones = [
  StudentChipTone(
      background: Color(0xFFDDF5EA),
      border: Color(0xFF5ECF9C),
      color: Color(0xFF0F766E)),
  StudentChipTone(
      background: Color(0xFFDCEBFA),
      border: Color(0xFF6BA8E8),
      color: Color(0xFF1E4E8C)),
  StudentChipTone(
      background: Color(0xFFF8E4EC),
      border: Color(0xFFE08AAD),
      color: Color(0xFF9D3B66)),
  StudentChipTone(
      background: Color(0xFFDCF3F2),
      border: Color(0xFF5CBCB8),
      color: Color(0xFF0F6B68)),
  StudentChipTone(
      background: Color(0xFFE8E4F8),
      border: Color(0xFF9B8FE0),
      color: Color(0xFF4C3D99)),
  StudentChipTone(
      background: Color(0xFFF8E8DF),
      border: Color(0xFFE0A07A),
      color: Color(0xFF9A4F2A)),
  StudentChipTone(
      background: Color(0xFFDDEAF6),
      border: Color(0xFF7AA8D4),
      color: Color(0xFF2F5F8A)),
  StudentChipTone(
      background: Color(0xFFEAF3DD),
      border: Color(0xFF8FBF6A),
      color: Color(0xFF3F6B24)),
  StudentChipTone(
      background: Color(0xFFF3E3F0),
      border: Color(0xFFC98FBE),
      color: Color(0xFF7A3A72)),
  StudentChipTone(
      background: Color(0xFFE2F0F6),
      border: Color(0xFF6EB5C9),
      color: Color(0xFF1F6B7A)),
  StudentChipTone(
      background: Color(0xFFF5E6E2),
      border: Color(0xFFD49A90),
      color: Color(0xFF8B4A42)),
  StudentChipTone(
      background: Color(0xFFE6EAF8),
      border: Color(0xFF8FA0D9),
      color: Color(0xFF3F4F99)),
];

const trialTone = StudentChipTone(
  background: Color(0xFFFED7AA),
  border: Color(0xFFEA580C),
  color: Color(0xFF9A3412),
);

int _hashKey(String key) {
  var hash = 2166136261;
  for (final code in key.codeUnits) {
    hash ^= code;
    hash = (hash * 16777619) & 0xFFFFFFFF;
  }
  return hash;
}

int _paletteIndex(int ordinal, String key) {
  return (ordinal * 7 + (_hashKey(key) % 5)) % _studentTones.length;
}

Map<String, StudentChipTone> buildStudentToneMap(
  List<({String id, String name})> students,
) {
  final map = <String, StudentChipTone>{};
  for (var i = 0; i < students.length; i++) {
    map[students[i].id] = _studentTones[_paletteIndex(i, students[i].id)];
  }
  return map;
}

StudentChipTone resolveStudentChipTone({
  String? classId,
  String? className,
  required String title,
  String? lessonType,
  String? completionStatus,
  required Map<String, StudentChipTone> toneMap,
  String? fillHex,
  String? accentHex,
  String? completedFillHex,
  String? completedAccentHex,
}) {
  if (completionStatus == 'completed') {
    return StudentChipTone(
      background: parseHexColor(effectiveCompletedFillHex(completedFillHex)) ??
          defaultStudentCompletedFill,
      border: parseHexColor(effectiveCompletedAccentHex(completedAccentHex)) ??
          defaultStudentAccent,
      color: const Color(0xFF0F172A),
    );
  }
  final customFill = parseHexColor(fillHex);
  final customAccent = parseHexColor(accentHex);
  if (customFill != null || customAccent != null) {
    return StudentChipTone(
      background: customFill ?? defaultStudentFill,
      border: customAccent ?? defaultStudentAccent,
      color: const Color(0xFF0F172A),
    );
  }
  if (lessonType == 'trial') {
    return trialTone;
  }
  return const StudentChipTone(
    background: defaultStudentFill,
    border: defaultStudentAccent,
    color: Color(0xFF0F172A),
  );
}
