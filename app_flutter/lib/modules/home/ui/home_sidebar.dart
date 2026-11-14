import 'package:flutter/material.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/home/ui/ai_schedule_chat.dart';
import 'package:teacher_time_manager/modules/home/ui/tutoring_stats_card.dart';

class HomeSidebar extends StatelessWidget {
  const HomeSidebar({
    super.key,
    required this.repo,
    required this.clock,
    required this.customTasks,
    required this.onAddTask,
    required this.onAddSchedule,
    required this.tutoring,
    required this.settings,
    this.onScheduleSaved,
    this.addTaskPanel,
    this.reloadToken = 0,
    this.onOpenStats,
    this.onOpenTutoring,
  });

  final AgendaRepository repo;
  final AppClock clock;
  final CustomTasksWeekSummary customTasks;
  final VoidCallback onAddTask;
  final VoidCallback onAddSchedule;
  final TutoringService tutoring;
  final UserSettingsRepository settings;
  final VoidCallback? onScheduleSaved;
  final Widget? addTaskPanel;
  final int reloadToken;
  final VoidCallback? onOpenStats;
  final VoidCallback? onOpenTutoring;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = customTasks.taskCount == 0
        ? 0.0
        : (customTasks.completedCount / customTasks.taskCount).clamp(0.0, 1.0);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (addTaskPanel != null)
          addTaskPanel!
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: FilledButton.tonal(
                        onPressed: onAddSchedule, child: const Text('排课'))),
                      const SizedBox(width: 8),
                      Expanded(child: FilledButton.tonal(
                        onPressed: onAddTask, child: const Text('任务'))),
                    ],
                  ),                  if (onOpenStats != null) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: onOpenStats,
                      child: const Text('统计详情'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        TutoringStatsCard(
          repo: repo,
          clock: clock,
          reloadToken: reloadToken,
          onOpenTutoring: onOpenTutoring,
        ),
        const SizedBox(height: 12),
        AiScheduleChat(
          tutoring: tutoring,
          settings: settings,
          clock: clock,
          onSaved: onScheduleSaved,
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '本周任务',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  '${customTasks.completedCount} / ${customTasks.taskCount} 项',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(value: percent),
                const SizedBox(height: 8),
                Text(
                  '计划 ${customTasks.plannedMinutes} 分钟\n已完成 ${customTasks.completedMinutes} 分钟',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

