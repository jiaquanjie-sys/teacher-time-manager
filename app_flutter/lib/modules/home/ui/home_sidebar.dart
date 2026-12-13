import 'package:flutter/material.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/home/ui/ai_schedule_chat.dart';
import 'package:teacher_time_manager/modules/home/ui/sidebar_focus_cards.dart';
import 'package:teacher_time_manager/modules/home/ui/tutoring_stats_card.dart';

class HomeSidebar extends StatelessWidget {
  const HomeSidebar({
    super.key,
    required this.repo,
    required this.clock,
    required this.focus,
    required this.todayTasks,
    required this.onToggleTodayTask,
    required this.onAddTask,
    required this.onAddSchedule,
    required this.tutoring,
    required this.settings,
    this.onScheduleSaved,
    this.addTaskPanel,
    this.reloadToken = 0,
    this.onOpenStats,
  });

  final AgendaRepository repo;
  final AppClock clock;
  final AgendaTaskFocus focus;
  final List<CustomTask> todayTasks;
  final ValueChanged<CustomTask> onToggleTodayTask;
  final VoidCallback onAddTask;
  final VoidCallback onAddSchedule;
  final TutoringService tutoring;
  final UserSettingsRepository settings;
  final VoidCallback? onScheduleSaved;
  final Widget? addTaskPanel;
  final int reloadToken;
  final VoidCallback? onOpenStats;

  @override
  Widget build(BuildContext context) {
    // 薪资统计固定在上方；排课/任务以悬浮卡片盖住下方区域并独立滚动。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TutoringStatsCard(
            repo: repo,
            clock: clock,
            reloadToken: reloadToken,
            onOpenStats: onOpenStats,
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  SidebarFocusCards(
                    focus: focus,
                    now: clock.now(),
                    todayTasks: todayTasks,
                    onToggleTask: onToggleTodayTask,
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.tonal(
                                  onPressed: onAddSchedule,
                                  child: const Text('排课'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton.tonal(
                                  onPressed: onAddTask,
                                  child: const Text('任务'),
                                ),
                              ),
                            ],
                          ),
                          if (onOpenStats != null) ...[
                            const SizedBox(height: 8),
                            OutlinedButton(
                              onPressed: onOpenStats,
                              child: const Text('统计中心'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AiScheduleChat(
                    tutoring: tutoring,
                    settings: settings,
                    clock: clock,
                    onSaved: onScheduleSaved,
                  ),
                ],
              ),
              if (addTaskPanel != null)
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                    child: Material(
                      type: MaterialType.transparency,
                      child: addTaskPanel!,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
