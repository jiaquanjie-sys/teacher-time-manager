import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/services/agenda_day_stats.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/next_agenda_task.dart';

/// 右侧栏：下个任务 + 今日待办（系统主题配色，与薪资卡同款表面）。
class SidebarFocusCards extends StatelessWidget {
  const SidebarFocusCards({
    super.key,
    required this.focus,
    required this.now,
    required this.todayTasks,
    required this.onToggleTask,
  });

  final AgendaTaskFocus focus;
  final DateTime now;
  final List<CustomTask> todayTasks;
  final ValueChanged<CustomTask> onToggleTask;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NextTaskCard(focus: focus, now: now),
        const SizedBox(height: 12),
        _TodayTodosCard(tasks: todayTasks, onToggle: onToggleTask),
      ],
    );
  }
}

class _NextTaskCard extends StatelessWidget {
  const _NextTaskCard({required this.focus, required this.now});

  final AgendaTaskFocus focus;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = focus.current;
    final next = focus.next;
    final task = current ?? next;
    final inProgress = current != null;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: task == null
            ? Text(
                '暂无即将开始的任务',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          inProgress ? '当前任务' : '下个任务',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: scheme.onPrimaryContainer,
                            height: 1.2,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        inProgress
                            ? '进行中'
                            : formatMinutesUntilStart(
                                _minutesUntil(now, task.startAt),
                              ),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _headline(task),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${formatAgendaTime(task.startAt)} – ${formatAgendaTime(task.endAt)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Text(
                        nextTaskKindLabels[task.kind] ?? '',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  String _headline(NextAgendaTask task) {
    final sub = task.subtitle?.trim();
    if (sub == null || sub.isEmpty) return task.title;
    return '${task.title} · $sub';
  }
}

class _TodayTodosCard extends StatelessWidget {
  const _TodayTodosCard({required this.tasks, required this.onToggle});

  final List<CustomTask> tasks;
  final ValueChanged<CustomTask> onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final visible =
        tasks.where((t) => t.status != CustomTaskStatus.skipped).toList();
    final doneCount =
        visible.where((t) => t.status == CustomTaskStatus.done).length;
    final ordered = [
      ...visible.where((t) => t.status != CustomTaskStatus.done),
      ...visible.where((t) => t.status == CustomTaskStatus.done),
    ];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 2, 2, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '今日待办',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '$doneCount / ${visible.length}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (ordered.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
                child: Text(
                  '今天还没有待办',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (var i = 0; i < ordered.length; i++)
                _TodoRow(
                  task: ordered[i],
                  highlighted: ordered[i].status != CustomTaskStatus.done &&
                      ordered.indexWhere(
                              (t) => t.status != CustomTaskStatus.done) ==
                          i,
                  onToggle: () => onToggle(ordered[i]),
                ),
          ],
        ),
      ),
    );
  }
}

class _TodoRow extends StatelessWidget {
  const _TodoRow({
    required this.task,
    required this.highlighted,
    required this.onToggle,
  });

  final CustomTask task;
  final bool highlighted;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final done = task.status == CustomTaskStatus.done;

    return Material(
      color: highlighted
          ? scheme.primaryContainer.withValues(alpha: 0.45)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          child: Row(
            children: [
              Icon(
                done ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 18,
                color: done ? scheme.primary : scheme.outline,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  task.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: done ? FontWeight.w400 : FontWeight.w500,
                    color: done ? scheme.onSurfaceVariant : scheme.onSurface,
                    decoration: done ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (!done) ...[
                const SizedBox(width: 6),
                Text(
                  '今天',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

int _minutesUntil(DateTime from, String startAt) {
  final start = DateTime.tryParse(startAt);
  if (start == null) return 0;
  final delta = start.difference(from).inMinutes;
  return delta < 0 ? 0 : delta;
}
