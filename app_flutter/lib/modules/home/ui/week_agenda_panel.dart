import 'package:teacher_time_manager/core/result/user_error.dart';
import 'dart:async';
import 'package:teacher_time_manager/modules/home/ui/agenda_popover_layout.dart';
import 'package:teacher_time_manager/domain/services/agenda_edit_service.dart';
import 'package:teacher_time_manager/domain/services/agenda_shortcuts.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'package:teacher_time_manager/app/appearance_backdrop.dart';
import 'package:teacher_time_manager/app/appearance_scope.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/domain/models/appearance.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/agenda_day_stats.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/lesson_block_markers.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/student_block_colors.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';
import 'package:teacher_time_manager/domain/services/holiday_display.dart';
import 'package:teacher_time_manager/modules/home/ui/agenda_interaction.dart';
import 'package:teacher_time_manager/modules/home/ui/quick_card_style.dart';
import 'package:teacher_time_manager/modules/home/ui/schedule_dates_picker.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/student_profile_access.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/lesson_duration_field.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/student_profile_fields.dart';

class WeekAgendaPanel extends StatelessWidget {
  const WeekAgendaPanel({
    super.key,
    required this.agenda,
    this.shortcuts,
    this.onMoveBlock,
    this.onPasteBlocks,
    this.onShiftWeek,
    this.onUndo,
    this.onRedo,
    required this.showSalary,
    required this.studentFilterClassId,
    required this.studentOptions,
    required this.onBlockAction,
    required this.onBatchAction,
    this.institutions = const [],
    this.onSaveBlockTime,
    this.onSaveSessionSalary,
    this.onDayPicked,
    this.completedFillHex,
    this.completedAccentHex,
    this.showTrialStar = true,
    this.showLessonPrep = true,
    this.showHolidaySticker = true,
    this.prepDoneByKey = const {},
    this.onTogglePrep,
    this.studentById,
    this.sessionById,
    this.onSaveStudentProfile,
    this.clock = const SystemAppClock(),
    this.holidays = const {},
    this.onUpdateTrialKind,
    this.onDropCommonTemplate,
  });

  final WeekAgenda agenda;
  final AgendaShortcuts? shortcuts;
  final Future<void> Function(AgendaBlock, DateTime)? onMoveBlock;
  final Future<void> Function(List<AgendaBlock>, DateTime)? onPasteBlocks;
  final ValueChanged<int>? onShiftWeek;
  final Future<void> Function()? onUndo;
  final Future<void> Function()? onRedo;
  final bool showSalary;
  final String studentFilterClassId;
  final List<({String id, String name})> studentOptions;
  final List<SalaryInstitution> institutions;
  final Future<void> Function(AgendaBlock block, BlockAction action)
      onBlockAction;
  final Future<void> Function(List<AgendaBlock> blocks, BatchBlockAction action)
      onBatchAction;
  final Future<void> Function(
      AgendaBlock block, String startIso, String endIso)? onSaveBlockTime;
  final Future<void> Function(AgendaBlock block, double amount)?
      onSaveSessionSalary;
  final ValueChanged<String>? onDayPicked;
  final String? completedFillHex;
  final String? completedAccentHex;
  final bool showTrialStar;
  final bool showLessonPrep;
  final bool showHolidaySticker;
  final Map<String, bool> prepDoneByKey;
  final Future<void> Function(AgendaBlock block)? onTogglePrep;
  final TutoringClass? Function(String id)? studentById;
  final TutoringSession? Function(String id)? sessionById;
  final Future<void> Function(String classId, StudentProfileValues profile)?
      onSaveStudentProfile;
  final AppClock clock;
  final Map<String, HolidayInfo> holidays;
  final Future<void> Function(AgendaBlock block, String trialKind)?
      onUpdateTrialKind;
  final Future<void> Function(CommonTaskTemplate template, DateTime at)?
      onDropCommonTemplate;

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredAgenda();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (agenda.alignmentWarning != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text(
              agenda.alignmentWarning!,
              style: const TextStyle(color: Color(0xFF9A3412)),
            ),
          ),
        if (filtered.days.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(agenda.rangeLabel),
          )
        else
          Expanded(
            child: _WeekGrid(
              agenda: filtered,
              shortcuts: shortcuts,
              onMoveBlock: onMoveBlock,
              onPasteBlocks: onPasteBlocks,
              onShiftWeek: onShiftWeek,
              onUndo: onUndo,
              onRedo: onRedo,
              showSalary: showSalary,
              completedFillHex: completedFillHex,
              completedAccentHex: completedAccentHex,
              showTrialStar: showTrialStar,
              showLessonPrep: showLessonPrep,
              showHolidaySticker: showHolidaySticker,
              prepDoneByKey: prepDoneByKey,
              onTogglePrep: onTogglePrep,
              onBlockTap: (block, anchor) =>
                  _openBlockSheet(context, block, anchor: anchor),
              onBatchAction: onBatchAction,
              onDayPicked: onDayPicked,
              clock: clock,
              holidays: holidays,
              onDropCommonTemplate: onDropCommonTemplate,
            ),
          ),
      ],
    );
  }

  WeekAgenda _filteredAgenda() {
    if (studentFilterClassId.isEmpty) return agenda;
    var selectedName = '';
    for (final item in studentOptions) {
      if (item.id == studentFilterClassId) {
        selectedName = item.name;
        break;
      }
    }
    return WeekAgenda(
      weekIndex: agenda.weekIndex,
      teachingWeek: agenda.teachingWeek,
      weekStart: agenda.weekStart,
      weekEnd: agenda.weekEnd,
      rangeLabel: agenda.rangeLabel,
      gridStartHour: agenda.gridStartHour,
      gridEndHour: agenda.gridEndHour,
      alignmentWarning: agenda.alignmentWarning,
      days: [
        for (final day in agenda.days)
          WeekAgendaDay(
            date: day.date,
            label: day.label,
            dayOfWeek: day.dayOfWeek,
            expectedDayOfWeek: day.expectedDayOfWeek,
            weekdayMismatch: day.weekdayMismatch,
            blocks: day.blocks
                .where(
                  (block) => blockMatchesStudentFilter(
                    block: block,
                    filterClassId: studentFilterClassId,
                    selectedStudentName: selectedName,
                  ),
                )
                .toList(),
          ),
      ],
    );
  }

  Future<void> _openBlockSheet(
    BuildContext context,
    AgendaBlock block, {
    Rect? anchor,
  }) {
    return showAgendaBlockSheet(
      context: context,
      block: block,
      showSalary: showSalary,
      institutions: institutions,
      onBlockAction: onBlockAction,
      onSaveBlockTime: onSaveBlockTime,
      onSaveSessionSalary: onSaveSessionSalary,
      studentById: studentById,
      sessionById: sessionById,
      onSaveStudentProfile: onSaveStudentProfile,
      onUpdateTrialKind: onUpdateTrialKind,
      anchor: anchor,
    );
  }
}

Future<void> showAgendaBlockSheet({
  required BuildContext context,
  required AgendaBlock block,
  required void Function(AgendaBlock block, BlockAction action) onBlockAction,
  bool showSalary = true,
  List<SalaryInstitution> institutions = const [],
  Future<void> Function(AgendaBlock block, String startIso, String endIso)?
      onSaveBlockTime,
  Future<void> Function(AgendaBlock block, double amount)? onSaveSessionSalary,
  TutoringClass? Function(String id)? studentById,
  TutoringSession? Function(String id)? sessionById,
  Future<void> Function(String classId, StudentProfileValues profile)?
      onSaveStudentProfile,
  Future<void> Function(AgendaBlock block, String trialKind)? onUpdateTrialKind,
  VoidCallback? onFilterStudent,
  Rect? anchor,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.transparent,
    useSafeArea: false,
    builder: (context) => _AgendaBlockPopover(
      block: block,
      showSalary: showSalary,
      institutions: institutions,
      onBlockAction: onBlockAction,
      onSaveBlockTime: onSaveBlockTime,
      onSaveSessionSalary: onSaveSessionSalary,
      studentById: studentById,
      sessionById: sessionById,
      onSaveStudentProfile: onSaveStudentProfile,
      onUpdateTrialKind: onUpdateTrialKind,
      onFilterStudent: onFilterStudent,
      anchor: anchor,
    ),
  );
}

class _AgendaBlockPopover extends StatefulWidget {
  const _AgendaBlockPopover({
    required this.block,
    required this.onBlockAction,
    this.showSalary = true,
    this.institutions = const [],
    this.onSaveBlockTime,
    this.onSaveSessionSalary,
    this.studentById,
    this.sessionById,
    this.onSaveStudentProfile,
    this.onUpdateTrialKind,
    this.onFilterStudent,
    this.anchor,
  });

  final AgendaBlock block;
  final bool showSalary;
  final List<SalaryInstitution> institutions;
  final void Function(AgendaBlock block, BlockAction action) onBlockAction;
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
  final VoidCallback? onFilterStudent;
  final Rect? anchor;

  @override
  State<_AgendaBlockPopover> createState() => _AgendaBlockPopoverState();
}

class _AgendaBlockPopoverState extends State<_AgendaBlockPopover> {
  var _timeSaving = false;
  StudentProfileValues _profile = const StudentProfileValues();
  String? _profileClassId;
  var _profileDirty = false;
  var _profileSaving = false;
  late String _trialKind;
  var _trialKindSaving = false;
  late final TextEditingController _salary;
  var _salarySaving = false;
  String? _salaryError;

  AgendaBlock get block => widget.block;

  bool get _canEditSessionSalary {
    if (!widget.showSalary || widget.onSaveSessionSalary == null) return false;
    if (block.meta?.salarySettled == true) return false;
    if (block.category == AgendaCategory.custom) {
      return block.meta?.customTaskId != null;
    }
    if (block.category != AgendaCategory.tutoring) return false;
    final classId = block.meta?.classId;
    if (classId == null || classId.isEmpty) return false;
    return hasCustomHourlyRate(widget.studentById?.call(classId)?.customHourlyRate);
  }

