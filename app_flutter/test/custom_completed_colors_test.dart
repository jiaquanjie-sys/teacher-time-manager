import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/student_block_colors.dart';

void main() {
  AgendaBlock task(String status, {String? fill, String? accent}) => AgendaBlock(
    id: 'custom:1', title: '任务',
    start: '2026-11-14T10:00:00Z', end: '2026-11-14T11:00:00Z',
    category: AgendaCategory.custom,
    meta: AgendaBlockMeta(taskColor: '#2563EB', completionStatus: status,
      blockFillColor: fill, blockAccentColor: accent),
  );

  test('completion changes task color and undo restores the original', () {
    final pending = resolveCustomBlockColors(task('pending'));
    final done = resolveCustomBlockColors(task('completed'));
    expect(done.fill, defaultStudentCompletedFill);
    expect(done.fill, isNot(pending.fill));
    expect(resolveCustomBlockColors(task('pending')).accent, const Color(0xFF2563EB));
  });

  test('custom completion overrides are independent of tutoring overrides', () {
    final custom = task('completed', fill: '#FEE2E2', accent: '#DC2626');
    final before = resolveCustomBlockColors(custom);
    resolveTutoringBlockColors(custom, completedFillHex: '#DBEAFE',
      completedAccentHex: '#2563EB');
    expect(resolveCustomBlockColors(custom), before);
    expect(before.fill, const Color(0xFFFEE2E2));
    expect(before.accent, const Color(0xFFDC2626));
    expect(resolveCustomBlockColors(task('pending', fill: '#FEE2E2')).accent,
      const Color(0xFF2563EB));
  });
}
