import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';

/// Vue 周视图辅导课默认紫罗兰：底 `rgba(124,58,237,0.12)`，左侧 `#7C3AED`。
const defaultStudentFillHex = '#EFE7FD';
const defaultStudentAccentHex = '#7C3AED';
const defaultStudentCompletedFillHex = '#C4B5FD';

const defaultStudentFill = Color(0xFFEFE7FD);
const defaultStudentAccent = Color(0xFF7C3AED);
const defaultStudentCompletedFill = Color(0xFFC4B5FD);

const defaultSchoolFill = Color(0xFFE0E7FF);
const defaultSchoolAccent = Color(0xFF6366F1);
const defaultCustomAccent = Color(0xFF22C55E);
const defaultCustomFill = Color(0xFFECFDF5);
const defaultCustomAccentHex = '#22C55E';

class StudentColorPreset {
  const StudentColorPreset({
    required this.fill,
    required this.accent,
  });

  final Color fill;
  final Color accent;
}

/// 20 组浅底 + 深色条，按色相排列。
const studentColorPresets = <StudentColorPreset>[
  StudentColorPreset(fill: Color(0xFFEFE7FD), accent: Color(0xFF7C3AED)),
  StudentColorPreset(fill: Color(0xFFEDE9FE), accent: Color(0xFF6D28D9)),
  StudentColorPreset(fill: Color(0xFFE0E7FF), accent: Color(0xFF4F46E5)),
  StudentColorPreset(fill: Color(0xFFDBEAFE), accent: Color(0xFF2563EB)),
  StudentColorPreset(fill: Color(0xFFE0F2FE), accent: Color(0xFF0284C7)),
  StudentColorPreset(fill: Color(0xFFCFFAFE), accent: Color(0xFF0E7490)),
  StudentColorPreset(fill: Color(0xFFCCFBF1), accent: Color(0xFF0F766E)),
  StudentColorPreset(fill: Color(0xFFD1FAE5), accent: Color(0xFF059669)),
  StudentColorPreset(fill: Color(0xFFDCFCE7), accent: Color(0xFF16A34A)),
  StudentColorPreset(fill: Color(0xFFECFCCB), accent: Color(0xFF65A30D)),
  StudentColorPreset(fill: Color(0xFFFEF9C3), accent: Color(0xFFCA8A04)),
  StudentColorPreset(fill: Color(0xFFFFEDD5), accent: Color(0xFFEA580C)),
  StudentColorPreset(fill: Color(0xFFFEE2E2), accent: Color(0xFFDC2626)),
  StudentColorPreset(fill: Color(0xFFFCE7F3), accent: Color(0xFFDB2777)),
  StudentColorPreset(fill: Color(0xFFF3E8FF), accent: Color(0xFFA21CAF)),
  StudentColorPreset(fill: Color(0xFFFAE8FF), accent: Color(0xFFC026D3)),
  StudentColorPreset(fill: Color(0xFFFFE4E6), accent: Color(0xFFE11D48)),
  StudentColorPreset(fill: Color(0xFFE2E8F0), accent: Color(0xFF475569)),
  StudentColorPreset(fill: Color(0xFFF5F5F4), accent: Color(0xFF57534E)),
  StudentColorPreset(fill: Color(0xFFE0E7EA), accent: Color(0xFF334155)),
];

Color? parseHexColor(String? raw) {
  if (raw == null) return null;
  var text = raw.trim();
  if (text.startsWith('#')) text = text.substring(1);
  if (text.length == 3) {
    text = '${text[0]}${text[0]}${text[1]}${text[1]}${text[2]}${text[2]}';
  }
  if (text.length != 6) return null;
  final value = int.tryParse(text, radix: 16);
  if (value == null) return null;
  return Color(0xFF000000 | value);
}

String colorToHex(Color color) {
  final red = (color.r * 255.0).round().clamp(0, 255);
  final green = (color.g * 255.0).round().clamp(0, 255);
  final blue = (color.b * 255.0).round().clamp(0, 255);
  return '#${red.toRadixString(16).padLeft(2, '0')}'
          '${green.toRadixString(16).padLeft(2, '0')}'
          '${blue.toRadixString(16).padLeft(2, '0')}'
      .toUpperCase();
}

AgendaBlockMeta studentColorMeta(TutoringClass? klass) {
  if (klass == null) return const AgendaBlockMeta();
  return AgendaBlockMeta(
    blockFillColor: klass.blockFillColor,
    blockAccentColor: klass.blockAccentColor,
  );
}

Color deriveFillFromAccent(Color accent) {
  return Color.lerp(const Color(0xFFFFFFFF), accent, 0.16) ??
      accent.withValues(alpha: 0.16);
}

({Color fill, Color accent}) resolveSchoolBlockColors(AgendaBlock block) {
  final customFill = parseHexColor(block.meta?.blockFillColor);
  final customAccent = parseHexColor(block.meta?.blockAccentColor);
  final fallbackAccent =
      parseHexColor(block.meta?.taskColor) ?? defaultSchoolAccent;
  final accent = customAccent ?? fallbackAccent;
  final fill = customFill ?? deriveFillFromAccent(accent);
  return (fill: fill, accent: accent);
}

({Color fill, Color accent}) resolveCustomBlockColors(AgendaBlock block) {
  if (block.meta?.completionStatus == 'completed') {
    return (
      fill: parseHexColor(block.meta?.blockFillColor) ??
          defaultStudentCompletedFill,
      accent:
          parseHexColor(block.meta?.blockAccentColor) ?? defaultStudentAccent,
    );
  }
  final accent = parseHexColor(block.meta?.taskColor) ?? defaultCustomAccent;
  return (fill: deriveFillFromAccent(accent), accent: accent);
}

String normalizeHex(String? raw) {
  final color = parseHexColor(raw);
  if (color == null) return '';
  return colorToHex(color);
}

bool sameNormalizedHex(String? left, String? right) {
  final a = normalizeHex(left);
  final b = normalizeHex(right);
  return a.isNotEmpty && a == b;
}

String effectiveCompletedFillHex(String? stored) {
  final value = normalizeHex(stored);
  return value.isEmpty ? defaultStudentCompletedFillHex : value;
}

String effectiveCompletedAccentHex(String? stored) {
  final value = normalizeHex(stored);
  return value.isEmpty ? defaultStudentAccentHex : value;
}

String effectivePendingFillHex(String? stored) {
  final value = normalizeHex(stored);
  return value.isEmpty ? defaultStudentFillHex : value;
}

bool pendingFillReserved({
  required String? pendingFillHex,
  required String? completedFillHex,
}) {
  return sameNormalizedHex(
    effectivePendingFillHex(pendingFillHex),
    effectiveCompletedFillHex(completedFillHex),
  );
}

({Color fill, Color accent}) resolveTutoringBlockColors(
  AgendaBlock block, {
  String? completedFillHex,
  String? completedAccentHex,
}) {
  final customFill = parseHexColor(block.meta?.blockFillColor);
  final customAccent = parseHexColor(block.meta?.blockAccentColor);
  final completed = block.meta?.completionStatus == 'completed';
  if (completed) {
    return (
      fill: parseHexColor(effectiveCompletedFillHex(completedFillHex)) ??
          defaultStudentCompletedFill,
      accent: parseHexColor(effectiveCompletedAccentHex(completedAccentHex)) ??
          defaultStudentAccent,
    );
  }
  final fill = customFill ?? defaultStudentFill;
  final accent = customAccent ?? defaultStudentAccent;
  return (fill: fill, accent: accent);
}