  bool get _canEditTime =>
      canEditOccurrenceTime(block) && widget.onSaveBlockTime != null;

  bool get _canEditTrialKind =>
      block.meta?.lessonType == 'trial' &&
      block.meta?.sessionId != null &&
      widget.onUpdateTrialKind != null &&
      block.meta?.salarySettled != true;

  void _close() => Navigator.pop(context);

  @override
  void initState() {
    super.initState();
    _trialKind = normalizeTrialKind(block.meta?.trialKind);
    final amount = block.meta?.salaryAmount;
    _salary = TextEditingController(
      text: amount == null ? '' : amount.toStringAsFixed(2),
    );
    _loadProfile();
  }

  @override
  void dispose() {
    _salary.dispose();
    super.dispose();
  }

  Future<void> _saveSalary() async {
    final save = widget.onSaveSessionSalary;
    if (save == null || _salarySaving) return;
    final amount = double.tryParse(_salary.text.trim());
    if (amount == null || amount < 0) {
      setState(() => _salaryError = '请输入不小于 0 的金额');
      return;
    }
    setState(() {
      _salarySaving = true;
      _salaryError = null;
    });
    try {
      await save(block, amount);
      if (mounted) _close();
    } catch (error) {
      if (!mounted) return;
      setState(() => _salaryError = userErrorMessage(error));
    } finally {
      if (mounted) setState(() => _salarySaving = false);
    }
  }

  void _loadProfile() {
    final studentById = widget.studentById;
    final sessionById = widget.sessionById;
    if (studentById == null || sessionById == null) return;
    final classId = editableStudentClassIdForBlock(
      block: block,
      classById: studentById,
      sessionById: sessionById,
    );
    _profileClassId = classId;
    if (classId == null) {
      _profile = const StudentProfileValues();
      return;
    }
    _profile = StudentProfileValues.fromClass(studentById(classId));
  }

  Future<void> _saveProfile() async {
    final classId = _profileClassId;
    final save = widget.onSaveStudentProfile;
    if (classId == null || save == null || !_profileDirty) return;
    setState(() => _profileSaving = true);
    try {
      await save(classId, _profile);
      if (!mounted) return;
      setState(() {
        _profileDirty = false;
        _profileSaving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('学生资料已保存')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _profileSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userErrorMessage(error),
          ),
        ),
      );
    }
  }

  void _runAction(BlockAction action) {
    _close();
    widget.onBlockAction(block, action);
  }

  Future<void> _saveTime(String startIso, String endIso) async {
    final save = widget.onSaveBlockTime;
    if (save == null || _timeSaving) return;
    setState(() => _timeSaving = true);
    try {
      await save(block, startIso, endIso);
      if (mounted) _close();
    } catch (error) {
      if (!mounted) return;
      final message = userErrorMessage(error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _timeSaving = false);
    }
  }

  Future<void> _changeTrialKind(String kind) async {
    final update = widget.onUpdateTrialKind;
    if (update == null || _trialKindSaving || kind == _trialKind) return;
    setState(() {
      _trialKind = kind;
      _trialKindSaving = true;
    });
    try {
      await update(block, kind);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已改为${trialKindLabel(kind)}')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _trialKind = normalizeTrialKind(block.meta?.trialKind));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userErrorMessage(error),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _trialKindSaving = false);
    }
  }

  Color get _cardBg => const Color(0xFFFFFFFF);

  Color _chipBg(QuickPalette palette) =>
      Color.lerp(const Color(0xFFFFFFFF), palette.accent, 0.14)!;

  List<_AgendaActionSpec> _actionSpecs() {
    return [
      if (canMarkComplete(block))
        _AgendaActionSpec(
          label: '记课完成',
          icon: Icons.check_circle_outline,
          primary: true,
          onPressed: () => _runAction(BlockAction.complete),
        ),
      if (canMarkComplete(block) &&
          (block.meta?.lessonType == 'regular' ||
              block.meta?.noShowAnyType == true))
        _AgendaActionSpec(
          label: '鸽子课',
          icon: Icons.person_off_outlined,
          onPressed: () => _runAction(BlockAction.noShow),
        ),
      if (canCancelComplete(block))
        _AgendaActionSpec(
          label: '取消记课',
          icon: Icons.undo,
          onPressed: () => _runAction(BlockAction.cancelComplete),
        ),
      if (canConvertTrial(block))
        _AgendaActionSpec(
          label: '转化为学生',
          icon: Icons.person_add_alt_1_outlined,
          primary: true,
          onPressed: () => _runAction(BlockAction.convertTrial),
        ),
      if (canCancelTrialConversion(block))
        _AgendaActionSpec(
          label: '取消转化',
          icon: Icons.undo,
          onPressed: () => _runAction(BlockAction.cancelTrialConversion),
        ),
      if (canWriteFeedback(block))
        _AgendaActionSpec(
          label: '撰写反馈',
          icon: Icons.rate_review_outlined,
          onPressed: () => _runAction(BlockAction.feedback),
        ),
      if (canMarkCustomComplete(block))
        _AgendaActionSpec(
          label: '完成任务',
          icon: Icons.check_circle_outline,
          primary: true,
          onPressed: () => _runAction(BlockAction.complete),
        ),
      if (canCancelCustomComplete(block))
        _AgendaActionSpec(
          label: '取消完成',
          icon: Icons.undo,
          onPressed: () => _runAction(BlockAction.cancelComplete),
        ),
      if (canDeleteCustomTask(block))
        _AgendaActionSpec(
          label: '删除任务',
          icon: Icons.delete_outline,
          danger: true,
          onPressed: () => _runAction(BlockAction.deleteCustom),
        ),
      if (canDeleteLesson(block))
        _AgendaActionSpec(
          label: '删除本节课',
          icon: Icons.delete_outline,
          danger: true,
          onPressed: () => _runAction(BlockAction.deleteLesson),
        ),
      if (canEditBlockColor(block))
        _AgendaActionSpec(
          label: '编辑颜色',
          icon: Icons.palette_outlined,
          onPressed: () => _runAction(BlockAction.editColor),
        ),
      if (widget.onFilterStudent != null &&
          (block.meta?.classId?.trim().isNotEmpty ?? false))
        _AgendaActionSpec(
          label: '只看该学生',
          icon: Icons.filter_alt_outlined,
          onPressed: () {
            _close();
            widget.onFilterStudent!();
          },
        ),
      _AgendaActionSpec(
        label: '关闭',
        icon: Icons.close,
        onPressed: _close,
      ),
    ];
  }

  List<Widget> _actionButtons() => [
        for (final item in _actionSpecs())
          _AgendaMiniButton(
            label: item.label,
            icon: item.icon,
            primary: item.primary,
            danger: item.danger,
            onPressed: item.onPressed,
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    final hasProfileEditor =
        _profileClassId != null && widget.onSaveStudentProfile != null;
    final isUnconvertedTrial =
        block.meta?.lessonType == 'trial' && block.meta?.trialConverted != true;
    // 比原先 280 略紧，避免放大。
    final maxWidth = hasProfileEditor || isUnconvertedTrial || _canEditTime
        ? 268.0
        : 200.0;
    final screen = MediaQuery.sizeOf(context);
    final badge = blockBadge(block);
    final border = block.meta?.lessonType == 'trial'
        ? const Color(0xFFEA580C)
        : const Color(0xFFD1D5DB);
    final content = Material(
      key: const ValueKey('agenda-block-popover'),
      color: _cardBg,
      elevation: 3,
      shadowColor: const Color(0x220F172A),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: screen.height * 0.72,
        ),
        child: ColoredBox(
          color: _cardBg,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (badge != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: _chipBg(palette),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.schedule, size: 11, color: palette.accent),
                        const SizedBox(width: 3),
                        Text(
                          badge,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: palette.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                // 效果图：姓名与年级/时段同一行。
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(Icons.person_outline, size: 14, color: palette.accent),
                    const SizedBox(width: 3),
                    Flexible(
                      flex: 5,
                      child: Text(
                        block.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(Icons.school_outlined, size: 13, color: palette.accent),
                    const SizedBox(width: 3),
                    Flexible(
                      flex: 4,
                      child: Text(
                        blockDetailLine(block),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.2,
                          color: palette.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_canEditSessionSalary) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _salary,
                          enabled: !_salarySaving,
                          style: const TextStyle(fontSize: 12),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9.]'),
                            ),
                          ],
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: block.category == AgendaCategory.custom
                                ? '任务薪资'
                                : '本节薪资',
                            prefixText: '¥',
                            border: const OutlineInputBorder(),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                          ),
                          onSubmitted: (_) => _saveSalary(),
                        ),
                      ),
                      const SizedBox(width: 6),
                      TextButton(
                        onPressed: _salarySaving ? null : _saveSalary,
                        child: Text(_salarySaving ? '保存中' : '保存'),
                      ),
                    ],
                  ),
                  if (_salaryError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        _salaryError!,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFFB91C1C),
                        ),
                      ),
                    ),
                ] else if (widget.showSalary &&
                    blockSalaryLabel(block) != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    blockSalaryLabel(block)!,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ],
                if (_canEditTrialKind) ...[
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: WidgetStateProperty.all(
                        const TextStyle(
                            fontSize: 10, fontWeight: FontWeight.w600),
                      ),
                    ),
                    segments: const [
                      ButtonSegment(value: trialKindNewSign, label: Text('新签')),
                      ButtonSegment(value: trialKindExpand, label: Text('扩科')),
                    ],
                    selected: {_trialKind},
                    onSelectionChanged: _trialKindSaving
                        ? null
                        : (value) => _changeTrialKind(value.first),
                  ),
                ],
                if (schoolPlaceLine(block) != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    schoolPlaceLine(block)!,
                    style: TextStyle(fontSize: 10, color: palette.muted),
                  ),
                ],
                if (hasProfileEditor) ...[
                  const SizedBox(height: 7),
                  const Divider(height: 1, thickness: 1, color: Color(0xFFE5E7EB)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.menu_book_outlined,
                          size: 13, color: palette.accent),
                      const SizedBox(width: 3),
                      const Text(
                        '学生资料',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const Spacer(),
                      _ProfileSaveChip(
                        dirty: _profileDirty,
                        saving: _profileSaving,
                        chipBg: _chipBg(palette),
                        onSave: _saveProfile,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  StudentProfileFields(
                    value: _profile,
                    compact: true,
                    onChanged: (value) => setState(() {
                      _profile = value;
                      _profileDirty = true;
                    }),
                  ),
                ] else if (isUnconvertedTrial) ...[
                  const SizedBox(height: 6),
                  Text(
                    '教材/学生情况/进度请在「转化为学生」时填写',
                    style: TextStyle(fontSize: 10, color: palette.muted),
                  ),
                ],
                if (_canEditTime)
                  _InlineTimeEditForm(
                    block: block,
                    durationPresets: presetsForInstitutionId(
                      block.meta?.institutionId,
                      widget.institutions,
                    ),
                    saving: _timeSaving,
                    onCancel: _close,
                    onSave: _saveTime,
                    extraButtons: _actionButtons(),
                  )
                else ...[
                  const SizedBox(height: 7),
                  const Divider(height: 1, thickness: 1, color: Color(0xFFE5E7EB)),
                  const SizedBox(height: 6),
                  _AgendaActionGrid(children: _actionButtons()),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _close,
          ),
        ),
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: AgendaPopoverLayout(
              anchor: widget.anchor,
              preferredWidth: maxWidth,
              insets: MediaQuery.of(context).viewInsets +
                  MediaQuery.of(context).padding,
            ),
            child: content,
          ),
        ),
      ],
    );
  }
}

