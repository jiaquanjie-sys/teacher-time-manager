import 'package:flutter/material.dart';

import 'package:teacher_time_manager/app/appearance_backdrop.dart';
import 'package:teacher_time_manager/app/appearance_scope.dart';
import 'package:teacher_time_manager/domain/models/appearance.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/agenda_day_stats.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/holiday_display.dart';
import 'package:teacher_time_manager/domain/services/month_agenda_student_colors.dart';
import 'package:teacher_time_manager/domain/services/student_block_colors.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';
import 'package:teacher_time_manager/modules/home/ui/week_agenda_panel.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/student_profile_fields.dart';

class MonthAgendaPanel extends StatelessWidget {
  const MonthAgendaPanel({
    super.key,
    required this.agenda,
    required this.showSalary,
    required this.studentFilterClassId,
    required this.onStudentFilterChanged,
    required this.onOpenWeek,
    this.institutions = const [],
    this.onDayPicked,
    this.onBlockAction,
    this.onSaveBlockTime,
    this.onSaveSessionSalary,
    this.studentById,
    this.sessionById,
    this.onSaveStudentProfile,
    this.onUpdateTrialKind,
    this.completedFillHex,
    this.completedAccentHex,
    this.holidays = const {},
  });

  final MonthAgenda agenda;
  final bool showSalary;
  final String studentFilterClassId;
  final ValueChanged<String> onStudentFilterChanged;
  final ValueChanged<String> onOpenWeek;
  final List<SalaryInstitution> institutions;
  final ValueChanged<String>? onDayPicked;
  final void Function(AgendaBlock block, BlockAction action)? onBlockAction;
  final Future<void> Function(
      AgendaBlock block, String startIso, String endIso)? onSaveBlockTime;
  final Future<void> Function(AgendaBlock block, double amount)?
      onSaveSessionSalary;
  final TutoringClass? Function(String id)? studentById;
  final TutoringSession? Function(String id)? sessionById;
  final Future<void> Function(String classId, StudentProfileValues profile)?
      onSaveStudentProfile;
  final Future<void> Function(AgendaBlock block, String trialKind)?
      onUpdateTrialKind;
  final String? completedFillHex;
  final String? completedAccentHex;
  final Map<String, HolidayInfo> holidays;

