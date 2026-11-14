import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/agenda_day_stats.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/next_agenda_task.dart';

class NextTaskBar extends StatelessWidget {
  const NextTaskBar({super.key, required this.focus, required this.now});

  final AgendaTaskFocus focus;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final current = focus.current;
    final next = focus.next;
    if (current == null && next == null) {
      return Text('暂无 upcoming 任务', style: Theme.of(context).textTheme.bodySmall);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F4F0),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFB7D8CE)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (current != null) ...[
            _chip('当前任务'),
            Text(nextTaskKindLabels[current.kind] ?? ''),
            Text(current.title, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (current.subtitle != null) Text(current.subtitle!),
            Text(formatAgendaTime(current.startAt)),
            const Text('进行中'),
          ],
          if (current != null && next != null) const Text('·'),
          if (next != null) ...[
            _chip('下一任务'),
            Text(nextTaskKindLabels[next.kind] ?? ''),
            Text(next.title, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (next.subtitle != null) Text(next.subtitle!),
            Text(formatAgendaTime(next.startAt)),
            Text(formatMinutesUntilStart(_minutesUntil(now, next.startAt))),
          ],
        ],
      ),
    );
  }

  Widget _chip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF1F6B5A),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
    );
  }
}

int _minutesUntil(DateTime from, String startAt) {
  final start = DateTime.tryParse(startAt);
  if (start == null) return 0;
  final delta = start.difference(from).inMinutes;
  return delta < 0 ? 0 : delta;
}
