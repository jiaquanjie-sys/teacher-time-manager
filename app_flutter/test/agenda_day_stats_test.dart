import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/agenda_day_stats.dart';

void main() {
  test('formatTutoringDayStatsLines matches earned/projected hours and money', () {
    const blocks = [
      AgendaBlock(
        id: 'a',
        title: '甲',
        start: '2026-03-02T01:00:00.000Z',
        end: '2026-03-02T02:00:00.000Z',
        category: AgendaCategory.tutoring,
        meta: AgendaBlockMeta(
          durationMinutes: 60,
          salaryAmount: 90,
          completionStatus: 'completed',
          lessonType: 'regular',
        ),
      ),
      AgendaBlock(
        id: 'b',
        title: '乙',
        start: '2026-03-02T03:00:00.000Z',
        end: '2026-03-02T04:00:00.000Z',
        category: AgendaCategory.tutoring,
        meta: AgendaBlockMeta(
          durationMinutes: 60,
          salaryAmount: 80,
          completionStatus: 'pending',
          lessonType: 'regular',
        ),
      ),
    ];
    final lines = formatTutoringDayStatsLines(blocks);
    expect(lines, isNotNull);
    expect(lines!.hours, '1h/2h');
    expect(lines.money, '¥90/¥170');
  });

  test('trial hours count as one half', () {
    const blocks = [
      AgendaBlock(
        id: 't',
        title: '试听',
        start: '2026-03-02T01:00:00.000Z',
        end: '2026-03-02T01:40:00.000Z',
        category: AgendaCategory.tutoring,
        meta: AgendaBlockMeta(
          durationMinutes: 40,
          salaryAmount: 30,
          completionStatus: 'completed',
          lessonType: 'trial',
        ),
      ),
    ];
    final summary = summarizeTutoringDayBlocks(blocks);
    expect(summary.earnedHours, closeTo(40 / 60 / 2, 0.0001));
  });
}