class _AgendaActionSpec {
  const _AgendaActionSpec({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;
  final bool danger;
}

class _ProfileSaveChip extends StatelessWidget {
  const _ProfileSaveChip({
    required this.dirty,
    required this.saving,
    required this.chipBg,
    required this.onSave,
  });

  final bool dirty;
  final bool saving;
  final Color chipBg;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    if (!dirty && !saving) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: chipBg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check, size: 11, color: palette.accent),
            const SizedBox(width: 2),
            Text(
              '资料已保存',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: palette.accent,
              ),
            ),
          ],
        ),
      );
    }
    return _AgendaMiniButton(
      label: saving ? '保存中…' : '保存资料',
      icon: Icons.save_outlined,
      primary: true,
      onPressed: saving ? null : onSave,
    );
  }
}

class _AgendaActionGrid extends StatelessWidget {
  const _AgendaActionGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        const columns = 3;
        const gap = 4.0;
        final itemWidth = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}

class _AgendaMiniButton extends StatelessWidget {
  const _AgendaMiniButton({
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.danger = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool primary;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    final fg = primary
        ? palette.onAccent
        : danger
            ? const Color(0xFFB91C1C)
            : const Color(0xFF0F172A);
    final bg = primary ? palette.accent : const Color(0xFFFFFFFF);
    final border = danger
        ? const Color(0xFFFCA5A5)
        : primary
            ? palette.accent
            : const Color(0xFFD1D5DB);
    return TextButton(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        visualDensity: VisualDensity.compact,
        backgroundColor: bg,
        foregroundColor: fg,
        disabledForegroundColor: const Color(0xFF94A3B8),
        side: BorderSide(color: border),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.max,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12),
            const SizedBox(width: 2),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineTimeEditForm extends StatefulWidget {
  const _InlineTimeEditForm({
    required this.block,
    required this.durationPresets,
    required this.saving,
    required this.onCancel,
    required this.onSave,
    this.extraButtons = const [],
  });

  final AgendaBlock block;
  final List<int> durationPresets;
  final bool saving;
  final VoidCallback onCancel;
  final Future<void> Function(String startIso, String endIso) onSave;
  final List<Widget> extraButtons;

  @override
  State<_InlineTimeEditForm> createState() => _InlineTimeEditFormState();
}

class _InlineTimeEditFormState extends State<_InlineTimeEditForm> {
  late String _startDate;
  late String _startTime;
  late int _durationMinutes;

  @override
  void initState() {
    super.initState();
    final start =
        DateTime.tryParse(widget.block.start)?.toLocal() ?? DateTime.now();
    final end = DateTime.tryParse(widget.block.end)?.toLocal() ??
        start.add(const Duration(hours: 1));
    _startDate = toLocalDateString(start);
    _startTime = formatHm(start);
    final minutes = end.difference(start).inMinutes;
    _durationMinutes = minutes > 0 ? minutes : 60;
  }

  DateTime? _startDateTime() {
    try {
      final day = parseDateOnly(_startDate);
      final parts = _startTime.split(':').map(int.parse).toList();
      if (parts.length < 2) return null;
      return DateTime(day.year, day.month, day.day, parts[0], parts[1]);
    } catch (_) {
      return null;
    }
  }

  DateTime? _endDateTime() {
    final start = _startDateTime();
    if (start == null) return null;
    if (_durationMinutes <= 0) return null;
    return start.add(Duration(minutes: _durationMinutes));
  }

  Future<void> _submit() async {
    final startError = dateOnlyError(_startDate) ?? hhmmError(_startTime);
    if (startError != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(startError)));
      return;
    }
    final startDate = _startDateTime();
    final endDate = _endDateTime();
    if (startDate == null || endDate == null || !endDate.isAfter(startDate)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('结束时间须晚于开始时间')),
      );
      return;
    }
    await widget.onSave(
      startDate.toUtc().toIso8601String(),
      endDate.toUtc().toIso8601String(),
    );
  }

  Widget _inlineRow({
    required IconData icon,
    required String label,
    required Widget child,
    required Color accent,
  }) {
    // 与 compact 输入框字号一致；固定宽按「开始日期」四字对齐。
    const labelStyle = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      height: 1.2,
      color: Color(0xFF0F172A),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 14, color: accent),
        const SizedBox(width: 4),
        SizedBox(
          width: 56,
          child: Text(label, style: labelStyle),
        ),
        const SizedBox(width: 4),
        Expanded(child: child),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    final end = _endDateTime();
    final endLabel =
        end == null ? '—' : '${toLocalDateString(end)} ${formatHm(end)}';
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): _submitIfIdle,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): _submitIfIdle,
      },
      child: Padding(
        padding: const EdgeInsets.only(top: 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(height: 1, thickness: 1, color: Color(0xFFE5E7EB)),
            const SizedBox(height: 6),
            _inlineRow(
              icon: Icons.event_outlined,
              label: '开始日期',
              accent: palette.accent,
              child: AppDateField(
                label: '',
                value: _startDate,
                compact: true,
                onChanged: (value) => setState(() => _startDate = value),
                onSubmitted: _submitIfIdle,
              ),
            ),
            const SizedBox(height: 5),
            _inlineRow(
              icon: Icons.schedule,
              label: '开始时间',
              accent: palette.accent,
              child: AppTimeField(
                label: '',
                value: _startTime,
                compact: true,
                onChanged: (value) => setState(() => _startTime = value),
                onSubmitted: _submitIfIdle,
              ),
            ),
            const SizedBox(height: 5),
            _inlineRow(
              icon: Icons.hourglass_bottom_outlined,
              label: '课长',
              accent: palette.accent,
              child: LessonDurationField(
                presets: widget.durationPresets,
                valueMinutes: _durationMinutes,
                compact: true,
                showLabel: false,
                onChanged: widget.saving
                    ? (_) {}
                    : (value) => setState(() => _durationMinutes = value),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '结束 $endLabel',
              style: TextStyle(fontSize: 10, color: palette.muted),
            ),
            const SizedBox(height: 6),
            _AgendaActionGrid(
              children: [
                _AgendaMiniButton(
                  label: widget.saving ? '保存中…' : '保存时间',
                  icon: Icons.event_available_outlined,
                  primary: true,
                  onPressed: widget.saving ? null : _submit,
                ),
                ...widget.extraButtons,
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _submitIfIdle() {
    if (!widget.saving) {
      unawaited(_submit());
    }
  }
}

enum BlockAction {
  complete,
  noShow,
  cancelComplete,
  feedback,
  editTime,
  deleteCustom,
  deleteLesson,
  editColor,
  convertTrial,
  cancelTrialConversion,
}

enum BatchBlockAction {
  complete,
  cancelComplete,
  deleteLesson,
}

class _WeekGrid extends StatefulWidget {
  const _WeekGrid({
    required this.agenda,
    this.shortcuts,
    this.onMoveBlock,
    this.onPasteBlocks,
    this.onShiftWeek,
    this.onUndo,
    this.onRedo,
    required this.showSalary,
    required this.onBlockTap,
    required this.onBatchAction,
    required this.clock,
    this.onDayPicked,
    this.completedFillHex,
    this.completedAccentHex,
    this.showTrialStar = true,
    this.showLessonPrep = true,
    this.showHolidaySticker = true,
    this.prepDoneByKey = const {},
    this.onTogglePrep,
    this.holidays = const {},
    this.onDropCommonTemplate,
  });

  final WeekAgenda agenda;
  final AgendaShortcuts? shortcuts;
  final Future<void> Function(AgendaBlock, DateTime)? onMoveBlock;
  final Future<void> Function(List<AgendaBlock>, DateTime)? onPasteBlocks;
  final ValueChanged<int>? onShiftWeek;
  final Future<void> Function()? onUndo;
  final Future<void> Function()? onRedo;
  final bool showSalary;
  final void Function(AgendaBlock block, Rect? anchor) onBlockTap;
  final Future<void> Function(List<AgendaBlock> blocks, BatchBlockAction action)
      onBatchAction;
  final ValueChanged<String>? onDayPicked;
  final String? completedFillHex;
  final String? completedAccentHex;
  final bool showTrialStar;
  final bool showLessonPrep;
  final bool showHolidaySticker;
  final Map<String, bool> prepDoneByKey;
  final Future<void> Function(AgendaBlock block)? onTogglePrep;
  final AppClock clock;
  final Map<String, HolidayInfo> holidays;
  final Future<void> Function(CommonTaskTemplate template, DateTime at)?
      onDropCommonTemplate;

  @override
  State<_WeekGrid> createState() => _WeekGridState();
}

class _WeekGridState extends State<_WeekGrid> {
  late final AgendaInterruptObserver _interrupt;

  @override
  void initState() {
    super.initState();
    _interrupt = AgendaInterruptObserver(_abortTransientInteraction);
    WidgetsBinding.instance.addObserver(_interrupt);
    HardwareKeyboard.instance.addHandler(_globalKeyEvent);
  }

  bool _globalKeyEvent(KeyEvent event) {
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    return _keyEvent(_keyboardFocus, event) == KeyEventResult.handled;
  }

  final _gridKey = GlobalKey();
  final _viewportKey = GlobalKey();
  final _keyboardFocus = FocusNode(debugLabel: '课表快捷键');
  AgendaBlock? _pointerBlock;
  AgendaBlock? _movingBlock;
  DateTime? _moveTarget;
  CommonTaskTemplate? _commonDropTemplate;
  DateTime? _commonDropAt;
  DateTime? _pasteTarget;
  Offset? _lastGlobal;
  double _grabMinutes = 0;
  Timer? _edgeTimer;
  Timer? _verticalTimer;
  int _edgeDirection = 0;
  bool _savingMove = false;
  List<AgendaBlock> _clipboard = const [];

  DateTime? _timeAt(Offset global, {double grabMinutes = 0, int duration = 0}) {
    final box = _gridKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || widget.agenda.days.isEmpty) return null;
    final local = box.globalToLocal(global);
    final dayWidth = (box.size.width - 52) / widget.agenda.days.length;
    if (dayWidth <= 0) return null;
    final day = ((local.dx - 52) / dayWidth)
        .floor()
        .clamp(0, widget.agenda.days.length - 1);
    final date = parseDateOnly(widget.agenda.days[day].date);
    final minutes = (widget.agenda.gridStartHour * 60 +
        local.dy /
            box.size.height *
            (widget.agenda.gridEndHour - widget.agenda.gridStartHour) *
            60 -
        grabMinutes);
    final snapped =
        ((minutes / 5).round() * 5).clamp(0, math.max(0, 24 * 60 - duration));
    return date.add(Duration(minutes: snapped.toInt()));
  }

  void _stopMove() {
    _edgeTimer?.cancel();
    _edgeTimer = null;
    _verticalTimer?.cancel();
    _verticalTimer = null;
    _edgeDirection = 0;
    _movingBlock = null;
    _moveTarget = null;
    _lastGlobal = null;
  }

  void _beginMove(LongPressStartDetails details) {
    if (_ctrlPressed ||
        _altPressed ||
        _savingMove ||
        widget.onMoveBlock == null) return;
    final block = _pointerBlock;
    if (block == null) return;
    if (!canDragAgendaBlock(block)) {
      _notice('已记课和鸽子课不能拖动，请先按记课规则取消');
      return;
    }
    final raw = _timeAt(details.globalPosition);
    if (raw == null) return;
    final start = DateTime.parse(block.start).toLocal();
    _grabMinutes = raw.difference(start).inMinutes.toDouble();
    _suppressNextClearTap = true;
    setState(() {
      _movingBlock = block;
      _moveTarget = start;
    });
    _updateMove(details.globalPosition);
    _verticalTimer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (_movingBlock == null ||
          _lastGlobal == null ||
          !_scrollController.hasClients) return;
      final box = _viewportKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final local = box.globalToLocal(_lastGlobal!);
      final delta = local.dy < 30
          ? -12.0
          : local.dy > box.size.height - 30
              ? 12.0
              : 0.0;
      if (delta == 0) return;
      final position = _scrollController.position;
      _scrollController.jumpTo((position.pixels + delta)
          .clamp(position.minScrollExtent, position.maxScrollExtent));
      _updateMove(_lastGlobal!);
    });
  }

  void _updateMove(Offset global) {
    final block = _movingBlock;
    if (block == null) return;
    _lastGlobal = global;
    final duration = DateTime.parse(block.end)
        .difference(DateTime.parse(block.start))
        .inMinutes;
    final target =
        _timeAt(global, grabMinutes: _grabMinutes, duration: duration);
    final box = _gridKey.currentContext?.findRenderObject() as RenderBox?;
    final local = box?.globalToLocal(global);
    final edge = local == null
        ? 0
        : local.dx < 52
            ? -1
            : local.dx > box!.size.width
                ? 1
                : 0;
    if (edge != _edgeDirection) {
      _edgeDirection = edge;
      _edgeTimer?.cancel();
      _edgeTimer = null;
      if (edge != 0 && widget.onShiftWeek != null) {
        _edgeTimer = Timer.periodic(const Duration(milliseconds: 900), (_) {
          if (_movingBlock != null && !_savingMove) widget.onShiftWeek!(edge);
        });
      }
    }
    if (mounted) setState(() => _moveTarget = target);
  }

  Future<void> _finishMove() async {
    final block = _movingBlock;
    final target = _moveTarget;
    setState(_stopMove);
    if (block == null || target == null || widget.onMoveBlock == null) return;
    if (target.isAtSameMomentAs(DateTime.parse(block.start))) return;
    _savingMove = true;
    try {
      await widget.onMoveBlock!(block, target);
    } catch (e) {
      if (mounted) _notice(userErrorMessage(e));
    } finally {
      _savingMove = false;
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void _setCommonDropPreview(CommonTaskTemplate? template, DateTime? at) {
    if (!mounted) return;
    if (_commonDropTemplate?.id == template?.id && _commonDropAt == at) return;
    setState(() {
      _commonDropTemplate = template;
      _commonDropAt = at;
    });
  }

  Color _templateColor(String raw) {
    final hex = raw.replaceFirst('#', '');
    final value = int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16);
    return Color(value ?? 0xFF22C55E);
  }

  Widget _commonDropGhost(double width, double height) {
    final template = _commonDropTemplate;
    final target = _commonDropAt;
    if (template == null || target == null || widget.agenda.days.isEmpty) {
      return const SizedBox.shrink();
    }
    final index = widget.agenda.days
        .indexWhere((day) => day.date == toLocalDateString(target));
    if (index < 0) return const SizedBox.shrink();
    final dayWidth = (width - 52) / widget.agenda.days.length;
    if (dayWidth <= 0) return const SizedBox.shrink();
    final gridMinutes =
        (widget.agenda.gridEndHour - widget.agenda.gridStartHour) * 60;
    if (gridMinutes <= 0) return const SizedBox.shrink();
    final minutes =
        target.hour * 60 + target.minute - widget.agenda.gridStartHour * 60;
    final duration = template.durationMinutes;
    final end = target.add(Duration(minutes: duration));
    final endLabel = end.day != target.day && end.hour == 0 && end.minute == 0
        ? '24:00'
        : formatHm(end);
    final color = _templateColor(template.color);
    return Positioned(
      left: 54 + dayWidth * index,
      top: height * minutes / gridMinutes,
      width: math.max(1, dayWidth - 4),
      height: math.max(28, height * duration / gridMinutes),
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.22),
            border: Border.all(color: color, width: 2),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(2),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Text(
                    '${formatHm(target)}–$endLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
                child: Text(
                  template.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _moveGhost(double width, double height) {
    final block = _movingBlock!;
    final target = _moveTarget!;
    final index = widget.agenda.days
        .indexWhere((d) => d.date == toLocalDateString(target));
    if (index < 0) return const SizedBox.shrink();
    final dayWidth = (width - 52) / widget.agenda.days.length;
    final gridMinutes =
        (widget.agenda.gridEndHour - widget.agenda.gridStartHour) * 60;
    final minutes =
        target.hour * 60 + target.minute - widget.agenda.gridStartHour * 60;
    final duration = DateTime.parse(block.end)
        .difference(DateTime.parse(block.start))
        .inMinutes;
    return Positioned(
        left: 54 + dayWidth * index,
        top: height * minutes / gridMinutes,
        width: math.max(1, dayWidth - 4),
        height: math.max(24, height * duration / gridMinutes),
        child: IgnorePointer(
            child: Container(
                key: const ValueKey('agenda-drag-preview'),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                    color: const Color(0xCCDBEAFE),
                    border:
                        Border.all(color: const Color(0xFF2563EB), width: 2),
                    borderRadius: BorderRadius.circular(4)),
                child: Text('${block.title}\n${formatHm(target)}',
                    maxLines: 2,
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFF1E40AF))))));
  }

  void _selectCategory(String action) {
    final all = widget.agenda.days.expand((day) => day.blocks);
    setState(() {
      _committedSelectionKeys.clear();
      for (final block in all) {
        if (action == 'selectTutoring' &&
            block.category != AgendaCategory.tutoring) continue;
        if (action == 'selectOther' &&
            block.category == AgendaCategory.tutoring) continue;
        if (action == 'selectSchool' && block.category != AgendaCategory.school)
          continue;
        _committedSelectionKeys.add(_blockSelectionKey(block));
      }
    });
  }

  KeyEventResult _keyEvent(FocusNode node, KeyEvent event) {
    final focusedContext = FocusManager.instance.primaryFocus?.context;
    if (focusedContext?.widget is EditableText ||
        focusedContext?.findAncestorWidgetOfExactType<EditableText>() != null)
      return KeyEventResult.ignored;
    final action = (widget.shortcuts ?? AgendaShortcuts()).actionFor(event);
    if (action == null) return KeyEventResult.ignored;
    if (action.startsWith('select')) {
      _selectCategory(action);
    } else if (action == 'clear') {
      setState(() {
        _stopMove();
        _committedSelectionKeys.clear();
        _cancelSelection();
      });
    } else if (action == 'copy') {
      final selected = _selectedBlocks(_committedSelectionKeys);
      if (selected.isEmpty) {
        _notice('请先选中任务，再复制');
      } else {
        setState(() => _clipboard = [...selected]);
        _notice('已复制 ${selected.length} 个任务，点击目标空白时间格或日期后粘贴');
      }
    } else if (action == 'paste') {
      unawaited(_paste());
    } else if (action == 'previousWeek') {
      widget.onShiftWeek?.call(-1);
    } else if (action == 'nextWeek') {
      widget.onShiftWeek?.call(1);
    } else if (action == 'undo') {
      widget.onUndo?.call();
    } else if (action == 'redo') {
      widget.onRedo?.call();
    }
    return KeyEventResult.handled;
  }

  Future<void> _paste() async {
    if (_savingMove) return;
    if (_clipboard.isEmpty) {
      _notice('请先复制任务');
      return;
    }
    if (_pasteTarget == null) {
      _notice('请先点击目标日期或空白时间格');
      return;
    }
    if (widget.onPasteBlocks == null) return;
    _savingMove = true;
    try {
      await widget.onPasteBlocks!(_clipboard, _pasteTarget!);
      if (mounted) _notice('已粘贴 ${_clipboard.length} 个任务');
    } catch (e) {
      if (mounted) _notice(userErrorMessage(e));
    } finally {
      _savingMove = false;
    }
  }

  void _pickPasteDate(String date) {
    final earliest = _clipboard.isEmpty
        ? null
        : (_clipboard.map((b) => DateTime.parse(b.start).toLocal()).toList()
              ..sort())
            .first;
    final picked = parseDateOnly(date);
    setState(() => _pasteTarget = picked.add(Duration(
        hours: earliest?.hour ?? widget.agenda.gridStartHour,
        minutes: earliest?.minute ?? 0)));
    _keyboardFocus.requestFocus();
    widget.onDayPicked?.call(date);
  }

  @override
  void didUpdateWidget(covariant _WeekGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.agenda.weekStart != widget.agenda.weekStart) {
      _committedSelectionKeys.clear();
      _pasteTarget = null;
      if (_movingBlock != null && _lastGlobal != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _lastGlobal != null) _updateMove(_lastGlobal!);
        });
      }
    }
  }

  Rect? _selectionRect;
  Offset? _dragStart;
  var _dragging = false;
  var _runningBatch = false;
  var _suppressNextClearTap = false;
  var _selectNonTutoring = false;
  final Set<String> _committedSelectionKeys = {};
  final _scrollController = ScrollController();

  Set<String> _keysFromRect(
    Rect? rect,
    double totalWidth,
    double gridHeight,
    int gridMinutes,
  ) {
    if (rect == null || widget.agenda.days.isEmpty) return const <String>{};
    final dayWidth = ((totalWidth - 52) / widget.agenda.days.length)
        .clamp(1, double.infinity);
    final selected = <String>{};
    final top = rect.top.clamp(0, gridHeight);
    final bottom = rect.bottom.clamp(0, gridHeight);
    if (bottom <= top) return selected;
    final startMinute = (top / gridHeight * gridMinutes).floor();
    final endMinute = (bottom / gridHeight * gridMinutes).ceil();
    for (var i = 0; i < widget.agenda.days.length; i++) {
      final dayLeft = 52 + i * dayWidth;
      final dayRight = dayLeft + dayWidth;
      if (rect.right <= dayLeft || rect.left >= dayRight) continue;
      for (final block in widget.agenda.days[i].blocks) {
        if ((block.category != AgendaCategory.tutoring) != _selectNonTutoring)
          continue;
        final blockStart = minutesFromGridStart(
          block.start,
          widget.agenda.gridStartHour,
        ).clamp(0, gridMinutes);
        final blockEnd = minutesFromGridStart(
          block.end,
          widget.agenda.gridStartHour,
        ).clamp(0, gridMinutes);
        if (blockEnd <= startMinute || blockStart >= endMinute) continue;
        selected.add(_blockSelectionKey(block));
      }
    }
    return selected;
  }

  List<AgendaBlock> _selectedBlocks(
    Set<String> selectedKeys,
  ) {
    if (selectedKeys.isEmpty) return const <AgendaBlock>[];
    final blocks = <AgendaBlock>[];
    for (final day in widget.agenda.days) {
      for (final block in day.blocks) {
        if (selectedKeys.contains(_blockSelectionKey(block))) {
          blocks.add(block);
        }
      }
    }
    return blocks;
  }

  bool get _ctrlPressed => sampleAgendaPointerModifiers().control;

  bool get _altPressed => sampleAgendaPointerModifiers().alt;

  void _startSelection(PointerDownEvent event) {
    _keyboardFocus.requestFocus();
    if (_movingBlock == null) {
      final target = _timeAt(event.position);
      if (target != null) setState(() => _pasteTarget = target);
    }
    if (!_ctrlPressed && !_altPressed) return;
    _selectNonTutoring = _altPressed;
    _suppressNextClearTap = true;
    setState(() {
      _dragging = true;
      _dragStart = event.localPosition;
      _selectionRect =
          Rect.fromPoints(event.localPosition, event.localPosition);
    });
  }

  void _updateSelection(PointerMoveEvent event) {
    if (!_dragging || _dragStart == null) return;
    setState(() {
      _selectionRect = Rect.fromPoints(_dragStart!, event.localPosition);
    });
  }

  void _finishSelection(
    PointerUpEvent event, {
    required double totalWidth,
    required double gridHeight,
    required int gridMinutes,
  }) {
    _pointerBlock = null;
    if (!_dragging) return;
    final start = _dragStart;
    final rect = _selectionRect;
    final moved = start != null && (event.localPosition - start).distance >= 4;
    setState(() {
      _dragging = false;
      _dragStart = null;
      _selectionRect = null;
      if (moved && rect != null) {
        _committedSelectionKeys.addAll(
          _keysFromRect(rect, totalWidth, gridHeight, gridMinutes),
        );
      } else if (start != null) {
        final hits = _keysFromRect(
          Rect.fromCenter(center: event.localPosition, width: 6, height: 6),
          totalWidth,
          gridHeight,
          gridMinutes,
        );
        if (hits.isNotEmpty) {
          _committedSelectionKeys.addAll(hits);
        }
      }
    });
  }

  void _cancelSelection() {
    if (!_dragging && _selectionRect == null) return;
    setState(() {
      _dragging = false;
      _dragStart = null;
      _selectionRect = null;
    });
  }

  void _abortTransientInteraction() {
    final active = _dragging ||
        _movingBlock != null ||
        _selectionRect != null ||
        _commonDropTemplate != null ||
        _edgeTimer != null ||
        _verticalTimer != null;
    if (!active) return;
    // 被打断的这次抬起不要顺手清掉已经选好的课程。
    _suppressNextClearTap = true;
    if (!mounted) {
      _stopMove();
      _dragging = false;
      _dragStart = null;
      _selectionRect = null;
      _commonDropTemplate = null;
      _commonDropAt = null;
      return;
    }
    setState(() {
      _stopMove();
      _dragging = false;
      _dragStart = null;
      _selectionRect = null;
      _commonDropTemplate = null;
      _commonDropAt = null;
    });
  }

  void _clearSelectionOnBlankTap() {
    if (_suppressNextClearTap) {
      _suppressNextClearTap = false;
      return;
    }
    if (_committedSelectionKeys.isEmpty || _runningBatch) return;
    setState(_committedSelectionKeys.clear);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_interrupt);
    HardwareKeyboard.instance.removeHandler(_globalKeyEvent);
    _stopMove();
    _keyboardFocus.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _runBatchAction(
    List<AgendaBlock> blocks,
    BatchBlockAction action,
  ) async {
    if (_runningBatch || blocks.isEmpty) return;
    setState(() => _runningBatch = true);
    try {
      await widget.onBatchAction(blocks, action);
      if (!mounted) return;
      setState(_committedSelectionKeys.clear);
    } catch (error) {
      if (!mounted) return;
      final message = userErrorMessage(error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _runningBatch = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gridHours =
        (widget.agenda.gridEndHour - widget.agenda.gridStartHour).clamp(1, 48);
    final headerScale = agendaFontScale(kAgendaDesignHourHeight);
    final titleSize = 12 * headerScale;
    final detailSize = 11 * headerScale;
    const muted = Color(0xFF64748B);
    return DragTarget<CommonTaskTemplate>(
      onWillAcceptWithDetails: (_) => widget.onDropCommonTemplate != null,
      onMove: (details) {
        final at = _timeAt(
          details.offset,
          duration: details.data.durationMinutes,
        );
        _setCommonDropPreview(at == null ? null : details.data, at);
      },
      onLeave: (_) => _setCommonDropPreview(null, null),
      onAcceptWithDetails: (details) {
        final at = _timeAt(
          details.offset,
          duration: details.data.durationMinutes,
        );
        _setCommonDropPreview(null, null);
        if (at == null || widget.onDropCommonTemplate == null) return;
        unawaited(widget.onDropCommonTemplate!(details.data, at));
      },
      builder: (context, candidate, rejected) {
        return DecoratedBox(
          decoration: BoxDecoration(
            border: candidate.isNotEmpty
                ? Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.55),
                    width: 2,
                  )
                : null,
          ),
          child: Focus(
        autofocus: true,
        focusNode: _keyboardFocus,
        child: MouseRegion(
            cursor: _movingBlock == null
                ? MouseCursor.defer
                : SystemMouseCursors.grabbing,
            child: Column(
              children: [
                Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    child: Text(
                        _moveTarget != null
                            ? '${_movingBlock!.title} → ${toLocalDateString(_moveTarget!)} ${formatHm(_moveTarget!)} · 松开确认，Esc 取消'
                            : '已选 ${_committedSelectionKeys.length} 个 · 已复制 ${_clipboard.length} 个${_pasteTarget == null ? "" : " · 粘贴位置 ${toLocalDateString(_pasteTarget!)} ${formatHm(_pasteTarget!)}"}',
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFF2563EB)))),
                Row(
                  children: [
                    const SizedBox(width: 52),
                    for (final day in widget.agenda.days)
                      Expanded(
                        child: Builder(
                          builder: (context) {
                            final holiday =
                                holidayAt(widget.holidays, day.date);
                            final holidayLabel = holiday == null
                                ? null
                                : holidayBadgeLabel(
                                        holiday.kind, holiday.name) ??
                                    '休';
                            final stats =
                                formatTutoringDayStatsLines(day.blocks);
                            final outside = blocksOutsideDayGrid(
                              day,
                              widget.agenda.gridStartHour,
                              widget.agenda.gridEndHour,
                            );
                            final titleStyle = TextStyle(
                              fontSize: titleSize,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                              color: day.weekdayMismatch
                                  ? const Color(0xFF9A3412)
                                  : (widget.onDayPicked == null
                                      ? null
                                      : const Color(0xFF134E4A)),
                            );
                            return InkWell(
                              onTap: () => _pickPasteDate(day.date),
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: 10 * headerScale,
                                  horizontal: 2,
                                ),
                                child: SizedBox(
                                  width: double.infinity,
                                  child: Stack(
                                  alignment: Alignment.center,
                                  clipBehavior: Clip.none,
                                  children: [
                                    if (widget.showHolidaySticker &&
                                        holiday != null)
                                      HolidayBackdrop(
                                        kind: holiday.kind,
                                        name: holiday.name,
                                        size: (53 * headerScale)
                                            .clamp(46.0, 58.0),
                                      ),
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          height: titleSize * 1.2,
                                          width: double.infinity,
                                          child: LayoutBuilder(
                                            builder: (context, constraints) {
                                              final titlePainter = TextPainter(
                                                text: TextSpan(
                                                  text: day.label,
                                                  style: titleStyle,
                                                ),
                                                maxLines: 1,
                                                textDirection:
                                                    TextDirection.ltr,
                                              )..layout();
                                              final badgeFontSize =
                                                  (8.5 * headerScale)
                                                      .clamp(7.5, 10.0);
                                              final badgePainter = TextPainter(
                                                text: TextSpan(
                                                  text: holidayLabel ?? '',
                                                  style: TextStyle(
                                                    fontSize: badgeFontSize,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                maxLines: 1,
                                                textDirection:
                                                    TextDirection.ltr,
                                              )..layout();
                                              final badgeLeft =
                                                  ((constraints.maxWidth / 2 +
                                                          titlePainter.width /
                                                              2 +
                                                          3)
                                                      .clamp(
                                                0.0,
                                                math.max(
                                                  0.0,
                                                  constraints.maxWidth -
                                                      badgePainter.width -
                                                      6,
                                                ),
                                              )).toDouble();
                                              return Stack(
                                                clipBehavior: Clip.none,
                                                alignment: Alignment.center,
                                                children: [
                                                  Text(
                                                    day.label,
                                                    textAlign: TextAlign.center,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: titleStyle,
                                                  ),
                                                  if (holiday != null &&
                                                      holidayLabel != null)
                                                    Positioned(
                                                      left: badgeLeft,
                                                      top: math.max(
                                                        0.0,
                                                        (titleSize * 1.2 -
                                                                badgePainter
                                                                    .height -
                                                                2) /
                                                            2,
                                                      ),
                                                      child: HolidayBadge(
                                                        label: holidayLabel,
                                                        kind: holiday.kind,
                                                        name: holiday.name,
                                                        fontSize: badgeFontSize,
                                                        filled: widget
                                                            .showHolidaySticker,
                                                      ),
                                                    ),
                                                ],
                                              );
                                            },
                                          ),
                                        ),
                                        if (stats != null)
                                          Text(
                                            widget.showSalary
                                                ? '${stats.hours} ${stats.money}'
                                                : stats.hours,
                                            textAlign: TextAlign.center,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: detailSize,
                                              height: 1.2,
                                              color: muted,
                                            ),
                                          ),
                                        if (outside.isNotEmpty)
                                          TextButton(
                                            style: TextButton.styleFrom(
                                              visualDensity: VisualDensity.compact,
                                              padding: EdgeInsets.zero,
                                              minimumSize: const Size(0, 24),
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                            onPressed: () {
                                              showDialog<void>(
                                                context: context,
                                                builder: (dialogContext) => AlertDialog(
                                                  title: Text('${day.label} 范围外课程 ${outside.length} 节'),
                                                  content: SizedBox(
                                                    width: 360,
                                                    child: ListView(
                                                      shrinkWrap: true,
                                                      children: [
                                                        for (final block in outside)
                                                          ListTile(
                                                            title: Text(block.title),
                                                            subtitle: Text('${block.start} – ${block.end}'),
                                                            onTap: () {
                                                              Navigator.pop(dialogContext);
                                                              widget.onBlockTap(block, null);
                                                            },
                                                          ),
                                                      ],
                                                    ),
                                                  ),
                                                  actions: [
                                                    TextButton(
                                                      onPressed: () => Navigator.pop(dialogContext),
                                                      child: const Text('关闭'),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            },
                                            child: Text(
                                              '范围外课程 ${outside.length} 节',
                                              style: TextStyle(fontSize: detailSize, height: 1.2),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    const SizedBox(width: 14),
                  ],
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, gridConstraints) {
                      final hourHeight = agendaHourHeight(
                        availableHeight: gridConstraints.maxHeight,
                        gridHours: gridHours,
                      );
                      final scale = agendaFontScale(hourHeight);
                      final gridHeight = hourHeight * gridHours;
                      final gridMinutes = gridHours * 60;
                      // 标签画在整点线下方；底部再留一行高，滚到底时 24:00 也能露全。
                      final labelSize = (hourHeight * 0.24).clamp(9.0, 12.0);
                      final labelH = labelSize * 1.25;
                      const topPad = 2.0;
                      final bottomPad = labelH + 8;
                      final scrollHeight = topPad + gridHeight + bottomPad;
                      final overflow =
                          scrollHeight > gridConstraints.maxHeight + 0.5;
                      final dragPreviewKeys = _dragging
                          ? _keysFromRect(
                              _selectionRect,
                              (gridConstraints.maxWidth - 14),
                              gridHeight,
                              gridMinutes,
                            )
                          : const <String>{};
                      final highlightedKeys = _dragging
                          ? {..._committedSelectionKeys, ...dragPreviewKeys}
                          : _committedSelectionKeys;
                      final selectedBlocks =
                          _selectedBlocks(_committedSelectionKeys);
                      final completable = selectedBlocks
                          .where((block) =>
                              block.category == AgendaCategory.tutoring &&
                              canMarkComplete(block))
                          .toList();
                      final cancelable = selectedBlocks
                          .where((block) =>
                              block.category == AgendaCategory.tutoring &&
                              canCancelComplete(block))
                          .toList();
                      final deletable = selectedBlocks
                          .where((block) =>
                              block.category != AgendaCategory.tutoring ||
                              canDeleteLesson(block))
                          .toList();
                      return ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context).copyWith(
                          scrollbars: false,
                          dragDevices: {
                            PointerDeviceKind.touch,
                            PointerDeviceKind.mouse,
                            PointerDeviceKind.trackpad,
                            PointerDeviceKind.stylus,
                          },
                        ),
                        child: Scrollbar(
                          key: _viewportKey,
                          controller: _scrollController,
                          thumbVisibility: overflow,
                          trackVisibility: overflow,
                          interactive: true,
                          child: SingleChildScrollView(
                            controller: _scrollController,
                            primary: false,
                            physics: const AlwaysScrollableScrollPhysics(
                              parent: ClampingScrollPhysics(),
                            ),
                            child: SizedBox(
                              height: scrollHeight,
                              width: math.max(0, gridConstraints.maxWidth - 14),
                              child: Padding(
                                padding: EdgeInsets.only(
                                    top: topPad, bottom: bottomPad, right: 14),
                                child: SizedBox(
                                  height: gridHeight,
                                  width: math.max(
                                      0, gridConstraints.maxWidth - 14),
                                  child: Listener(
                                    behavior: HitTestBehavior.translucent,
                                    onPointerSignal: (signal) {
                                      if (signal is! PointerScrollEvent) return;
                                      if (!_scrollController.hasClients) return;
                                      // 接管滚轮，避免与 ScrollView 叠加；每格一小时。
                                      GestureBinding
                                          .instance.pointerSignalResolver
                                          .register(signal, (event) {
                                        if (event is! PointerScrollEvent)
                                          return;
                                        final pos = _scrollController.position;
                                        if (!pos.hasPixels ||
                                            !pos.hasContentDimensions) {
                                          return;
                                        }
                                        final dy = event.scrollDelta.dy;
                                        if (dy == 0) return;
                                        final delta =
                                            dy > 0 ? hourHeight : -hourHeight;
                                        final next = (pos.pixels + delta).clamp(
                                          pos.minScrollExtent,
                                          pos.maxScrollExtent,
                                        );
                                        if ((next - pos.pixels).abs() < 0.5)
                                          return;
                                        _scrollController
                                            .jumpTo(next.toDouble());
                                      });
                                    },
                                    onPointerDown: _startSelection,
                                    onPointerMove: _updateSelection,
                                    onPointerUp: (event) => _finishSelection(
                                      event,
                                      totalWidth: math.max(
                                          0, gridConstraints.maxWidth - 14),
                                      gridHeight: gridHeight,
                                      gridMinutes: gridMinutes,
                                    ),
                                    onPointerCancel: (_) =>
                                        _abortTransientInteraction(),
                                    child: GestureDetector(
                                      key: _gridKey,
                                      onLongPressStart: _beginMove,
                                      onLongPressMoveUpdate: (details) =>
                                          _updateMove(details.globalPosition),
                                      onLongPressEnd: (_) =>
                                          unawaited(_finishMove()),
                                      onLongPressCancel: _abortTransientInteraction,
                                      behavior: HitTestBehavior.translucent,
                                      onTap: _clearSelectionOnBlankTap,
                                      child: Builder(
                                        builder: (context) {
                                          final look =
                                              AppearanceScope.resolvedOf(
                                                  context);
                                          return AppearanceBackdrop(
                                            color: look.agendaColor,
                                            child: Stack(
                                              clipBehavior: Clip.none,
                                              children: [
                                                Row(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment
                                                          .stretch,
                                                  children: [
                                                    SizedBox(
                                                      width: 52,
                                                      child: Stack(
                                                        clipBehavior: Clip.none,
                                                        children: [
                                                          for (var hour = widget
                                                                  .agenda
                                                                  .gridStartHour;
                                                              hour <=
                                                                  widget.agenda
                                                                      .gridEndHour;
                                                              hour++)
                                                            Builder(
                                                              builder:
                                                                  (context) {
                                                                final top = (hour -
                                                                            widget.agenda.gridStartHour) *
                                                                        hourHeight +
                                                                    2;
                                                                return Positioned(
                                                                  top: top,
                                                                  left: 4,
                                                                  child: Text(
                                                                    hour >= 24
                                                                        ? '24:00'
                                                                        : '${hour.toString().padLeft(2, '0')}:00',
                                                                    style:
                                                                        TextStyle(
                                                                      fontSize:
                                                                          labelSize,
                                                                      height:
                                                                          1.2,
                                                                      color:
                                                                          const Color(
                                                                        0xFF64748B,
                                                                      ),
                                                                    ),
                                                                  ),
                                                                );
                                                              },
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                    for (final day
                                                        in widget.agenda.days)
                                                      Expanded(
                                                        child: _DayColumn(
                                                          onBlockPointerDown:
                                                              (block) =>
                                                                  _pointerBlock =
                                                                      block,
                                                          day: day,
                                                          agenda: widget.agenda,
                                                          hourHeight:
                                                              hourHeight,
                                                          gridHeight:
                                                              gridHeight,
                                                          showSalary:
                                                              widget.showSalary,
                                                          completedFillHex: widget
                                                              .completedFillHex,
                                                          completedAccentHex: widget
                                                              .completedAccentHex,
                                                          showTrialStar: widget
                                                              .showTrialStar,
                                                          showLessonPrep: widget
                                                              .showLessonPrep,
                                                          prepDoneByKey: widget
                                                              .prepDoneByKey,
                                                          onTogglePrep: widget
                                                              .onTogglePrep,
                                                          onBlockTap:
                                                              (block, anchor) {
                                                            if (_ctrlPressed ||
                                                                _altPressed) {
                                                              if (_altPressed
                                                                  ? block.category !=
                                                                      AgendaCategory
                                                                          .tutoring
                                                                  : block.category ==
                                                                      AgendaCategory
                                                                          .tutoring) {
                                                                _suppressNextClearTap =
                                                                    true;
                                                                setState(() {
                                                                  _committedSelectionKeys
                                                                      .add(
                                                                    _blockSelectionKey(
                                                                      block,
                                                                    ),
                                                                  );
                                                                });
                                                              }
                                                              return;
                                                            }
                                                            widget.onBlockTap(
                                                              block,
                                                              anchor,
                                                            );
                                                          },
                                                          selectedBlockKeys:
                                                              highlightedKeys,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                if (_movingBlock != null &&
                                                    _moveTarget != null)
                                                  _moveGhost(
                                                      gridConstraints.maxWidth -
                                                          14,
                                                      gridHeight),
                                                if (_commonDropTemplate !=
                                                        null &&
                                                    _commonDropAt != null)
                                                  _commonDropGhost(
                                                    gridConstraints.maxWidth -
                                                        14,
                                                    gridHeight,
                                                  ),
                                                _NowLineOverlay(
                                                  agenda: widget.agenda,
                                                  gridHeight: gridHeight,
                                                  clock: widget.clock,
                                                ),
                                                if (_dragging &&
                                                    _selectionRect != null)
                                                  Positioned.fromRect(
                                                    rect: _selectionRect!,
                                                    child: IgnorePointer(
                                                      child: DecoratedBox(
                                                        decoration:
                                                            BoxDecoration(
                                                          color: const Color(
                                                            0x331F6BFF,
                                                          ),
                                                          border: Border.all(
                                                            color: const Color(
                                                              0xFF2563EB,
                                                            ),
                                                            width: 1.2,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                if (selectedBlocks.isNotEmpty)
                                                  Positioned(
                                                    top: 6,
                                                    left: 56,
                                                    right: 6,
                                                    child: Material(
                                                      elevation: 2,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                      color: Colors.white
                                                          .withValues(
                                                        alpha: 0.96,
                                                      ),
                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 8,
                                                          vertical: 6,
                                                        ),
                                                        child: Wrap(
                                                          spacing: 6,
                                                          runSpacing: 6,
                                                          crossAxisAlignment:
                                                              WrapCrossAlignment
                                                                  .center,
                                                          children: [
                                                            Text(
                                                              '已选 ${selectedBlocks.length} 节',
                                                              style: TextStyle(
                                                                fontSize:
                                                                    11 * scale,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                                color:
                                                                    const Color(
                                                                  0xFF0F172A,
                                                                ),
                                                              ),
                                                            ),
                                                            if (selectedBlocks
                                                                .any((block) =>
                                                                    block
                                                                        .category ==
                                                                    AgendaCategory
                                                                        .tutoring))
                                                              _AgendaMiniButton(
                                                                label: '全部记课完成',
                                                                primary: true,
                                                                onPressed: completable
                                                                            .isEmpty ||
                                                                        _runningBatch
                                                                    ? null
                                                                    : () =>
                                                                        _runBatchAction(
                                                                          completable,
                                                                          BatchBlockAction
                                                                              .complete,
                                                                        ),
                                                              ),
                                                            if (selectedBlocks
                                                                .any((block) =>
                                                                    block
                                                                        .category ==
                                                                    AgendaCategory
                                                                        .tutoring))
                                                              _AgendaMiniButton(
                                                                label: '全部取消记课',
                                                                onPressed: cancelable
                                                                            .isEmpty ||
                                                                        _runningBatch
                                                                    ? null
                                                                    : () =>
                                                                        _runBatchAction(
                                                                          cancelable,
                                                                          BatchBlockAction
                                                                              .cancelComplete,
                                                                        ),
                                                              ),
                                                            _AgendaMiniButton(
                                                              label: selectedBlocks.any((block) =>
                                                                      block
                                                                          .category !=
                                                                      AgendaCategory
                                                                          .tutoring)
                                                                  ? '全部删除任务'
                                                                  : '全部删除排课',
                                                              danger: true,
                                                              onPressed: deletable
                                                                          .isEmpty ||
                                                                      _runningBatch
                                                                  ? null
                                                                  : () =>
                                                                      _runBatchAction(
                                                                        deletable,
                                                                        BatchBlockAction
                                                                            .deleteLesson,
                                                                      ),
                                                            ),
                                                            _AgendaMiniButton(
                                                              label: '清除选择',
                                                              onPressed:
                                                                  _runningBatch
                                                                      ? null
                                                                      : () =>
                                                                          setState(
                                                                            _committedSelectionKeys.clear,
                                                                          ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ))),
        );
      },
    );
  }
}

String _blockSelectionKey(AgendaBlock block) {
  return [
    block.category.name,
    block.start,
    block.end,
    block.title,
    block.meta?.sessionId ?? '',
    block.meta?.scheduleId ?? '',
    block.meta?.occurrenceDate ?? '',
  ].join('|');
}

class _NowLineOverlay extends StatefulWidget {
  const _NowLineOverlay({
    required this.agenda,
    required this.gridHeight,
    required this.clock,
  });

  final WeekAgenda agenda;
  final double gridHeight;
  final AppClock clock;

  @override
  State<_NowLineOverlay> createState() => _NowLineOverlayState();
}

class _NowLineOverlayState extends State<_NowLineOverlay> {
  Timer? _alignTimer;
  Timer? _tickTimer;

  @override
  void initState() {
    super.initState();
    _scheduleTick();
  }

  @override
  void didUpdateWidget(covariant _NowLineOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clock != widget.clock) {
      _scheduleTick();
    }
  }

  void _scheduleTick() {
    _alignTimer?.cancel();
    _tickTimer?.cancel();
    final now = widget.clock.now();
    final nextMinute =
        DateTime(now.year, now.month, now.day, now.hour, now.minute + 1);
    var delay = nextMinute.difference(now);
    if (delay <= Duration.zero) {
      delay = const Duration(minutes: 1);
    }
    _alignTimer = Timer(delay, () {
      if (!mounted) return;
      setState(() {});
      _tickTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() {});
      });
    });
  }

  @override
  void dispose() {
    _alignTimer?.cancel();
    _tickTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.clock.now();
    final today = toLocalDateString(now);
    final weekContainsToday =
        widget.agenda.days.any((day) => day.date == today);
    if (!weekContainsToday) return const SizedBox.shrink();

    final minutes = now.hour * 60 + now.minute;
    final gridStart = widget.agenda.gridStartHour * 60;
    final gridEnd = widget.agenda.gridEndHour * 60;
    if (minutes < gridStart || minutes > gridEnd) {
      return const SizedBox.shrink();
    }
    final span = gridEnd - gridStart;
    if (span <= 0) return const SizedBox.shrink();

    final top = widget.gridHeight * ((minutes - gridStart) / span);
    final label =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: top,
            left: 0,
            width: 52,
            child: FractionalTranslation(
              translation: const Offset(0, -0.5),
              child: Padding(
                padding: const EdgeInsets.only(right: 1.6),
                child: Align(
                  alignment: Alignment.centerRight,
                  heightFactor: 1,
                  child: ColoredBox(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.4),
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 9.28,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                          height: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: top,
            left: 52,
            right: 0,
            child: FractionalTranslation(
              translation: const Offset(0, -0.5),
              child: Container(
                height: 1,
                color: const Color(0xFF0F172A).withValues(alpha: 0.85),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    required this.day,
    this.onBlockPointerDown,
    required this.agenda,
    required this.hourHeight,
    required this.gridHeight,
    required this.showSalary,
    required this.onBlockTap,
    required this.selectedBlockKeys,
    this.completedFillHex,
    this.completedAccentHex,
    this.showTrialStar = true,
    this.showLessonPrep = true,
    this.prepDoneByKey = const {},
    this.onTogglePrep,
  });

  final WeekAgendaDay day;
  final ValueChanged<AgendaBlock>? onBlockPointerDown;
  final WeekAgenda agenda;
  final double hourHeight;
  final double gridHeight;
  final bool showSalary;
  final void Function(AgendaBlock block, Rect? anchor) onBlockTap;
  final Set<String> selectedBlockKeys;
  final String? completedFillHex;
  final String? completedAccentHex;
  final bool showTrialStar;
  final bool showLessonPrep;
  final Map<String, bool> prepDoneByKey;
  final Future<void> Function(AgendaBlock block)? onTogglePrep;

  @override
  Widget build(BuildContext context) {
    final laidOut =
        layoutDayBlocks(day, agenda.gridStartHour, agenda.gridEndHour);
    final gridMinutes = (agenda.gridEndHour - agenda.gridStartHour) * 60;
    return Container(
      decoration: const BoxDecoration(
        border: Border(left: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Stack(
        children: [
          for (var hour = agenda.gridStartHour;
              hour < agenda.gridEndHour;
              hour++)
            Positioned(
              top: (hour - agenda.gridStartHour) * hourHeight,
              left: 0,
              right: 0,
              child: const Divider(height: 1, color: Color(0xFFEEF2F6)),
            ),
          for (final item in laidOut)
            Builder(
              builder: (context) {
                final startMin =
                    minutesFromGridStart(item.block.start, agenda.gridStartHour)
                        .clamp(0, gridMinutes);
                final endMin =
                    minutesFromGridStart(item.block.end, agenda.gridStartHour)
                        .clamp(0, gridMinutes);
                final duration = (endMin - startMin).clamp(16, gridMinutes);
                final top = gridHeight * (startMin / gridMinutes);
                final height = gridHeight * (duration / gridMinutes);
                final widthFactor = 1 / item.laneCount;
                return Positioned(
                  top: top,
                  left: 2 + (item.lane * widthFactor * 100),
                  width: null,
                  right: 2 + ((item.laneCount - 1 - item.lane) * 4),
                  height: height,
                  child: FractionallySizedBox(
                    widthFactor: widthFactor,
                    alignment: Alignment(
                      -1 +
                          item.lane *
                              2 /
                              (item.laneCount == 1 ? 1 : item.laneCount),
                      -1,
                    ),
                    child: Listener(
                        onPointerDown: (_) =>
                            onBlockPointerDown?.call(item.block),
                        child: _EventBlock(
                          block: item.block,
                          showSalary: showSalary,
                          hourHeight: hourHeight,
                          blockHeight: height,
                          selected: selectedBlockKeys.contains(
                            _blockSelectionKey(item.block),
                          ),
                          completedFillHex: completedFillHex,
                          completedAccentHex: completedAccentHex,
                          showTrialStar: showTrialStar,
                          showLessonPrep: showLessonPrep,
                          prepDone: prepDoneByKey[
                                  lessonPrepKeyFor(item.block) ?? ''] ==
                              true,
                          onTogglePrep: onTogglePrep == null
                              ? null
                              : () => onTogglePrep!(item.block),
                          onTap: (anchor) => onBlockTap(item.block, anchor),
                        )),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _EventBlock extends StatelessWidget {
  const _EventBlock({
    required this.block,
    required this.showSalary,
    required this.hourHeight,
    required this.blockHeight,
    required this.selected,
    required this.onTap,
    this.completedFillHex,
    this.completedAccentHex,
    this.showTrialStar = true,
    this.showLessonPrep = true,
    this.prepDone = false,
    this.onTogglePrep,
  });

  final AgendaBlock block;
  final bool showSalary;
  final double hourHeight;
  final double blockHeight;
  final bool selected;
  final void Function(Rect? anchor) onTap;
  final String? completedFillHex;
  final String? completedAccentHex;
  final bool showTrialStar;
  final bool showLessonPrep;
  final bool prepDone;
  final VoidCallback? onTogglePrep;

  @override
  Widget build(BuildContext context) {
    final completed = block.meta?.completionStatus == 'completed';
    final processing = block.meta?.completionStatus == 'processing';
    Color bg;
    Color border;
    if (block.category == AgendaCategory.school) {
      final colors = resolveSchoolBlockColors(block);
      bg = colors.fill;
      border = colors.accent;
    } else if (block.category == AgendaCategory.custom) {
      final colors = resolveCustomBlockColors(block);
      bg = colors.fill;
      border = colors.accent;
    } else if (block.category == AgendaCategory.tutoring) {
      final isCompleted = block.meta?.completionStatus == 'completed';
      if (!isCompleted &&
          block.meta?.lessonType == 'trial' &&
          block.meta?.blockFillColor == null &&
          block.meta?.blockAccentColor == null) {
        bg = const Color(0xFFFED7AA);
        border = const Color(0xFFEA580C);
      } else {
        final colors = resolveTutoringBlockColors(
          block,
          completedFillHex: completedFillHex,
          completedAccentHex: completedAccentHex,
        );
        bg = colors.fill;
        border = colors.accent;
      }
    } else {
      bg = completed ? const Color(0xFFD1FAE5) : const Color(0xFFECFDF3);
      border = const Color(0xFF10B981);
    }
    if (processing) {
      bg = const Color(0xFFE2E8F0);
      border = const Color(0xFF64748B);
    }
    const titleColor = Color(0xFF0F172A);
    const mutedColor = Color(0xFF334155);
    final type = agendaBlockTypography(
      blockHeight: blockHeight,
      hourHeight: hourHeight,
    );
    final showStar = shouldShowTrialStar(
      block: block,
      enabled: showTrialStar,
    );
    final showBook = shouldShowPrepBook(
      block: block,
      enabled: showLessonPrep,
    );
    final look = AppearanceScope.resolvedOf(context);
    final fill = skinBlockFill(bg, look);
    return Material(
      key: ValueKey('agenda-block-${block.id}'),
      color: fill,
      borderRadius: BorderRadius.circular(4),
      clipBehavior: Clip.hardEdge,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          final box = context.findRenderObject() as RenderBox?;
          onTap(box != null && box.hasSize
              ? box.localToGlobal(Offset.zero) & box.size
              : null);
        },
        child: Container(
          margin: const EdgeInsets.only(right: 2, bottom: 1),
          padding: EdgeInsets.fromLTRB(
            type.paddingLeft,
            type.paddingVertical,
            type.paddingRight,
            type.paddingVertical,
          ),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: border, width: 3)),
            boxShadow: selected
                ? const [
                    BoxShadow(
                      color: Color(0x552563EB),
                      blurRadius: 0,
                      spreadRadius: 1.2,
                    ),
                  ]
                : null,
          ),
          child: Builder(
            builder: (context) {
              final body = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        final box = context.findRenderObject() as RenderBox?;
                        Rect? anchor;
                        if (box != null && box.hasSize) {
                          anchor = box.localToGlobal(Offset.zero) & box.size;
                        }
                        onTap(anchor);
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: Text(
                                  block.title,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: titleColor,
                                    fontWeight: FontWeight.w600,
                                    fontSize: type.titleSize,
                                    height: type.lineHeight,
                                  ),
                                ),
                              ),
                              if (showSalary &&
                                  blockSalaryLabel(block) != null) ...[
                                SizedBox(width: type.shortGap),
                                Text(
                                  blockSalaryLabel(block)!,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                    color: mutedColor,
                                    fontWeight: FontWeight.w600,
                                    fontSize: type.detailSize,
                                    height: type.lineHeight,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (type.showDetail) ...[
                            if (type.gapAfterTitle > 0)
                              SizedBox(height: type.gapAfterTitle),
                            Text(
                              blockDetailLine(block),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: type.detailSize,
                                color: mutedColor,
                                height: type.lineHeight,
                              ),
                            ),
                            if (schoolPlaceLine(block) != null)
                              Text(
                                schoolPlaceLine(block)!,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: type.detailSize,
                                  color: mutedColor,
                                  height: type.lineHeight,
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (showStar || showBook)
                    Padding(
                      padding: EdgeInsets.only(left: type.shortGap),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (showStar)
                            Icon(
                              block.meta?.trialConverted == true
                                  ? Icons.star
                                  : Icons.star_border,
                              size: type.iconSize,
                              color: block.meta?.trialConverted == true
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFF94A3B8),
                            ),
                          if (showBook)
                            InkWell(
                              onTap: onTogglePrep,
                              customBorder: const CircleBorder(),
                              child: Padding(
                                padding: EdgeInsets.only(
                                  top: type.gapAfterTitle > 0 ? 1 : 0,
                                ),
                                child: Icon(
                                  prepDone
                                      ? Icons.menu_book
                                      : Icons.menu_book_outlined,
                                  size: type.iconSize,
                                  color: prepDone
                                      ? const Color(0xFF1F6B5A)
                                      : const Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
              if (!type.compact) return body;
              return LayoutBuilder(
                builder: (context, constraints) {
                  return FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth.isFinite
                            ? constraints.maxWidth
                            : 200,
                      ),
                      child: body,
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
