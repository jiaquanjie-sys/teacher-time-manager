import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/month_agenda_student_colors.dart';
import 'package:teacher_time_manager/domain/services/student_block_colors.dart';

void main() {
  test('parseHexColor accepts #RGB and #RRGGBB', () {
    expect(parseHexColor('#7C3AED'), const Color(0xFF7C3AED));
    expect(parseHexColor('efe7fd'), const Color(0xFFEFE7FD));
    expect(parseHexColor('#abc'), const Color(0xFFAABBCC));
    expect(parseHexColor('not-a-color'), isNull);
  });

  test('colorToHex round-trips 6-digit hex', () {
    expect(colorToHex(const Color(0xFF7C3AED)), '#7C3AED');
    expect(parseHexColor(colorToHex(defaultStudentFill)), defaultStudentFill);
  });

  test('uncolored tutoring blocks use Vue violet defaults', () {
    const block = AgendaBlock(
      id: 'b1',
      title: '小明',
      start: '2026-08-31T10:00:00Z',
      end: '2026-08-31T11:00:00Z',
      category: AgendaCategory.tutoring,
    );
    final colors = resolveTutoringBlockColors(block);
    expect(colors.fill, defaultStudentFill);
    expect(colors.accent, defaultStudentAccent);

    const done = AgendaBlock(
      id: 'b2',
      title: '小明',
      start: '2026-08-31T10:00:00Z',
      end: '2026-08-31T11:00:00Z',
      category: AgendaCategory.tutoring,
      meta: AgendaBlockMeta(completionStatus: 'completed'),
    );
    expect(resolveTutoringBlockColors(done).fill, defaultStudentCompletedFill);
  });

  test('custom student colors override defaults', () {
    const block = AgendaBlock(
      id: 'b1',
      title: '小明',
      start: '2026-08-31T10:00:00Z',
      end: '2026-08-31T11:00:00Z',
      category: AgendaCategory.tutoring,
      meta: AgendaBlockMeta(
        blockFillColor: '#DBEAFE',
        blockAccentColor: '#2563EB',
      ),
    );
    final colors = resolveTutoringBlockColors(block);
    expect(colors.fill, const Color(0xFFDBEAFE));
    expect(colors.accent, const Color(0xFF2563EB));
  });

  test('month chips default to violet; trial stays orange without custom color', () {
    const emptyMap = <String, StudentChipTone>{};
    final regular = resolveStudentChipTone(
      title: '小明',
      toneMap: emptyMap,
    );
    expect(regular.background, defaultStudentFill);
    expect(regular.border, defaultStudentAccent);

    final trial = resolveStudentChipTone(
      title: '试听',
      lessonType: 'trial',
      toneMap: emptyMap,
    );
    expect(trial.background, const Color(0xFFFED7AA));
    expect(trial.border, const Color(0xFFEA580C));
  });

  test('school blocks use course color then custom fill/accent', () {
    const fallback = AgendaBlock(
      id: 's1',
      title: '数学',
      start: '2026-08-31T08:00:00Z',
      end: '2026-08-31T08:45:00Z',
      category: AgendaCategory.school,
      meta: AgendaBlockMeta(taskColor: '#3B82F6', courseId: 'c1'),
    );
    final fallbackColors = resolveSchoolBlockColors(fallback);
    expect(fallbackColors.accent, const Color(0xFF3B82F6));
    expect(fallbackColors.fill, deriveFillFromAccent(const Color(0xFF3B82F6)));

    const custom = AgendaBlock(
      id: 's2',
      title: '数学',
      start: '2026-08-31T08:00:00Z',
      end: '2026-08-31T08:45:00Z',
      category: AgendaCategory.school,
      meta: AgendaBlockMeta(
        courseId: 'c1',
        taskColor: '#3B82F6',
        blockFillColor: '#DBEAFE',
        blockAccentColor: '#2563EB',
      ),
    );
    final customColors = resolveSchoolBlockColors(custom);
    expect(customColors.fill, const Color(0xFFDBEAFE));
    expect(customColors.accent, const Color(0xFF2563EB));
  });

  test('custom task color is single-instance accent with derived fill', () {
    const block = AgendaBlock(
      id: 't1',
      title: '备课',
      start: '2026-08-31T20:00:00Z',
      end: '2026-08-31T21:00:00Z',
      category: AgendaCategory.custom,
      meta: AgendaBlockMeta(customTaskId: 'ct1', taskColor: '#EA580C'),
    );
    final colors = resolveCustomBlockColors(block);
    expect(colors.accent, const Color(0xFFEA580C));
    expect(colors.fill, deriveFillFromAccent(const Color(0xFFEA580C)));
  });

  test('completed tutoring uses the unified completed color, not student custom', () {
    const done = AgendaBlock(
      id: 'b2',
      title: '小明',
      start: '2026-08-31T10:00:00Z',
      end: '2026-08-31T11:00:00Z',
      category: AgendaCategory.tutoring,
      meta: AgendaBlockMeta(
        completionStatus: 'completed',
        blockFillColor: '#DBEAFE',
        blockAccentColor: '#2563EB',
      ),
    );
    expect(resolveTutoringBlockColors(done).fill, defaultStudentCompletedFill);
    expect(resolveTutoringBlockColors(done).accent, defaultStudentAccent);

    final customCompleted = resolveTutoringBlockColors(
      done,
      completedFillHex: '#FEE2E2',
      completedAccentHex: '#DC2626',
    );
    expect(customCompleted.fill, const Color(0xFFFEE2E2));
    expect(customCompleted.accent, const Color(0xFFDC2626));
  });

  test('pending fill cannot reuse the completed fill', () {
    expect(
      pendingFillReserved(
        pendingFillHex: defaultStudentCompletedFillHex,
        completedFillHex: null,
      ),
      isTrue,
    );
    expect(
      pendingFillReserved(
        pendingFillHex: defaultStudentFillHex,
        completedFillHex: null,
      ),
      isFalse,
    );
    expect(
      pendingFillReserved(
        pendingFillHex: '#dbeafe',
        completedFillHex: '#DBEAFE',
      ),
      isTrue,
    );
  });

  test('month completed chips use unified completed color not student custom', () {
    final tone = resolveStudentChipTone(
      title: '小明',
      completionStatus: 'completed',
      toneMap: const {},
      fillHex: '#DBEAFE',
      accentHex: '#2563EB',
    );
    expect(tone.background, defaultStudentCompletedFill);
    expect(tone.border, defaultStudentAccent);

    final custom = resolveStudentChipTone(
      title: '小明',
      completionStatus: 'completed',
      toneMap: const {},
      fillHex: '#DBEAFE',
      completedFillHex: '#FEE2E2',
      completedAccentHex: '#DC2626',
    );
    expect(custom.background, const Color(0xFFFEE2E2));
    expect(custom.border, const Color(0xFFDC2626));
  });

  test('student color presets include the Vue violet pair', () {
    expect(studentColorPresets, hasLength(20));
    expect(
      studentColorPresets.first.fill,
      defaultStudentFill,
    );
    expect(
      studentColorPresets.first.accent,
      defaultStudentAccent,
    );
  });
}
