import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/lesson_block_markers.dart';

void main() {
  test('trial star only after completed', () {
    final pending = AgendaBlock(
      id: '1',
      title: '试听',
      start: '2026-09-11T08:00:00.000Z',
      end: '2026-09-11T08:40:00.000Z',
      category: AgendaCategory.tutoring,
      meta: const AgendaBlockMeta(lessonType: 'trial'),
    );
    final done = AgendaBlock(
      id: '2',
      title: '试听',
      start: '2026-09-11T08:00:00.000Z',
      end: '2026-09-11T08:40:00.000Z',
      category: AgendaCategory.tutoring,
      meta: const AgendaBlockMeta(
        lessonType: 'trial',
        completionStatus: 'completed',
        sessionId: 's1',
      ),
    );
    expect(shouldShowTrialStar(block: pending, enabled: true), isFalse);
    expect(shouldShowTrialStar(block: done, enabled: true), isTrue);
    expect(shouldShowTrialStar(block: done, enabled: false), isFalse);
  });

  test('prep book only when pending tutoring', () {
    final pending = AgendaBlock(
      id: '1',
      title: '正式',
      start: '2026-09-11T08:00:00.000Z',
      end: '2026-09-11T09:00:00.000Z',
      category: AgendaCategory.tutoring,
      meta: const AgendaBlockMeta(
        scheduleId: 'sch',
        occurrenceDate: '2026-09-11',
      ),
    );
    final done = AgendaBlock(
      id: '2',
      title: '正式',
      start: '2026-09-11T08:00:00.000Z',
      end: '2026-09-11T09:00:00.000Z',
      category: AgendaCategory.tutoring,
      meta: const AgendaBlockMeta(
        scheduleId: 'sch',
        occurrenceDate: '2026-09-11',
        completionStatus: 'completed',
        sessionId: 's1',
      ),
    );
    expect(shouldShowPrepBook(block: pending, enabled: true), isTrue);
    expect(lessonPrepKeyFor(pending), 'occurrence:sch:2026-09-11');
    expect(shouldShowPrepBook(block: done, enabled: true), isFalse);
    expect(lessonPrepKeyFor(done), isNull);
  });
}