  @override
  Widget build(BuildContext context) {
    final filtering = studentFilterClassId.isNotEmpty;
    final visibleDays = [
      for (final day in agenda.days)
        MonthAgendaDay(
          date: day.date,
          day: day.day,
          inMonth: day.inMonth,
          isToday: day.isToday,
          blocks: studentFilterClassId.isEmpty
              ? day.blocks
              : day.blocks
                  .where((block) => block.meta?.classId == studentFilterClassId)
                  .toList(),
        ),
    ];
    final toneMap = buildStudentToneMap([
      for (final student in agenda.students)
        (id: student.id, name: student.name),
    ]);
    const weekdayLabels = ['一', '二', '三', '四', '五', '六', '日'];
    final rowCount = visibleDays.isEmpty ? 0 : (visibleDays.length / 7).ceil();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              for (final label in weekdayLabels)
                Expanded(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: rowCount == 0
                ? const SizedBox.shrink()
                : Builder(
                    builder: (context) {
                      final look = AppearanceScope.resolvedOf(context);
                      return AppearanceBackdrop(
                        color: look.agendaColor,
                        borderRadius: BorderRadius.circular(8),
                        child: Column(
                          children: [
                            for (var row = 0; row < rowCount; row++)
                              Expanded(
                                child: Row(
                                  children: [
                                    for (var col = 0; col < 7; col++)
                                      Expanded(
                                        child: _monthDayAt(
                                          visibleDays: visibleDays,
                                          index: row * 7 + col,
                                          filtering: filtering,
                                          showSalary: showSalary,
                                          toneMap: toneMap,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _monthDayAt({
    required List<MonthAgendaDay> visibleDays,
    required int index,
    required bool filtering,
    required bool showSalary,
    required Map<String, StudentChipTone> toneMap,
  }) {
    if (index >= visibleDays.length) return const SizedBox.shrink();
    final day = visibleDays[index];
    final weekStart = visibleDays[(index ~/ 7) * 7].date;
    return _MonthDayCell(
      day: day,
      showSalary: showSalary,
      filtering: filtering,
      weekStart: weekStart,
      toneMap: toneMap,
      institutions: institutions,
      studentById: studentById,
      sessionById: sessionById,
      onSaveStudentProfile: onSaveStudentProfile,
      completedFillHex: completedFillHex,
      completedAccentHex: completedAccentHex,
      onOpenWeek: onOpenWeek,
      onDayPicked: onDayPicked,
      onStudentFilterChanged: onStudentFilterChanged,
      onBlockAction: onBlockAction,
      onSaveBlockTime: onSaveBlockTime,
      onSaveSessionSalary: onSaveSessionSalary,
      onUpdateTrialKind: onUpdateTrialKind,
      holiday: holidayAt(holidays, day.date),
    );
  }
}

class _MonthDayCell extends StatelessWidget {
  const _MonthDayCell({
    required this.day,
    required this.showSalary,
    required this.filtering,
    required this.weekStart,
    required this.toneMap,
    required this.onOpenWeek,
    required this.onStudentFilterChanged,
    this.institutions = const [],
    this.studentById,
    this.sessionById,
    this.onSaveStudentProfile,
    this.onDayPicked,
    this.onBlockAction,
    this.onSaveBlockTime,
    this.onSaveSessionSalary,
    this.onUpdateTrialKind,
    this.completedFillHex,
    this.completedAccentHex,
    this.holiday,
  });

  final MonthAgendaDay day;
  final bool showSalary;
  final bool filtering;
  final String weekStart;
  final Map<String, StudentChipTone> toneMap;
  final List<SalaryInstitution> institutions;
  final TutoringClass? Function(String id)? studentById;
  final TutoringSession? Function(String id)? sessionById;
  final Future<void> Function(String classId, StudentProfileValues profile)?
      onSaveStudentProfile;
  final ValueChanged<String> onOpenWeek;
  final ValueChanged<String> onStudentFilterChanged;
  final ValueChanged<String>? onDayPicked;
  final void Function(AgendaBlock block, BlockAction action)? onBlockAction;
  final Future<void> Function(
      AgendaBlock block, String startIso, String endIso)? onSaveBlockTime;
  final Future<void> Function(AgendaBlock block, double amount)?
      onSaveSessionSalary;
  final Future<void> Function(AgendaBlock block, String trialKind)?
      onUpdateTrialKind;
  final String? completedFillHex;
  final String? completedAccentHex;
  final HolidayInfo? holiday;

  @override
  Widget build(BuildContext context) {
    final stats = formatTutoringDayStatsLines(day.blocks);
    final look = AppearanceScope.resolvedOf(context);
    final inMonthColor = look.agendaColor;
    final holidayLabel = holiday == null
        ? null
        : holidayBadgeLabel(holiday!.kind, holiday!.name);
    return Material(
      color: day.inMonth
          ? inMonthColor
          : look.agendaColor.withValues(alpha: look.agendaColor.a * 0.45),
      borderRadius: BorderRadius.circular(6),
      child: Ink(
        decoration: BoxDecoration(
          border: Border.all(
            color:
                day.isToday ? const Color(0xFF1F6B5A) : const Color(0xFFE2E8F0),
          ),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: !day.inMonth
                  ? null
                  : () {
                      if (onDayPicked != null) {
                        onDayPicked!(day.date);
                        return;
                      }
                      if (filtering) {
                        onStudentFilterChanged('');
                      } else {
                        onOpenWeek(weekStart);
                      }
                    },
              borderRadius: BorderRadius.circular(4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 36),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
                  child: Row(
                    children: [
                      Text(
                        '${day.day}',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: day.inMonth
                              ? (day.isToday ? const Color(0xFF1F6B5A) : null)
                              : const Color(0xFF94A3B8),
                        ),
                      ),
                      if (holidayLabel != null) ...[
                        const SizedBox(width: 4),
                        HolidayBadge(
                          label: holidayLabel,
                          kind: holiday?.kind,
                          name: holiday?.name,
                        ),
                      ],
                      if (stats != null) ...[
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            showSalary
                                ? '${stats.hours} ${stats.money}'
                                : stats.hours,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ] else
                        const Spacer(),
                      if (day.inMonth && !filtering)
                        InkWell(
                          onTap: () => onOpenWeek(weekStart),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                                horizontal: 4, vertical: 4),
                            child: Text(
                              '周',
                              style: TextStyle(
                                fontSize: 10,
                                color: Color(0xFF1F6B5A),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: _MonthDayBlockList(
                day: day,
                showSalary: showSalary,
                toneMap: toneMap,
                institutions: institutions,
                studentById: studentById,
                sessionById: sessionById,
                onSaveStudentProfile: onSaveStudentProfile,
                completedFillHex: completedFillHex,
                completedAccentHex: completedAccentHex,
                onStudentFilterChanged: onStudentFilterChanged,
                onBlockAction: onBlockAction,
                onSaveBlockTime: onSaveBlockTime,
                onSaveSessionSalary: onSaveSessionSalary,
                onUpdateTrialKind: onUpdateTrialKind,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthDayBlockList extends StatefulWidget {
  const _MonthDayBlockList({
    required this.day,
    required this.showSalary,
    required this.toneMap,
    required this.onStudentFilterChanged,
    this.institutions = const [],
    this.studentById,
    this.sessionById,
    this.onSaveStudentProfile,
    this.onBlockAction,
    this.onSaveBlockTime,
    this.onSaveSessionSalary,
    this.onUpdateTrialKind,
    this.completedFillHex,
    this.completedAccentHex,
  });

  final MonthAgendaDay day;
  final bool showSalary;
  final Map<String, StudentChipTone> toneMap;
  final List<SalaryInstitution> institutions;
  final TutoringClass? Function(String id)? studentById;
  final TutoringSession? Function(String id)? sessionById;
  final Future<void> Function(String classId, StudentProfileValues profile)?
      onSaveStudentProfile;
  final ValueChanged<String> onStudentFilterChanged;
  final void Function(AgendaBlock block, BlockAction action)? onBlockAction;
  final Future<void> Function(
      AgendaBlock block, String startIso, String endIso)? onSaveBlockTime;
  final Future<void> Function(AgendaBlock block, double amount)?
      onSaveSessionSalary;
  final Future<void> Function(AgendaBlock block, String trialKind)?
      onUpdateTrialKind;
  final String? completedFillHex;
  final String? completedAccentHex;

  @override
  State<_MonthDayBlockList> createState() => _MonthDayBlockListState();
}

class _MonthDayBlockListState extends State<_MonthDayBlockList> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _scroll,
      thumbVisibility: false,
      child: ListView(
        controller: _scroll,
        padding: EdgeInsets.zero,
        children: [
          for (final block in widget.day.blocks)
            _StudentChip(
              block: block,
              showSalary: widget.showSalary,
              tone: block.category == AgendaCategory.custom
                  ? StudentChipTone(
                      background: resolveCustomBlockColors(block).fill,
                      border: resolveCustomBlockColors(block).accent,
                      color: const Color(0xFF0F172A),
                    )
                  : resolveStudentChipTone(
                      classId: block.meta?.classId,
                      className: block.meta?.className,
                      title: block.title,
                      lessonType: block.meta?.lessonType,
                      completionStatus: block.meta?.completionStatus,
                      toneMap: widget.toneMap,
                      fillHex: block.meta?.blockFillColor,
                      accentHex: block.meta?.blockAccentColor,
                      completedFillHex: widget.completedFillHex,
                      completedAccentHex: widget.completedAccentHex,
                    ),
              onTap: () {
                final action = widget.onBlockAction;
                if (action != null) {
                  final box = context.findRenderObject() as RenderBox?;
                  Rect? anchor;
                  if (box != null && box.hasSize) {
                    anchor = box.localToGlobal(Offset.zero) & box.size;
                  }
                  showAgendaBlockSheet(
                    context: context,
                    block: block,
                    showSalary: widget.showSalary,
                    institutions: widget.institutions,
                    onBlockAction: action,
                    onSaveBlockTime: widget.onSaveBlockTime,
                    onSaveSessionSalary: widget.onSaveSessionSalary,
                    studentById: widget.studentById,
                    sessionById: widget.sessionById,
                    onSaveStudentProfile: widget.onSaveStudentProfile,
                    onUpdateTrialKind: widget.onUpdateTrialKind,
                    anchor: anchor,
                    onFilterStudent: () {
                      final classId = block.meta?.classId;
                      if (classId != null) {
                        widget.onStudentFilterChanged(classId);
                      }
                    },
                  );
                  return;
                }
                final classId = block.meta?.classId;
                if (classId != null) {
                  widget.onStudentFilterChanged(classId);
                }
              },
            ),
        ],
      ),
    );
  }
}

class _StudentChip extends StatelessWidget {
  const _StudentChip({
    required this.block,
    required this.showSalary,
    required this.tone,
    required this.onTap,
  });

  final AgendaBlock block;
  final bool showSalary;
  final StudentChipTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = block.meta?.className?.trim().isNotEmpty == true
        ? block.meta!.className!.trim()
        : block.title;
    final time =
        '${formatAgendaTime(block.start)}-${formatAgendaTime(block.end)}';
    final pay = showSalary ? blockSalaryLabel(block) : null;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Material(
        color: skinBlockFill(
          tone.background,
          AppearanceScope.resolvedOf(context),
        ),
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$name $time',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, color: tone.color),
                  ),
                ),
                if (pay != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    pay,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: tone.color,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
