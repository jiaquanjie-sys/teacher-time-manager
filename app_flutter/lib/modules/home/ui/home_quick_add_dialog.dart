import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:convert';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';
import 'package:teacher_time_manager/domain/services/editor_drafts.dart';
import 'package:teacher_time_manager/domain/services/workspace_changes.dart';

import 'package:teacher_time_manager/app/app_services.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/agenda_conflict_policy.dart';
import 'package:teacher_time_manager/domain/services/custom_task_service.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/home_undo_stack.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/student_search.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/home/ui/custom_task_form_dialog.dart';
import 'package:teacher_time_manager/modules/home/ui/schedule_dates_picker.dart';
import 'package:teacher_time_manager/modules/settings/ui/license_panel.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/lesson_duration_field.dart';

const _inkMuted = Color(0xFF334155);
const _softFill = Color(0xFFDCE8E4);
const _softInk = Color(0xFF134E4A);
const _chipIdle = Color(0xFFF1F5F9);

final _softSegmentStyle = ButtonStyle(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  foregroundColor: WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.selected)) return _softInk;
    return _inkMuted;
  }),
  backgroundColor: WidgetStateProperty.resolveWith((states) {
    if (states.contains(WidgetState.selected)) return _softFill;
    return _chipIdle;
  }),
  textStyle: WidgetStateProperty.all(
    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
  ),
);

class HomeQuickAddDialog extends StatefulWidget {
  const HomeQuickAddDialog({
    super.key,
    required this.tutoring,
    required this.customTasks,
    required this.typeLabels,
    required this.clock,
    required this.onClose,
    required this.onSaved,
    this.onUndoable,
    this.holidaysForYear,
    this.pickedDate,
    this.pickedDateToken = 0,
  });

  /// 记住上次打开的 Tab：0 辅导课，1 自定义任务。
  static int lastTab = 1;
  static _TutoringQuickMemory? _lastTutoring;
  static _TutoringQuickMemory? _openTutoring;

  final TutoringService tutoring;
  final CustomTaskService customTasks;
  final List<String> typeLabels;
  final AppClock clock;
  final VoidCallback onClose;
  final VoidCallback onSaved;
  final void Function(HomeUndoEntry entry)? onUndoable;
  final Map<String, ({String kind, String? name})> Function(int year)? holidaysForYear;
  final String? pickedDate;
  final int pickedDateToken;

  @override
  State<HomeQuickAddDialog> createState() => _HomeQuickAddDialogState();
}

class _HomeQuickAddDialogState extends State<HomeQuickAddDialog> {
  late int _tab = HomeQuickAddDialog.lastTab.clamp(0, 1);
  var _saving = false;
  String? _error;
  final _customKey = GlobalKey<CustomTaskFormEditorState>();
  final _tutorKey = GlobalKey<_TutoringQuickFormState>();

  @override
  void initState() {
    super.initState();
    WorkspaceChanges.forDatabase(widget.tutoring.repo.db).activeEditors++;
    final saved=EditorDrafts.of(widget.tutoring.repo.db).read('quick.tutoring');
    HomeQuickAddDialog._lastTutoring=saved==null?null:_TutoringQuickMemory.fromJson(saved);
    HomeQuickAddDialog._openTutoring = HomeQuickAddDialog._lastTutoring;
    CustomTaskFormEditorState.beginSession(drafts:EditorDrafts.of(widget.tutoring.repo.db));
  }

  @override
  void dispose() {
    WorkspaceChanges.forDatabase(widget.tutoring.repo.db).activeEditors--;
    final tutoring = _tutorKey.currentState?.capture() ?? HomeQuickAddDialog._openTutoring;
    if (tutoring != null) {
      HomeQuickAddDialog._lastTutoring = tutoring;
    }
    HomeQuickAddDialog._openTutoring = null;
    CustomTaskFormEditorState.endSession();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant HomeQuickAddDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pickedDate != null &&
        widget.pickedDateToken != oldWidget.pickedDateToken) {
      final date = widget.pickedDate!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_tab == 1) {
          _customKey.currentState?.applyPickedDate(date);
        } else {
          _tutorKey.currentState?.applyPickedDate(date);
        }
      });
    }
  }

  String get _saveLabel {
    if (_saving) return '保存中…';
    if (_tab == 1) {
      final editor = _customKey.currentState;
      final draft = editor?.peekDatesCount();
      if (draft != null && draft.$1 && draft.$2 > 0) {
        return '生成 ${draft.$2} 条任务';
      }
      if (draft != null && draft.$1) return '生成任务';
    }
    return '保存';
  }

  Future<void> _save() async {
    final services = AppServicesScope.maybeOf(context);
    if (services != null &&
        !await ensureLicenseCanWrite(context: context, license: services.license)) {
      return;
    }
    if (!mounted) return;
    if (_tab == 0 &&
        (!await ensureRulesOnboarding(context, widget.tutoring.repo.db) || !mounted)) {
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      if (_tab == 0) {
        final created = await _tutorKey.currentState!.submit(widget.tutoring, context);
        _tutorKey.currentState?.afterSuccessfulSave();
        if (created != null) {
          widget.onUndoable?.call(created);
        }
      } else {
        final draft = _customKey.currentState?.validate();
        if (draft == null) return;
        final ids = saveCustomTaskDraft(service: widget.customTasks, draft: draft);
        if (ids.isNotEmpty) {
          widget.onUndoable?.call(
            HomeUndoEntry(
              label: ids.length > 1 ? '新增自定义任务×${ids.length}' : '新增自定义任务',
              undo: () {
                for (final id in ids) {
                  widget.customTasks.delete(id);
                }
              },
              redo: () {
                if (draft.once || ids.length == 1) {
                  widget.customTasks.upsert(
                    id: ids.first,
                    typeLabel: draft.typeLabel,
                    title: draft.title,
                    color: draft.color,
                    scheduledAt: combineLocalDateAndTime(draft.date, draft.startTime),
                    durationMinutes: draft.durationMinutes,
                    notes: draft.notes,
                  );
                  return;
                }
                final dates = [...draft.dates]..sort();
                for (var index = 0; index < ids.length && index < dates.length; index++) {
                  widget.customTasks.upsert(
                    id: ids[index],
                    typeLabel: draft.typeLabel,
                    title: draft.title,
                    color: draft.color,
                    scheduledAt: combineLocalDateAndTime(dates[index], draft.startTime),
                    durationMinutes: draft.durationMinutes,
                    notes: draft.notes,
                  );
                }
              },
            ),
          );
        }
      }
      if (!mounted) return;
      widget.onSaved();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_tab == 0 ? '排课已保存，可继续添加' : '任务已保存，可继续添加')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = userErrorMessage(error);
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final compact = theme.copyWith(
      visualDensity: VisualDensity.compact,
      textTheme: theme.textTheme.copyWith(
        bodyLarge: theme.textTheme.bodyLarge?.copyWith(fontSize: 12, height: 1.2),
        bodyMedium: theme.textTheme.bodyMedium?.copyWith(fontSize: 12, height: 1.2),
        bodySmall: theme.textTheme.bodySmall?.copyWith(fontSize: 11, height: 1.2),
        titleMedium: theme.textTheme.titleMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
        labelLarge: theme.textTheme.labelLarge?.copyWith(fontSize: 12),
        labelMedium: theme.textTheme.labelMedium?.copyWith(fontSize: 12),
      ),
      chipTheme: theme.chipTheme.copyWith(
        labelStyle: const TextStyle(fontSize: 12, color: Color(0xFF0F172A), fontWeight: FontWeight.w600),
        secondaryLabelStyle: const TextStyle(fontSize: 12, color: Color(0xFF0F172A)),
        backgroundColor: const Color(0xFFE2E8F0),
        selectedColor: const Color(0xFFDCE8E4),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        labelStyle: TextStyle(fontSize: 12),
        floatingLabelStyle: TextStyle(fontSize: 12),
        hintStyle: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
        border: OutlineInputBorder(),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Color(0xFFD5E3DE)),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Color(0xFF1F6B5A)),
        ),
      ),
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Theme(
        data: compact,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Spacer(),
                  IconButton(
                    tooltip: '关闭',
                    visualDensity: VisualDensity.compact,
                    onPressed: _saving ? null : widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [
                  _SoftChip(
                    label: '排课',
                    selected: _tab == 0,
                    onTap: () => setState(() {
                      _tab = 0;
                      HomeQuickAddDialog.lastTab = 0;
                    }),
                  ),
                  _SoftChip(
                    label: '任务',
                    selected: _tab == 1,
                    onTap: () => setState(() {
                      _tab = 1;
                      HomeQuickAddDialog.lastTab = 1;
                    }),
                  ),
                ],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
                ),
              const SizedBox(height: 12),
              if (_tab == 0)
                _TutoringQuickForm(
                  key: _tutorKey,
                  tutoring: widget.tutoring,
                  clock: widget.clock,
                  holidaysForYear: widget.holidaysForYear,
                )
              else
                CustomTaskFormEditor(
                  key: _customKey,
                  typeLabels: widget.typeLabels,
                  clock: widget.clock,
                  holidaysForYear: widget.holidaysForYear,
                  rememberDraft: true,
                  onChanged: () => setState(() {}),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  TextButton(
                    onPressed: _saving ? null : widget.onClose,
                    child: const Text('取消'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saveLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TutoringQuickForm extends StatefulWidget {
  const _TutoringQuickForm({
    super.key,
    required this.tutoring,
    required this.clock,
    this.holidaysForYear,
  });

  final TutoringService tutoring;
  final AppClock clock;
  final Map<String, ({String kind, String? name})> Function(int year)? holidaysForYear;

  @override
  State<_TutoringQuickForm> createState() => _TutoringQuickFormState();
}

class _TutoringQuickFormState extends State<_TutoringQuickForm> {
  Timer? _draftTimer;
  String? _lastSavedDraft;
  void _persistDraft() {
    final value=capture().toJson(), encoded=jsonEncode(capture().toJson());
    if(encoded==_lastSavedDraft) return;
    try {EditorDrafts.of(widget.tutoring.repo.db).save('quick.tutoring',value);_lastSavedDraft=encoded;}
    catch (_) { /* Keep the live form intact if durable draft storage fails. */ }
  }
  var _lessonKind = 'regular';
  var _mode = 'new';
  String? _existingClassId;
  late final TextEditingController _studentName;
  late final TextEditingController _subject;
  var _gradeLevel = 'senior_1';
  var _institutionId = defaultInstitutionId;
  var _recurrence = TutoringRecurrence.once;
  var _selectedDates = <String>[];
  var _durationMinutes = 60;
  late final TextEditingController _startTime;
  late final TextEditingController _effectiveFrom;
  late final TextEditingController _effectiveTo;
  late final TextEditingController _trialDate;
  late final TextEditingController _trialTime;
  late final TextEditingController _trialNotes;
  var _trialKind = trialKindNewSign;
  var _studentFieldGeneration = 0;

  List<TutoringClass> get _students => widget.tutoring.listActiveStudents();
  List<SalaryInstitution> get _institutions => RulesInstitutionService.pickableInstitutions(widget.tutoring.repo);

  @override
  void initState() {
    super.initState();
    final now = widget.clock.now();
    final today = toLocalDateString(now);
    final slot = nextDetailedTimeSlot(now);
    final memory = HomeQuickAddDialog._openTutoring ?? HomeQuickAddDialog._lastTutoring;
    _lessonKind = memory?.lessonKind ?? 'regular';
    _mode = memory?.mode ?? 'new';
    _existingClassId = memory?.existingClassId;
    _studentName = TextEditingController(text: memory?.studentName ?? '');
    _subject = TextEditingController(text: memory?.subject ?? '');
    _gradeLevel = memory?.gradeLevel ?? 'senior_1';
    _institutionId = memory?.institutionId ?? defaultInstitutionId;
    _recurrence = memory?.recurrence ?? TutoringRecurrence.once;
    _selectedDates = [...?memory?.selectedDates];
    _durationMinutes = memory?.durationMinutes ?? 60;
    _startTime = TextEditingController(text: memory?.startTime ?? slot);
    _effectiveFrom = TextEditingController(text: memory?.effectiveFrom ?? today);
    _effectiveTo = TextEditingController(text: memory?.effectiveTo ?? '');
    _trialDate = TextEditingController(text: memory?.trialDate ?? today);
    _trialTime = TextEditingController(text: memory?.trialTime ?? slot);
    _trialNotes = TextEditingController(text: memory?.trialNotes ?? '');
    _trialKind = memory?.trialKind ?? trialKindNewSign;
    _syncInstitutionAndGrade();
    _draftTimer=Timer.periodic(const Duration(milliseconds:800),(_)=>_persistDraft());
  }

  _TutoringQuickMemory capture() {
    return _TutoringQuickMemory(
      lessonKind: _lessonKind,
      mode: _mode,
      existingClassId: _existingClassId,
      studentName: _studentName.text,
      subject: _subject.text,
      gradeLevel: _gradeLevel,
      institutionId: _institutionId,
      recurrence: _recurrence,
      selectedDates: [..._selectedDates],
      durationMinutes: _durationMinutes,
      startTime: _startTime.text,
      effectiveFrom: _effectiveFrom.text,
      effectiveTo: _effectiveTo.text,
      trialDate: _trialDate.text,
      trialTime: _trialTime.text,
      trialNotes: _trialNotes.text,
      trialKind: _trialKind,
    );
  }

  void applyPickedDate(String date) {
    setState(() {
      _effectiveFrom.text = date;
      _trialDate.text = date;
      if (_recurrence == TutoringRecurrence.dates && !_selectedDates.contains(date)) {
        _selectedDates = [..._selectedDates, date]..sort();
      }
    });
  }

  void _syncInstitutionAndGrade() {
    if (_institutions.isNotEmpty &&
        _institutions.every((item) => item.id != _institutionId)) {
      _institutionId = _institutions.first.id;
    }
    final grades = gradeOptionsForInstitution(_institutionId, _institutions);
    if (grades.isNotEmpty && grades.every((item) => item.value != _gradeLevel)) {
      _gradeLevel = grades.first.value;
    }
    if (_existingClassId != null &&
        _students.every((item) => item.id != _existingClassId)) {
      _existingClassId = null;
    }
  }

  void _applyExistingStudent(TutoringClass item) {
    setState(() {
      _mode = 'existing';
      _existingClassId = item.id;
      _studentName.text = item.name;
      _subject.text = item.subject;
      if (item.institutionId != null && item.institutionId!.isNotEmpty) {
        _institutionId = item.institutionId!;
      }
      if (item.gradeLevel.isNotEmpty) _gradeLevel = item.gradeLevel;
    });
  }

  @override
  void dispose() {
    HomeQuickAddDialog._openTutoring = capture();
    _draftTimer?.cancel();
    _persistDraft();
    _studentName.dispose();
    _subject.dispose();
    _trialNotes.dispose();
    _startTime.dispose();
    _effectiveFrom.dispose();
    _effectiveTo.dispose();
    _trialDate.dispose();
    _trialTime.dispose();
    super.dispose();
  }

  void afterSuccessfulSave() {
    // 正式课保留学生便于连续排；试听每次换人，姓名与备注都清空。
    setState(() {
      _trialNotes.clear();
      if (_lessonKind == 'trial') {
        _studentName.clear();
      }
    });
    HomeQuickAddDialog._lastTutoring = capture();
  }

  Future<HomeUndoEntry?> submit(TutoringService tutoring, BuildContext context) async {
    if (_lessonKind == 'trial') {
      if (_studentName.text.trim().isEmpty) {
        throw const AppException('请填写试听学生姓名', code: 'T-052');
      }
      final session = tutoring.recordTrialSession(
        studentName: _studentName.text.trim(),
        gradeLevel: _gradeLevel,
        institutionId: _institutionId,
        scheduledAt: combineLocalDateAndTime(_trialDate.text.trim(), _trialTime.text.trim()),
        notes: _trialNotes.text.trim(),
        trialKind: _trialKind,
        gradeLabel: () {
          for (final item in gradeOptionsForInstitution(_institutionId, _institutions)) {
            if (item.value == _gradeLevel) return item.label;
          }
          return null;
        }(),
      );
      return HomeUndoEntry(
        label: '新增试听课',
        undo: () => tutoring.repo.deleteSessionPermanently(session.id),
        redo: () {
          tutoring.repo.upsertSession(
            id: session.id,
            classId: session.classId,
            scheduledAt: session.scheduledAt,
            actualStart: session.actualStart,
            actualEnd: session.actualEnd,
            status: session.status,
            durationMinutes: session.durationMinutes,
            lessonType: session.lessonType,
            occurrenceKey: session.occurrenceKey,
            notes: session.notes,
            linkedScheduleId: session.linkedScheduleId,
            completionSnapshot: session.completionSnapshot,
            trialKind: session.trialKind,
            nowIso: DateTime.now().toUtc().toIso8601String(),
          );
        },
      );
    }

    if (_mode == 'new' && _studentName.text.trim().isEmpty) {
      throw const AppException('请填写学生姓名', code: 'T-001');
    }
    if (_mode == 'existing' && (_existingClassId == null || _existingClassId!.isEmpty)) {
      throw const AppException('请选择已有学生', code: 'T-001');
    }
    final start = requireValidHhmm(_startTime.text.trim());
    final from = _recurrence == TutoringRecurrence.dates
        ? (_selectedDates.isEmpty ? '' : _selectedDates.first)
        : requireValidDateOnly(_effectiveFrom.text.trim());
    final to = _effectiveTo.text.trim();
    if (to.isNotEmpty) requireValidDateOnly(to);
    if (_recurrence == TutoringRecurrence.dates && _selectedDates.isEmpty) {
      throw const AppException('请至少选择一个上课日期', code: 'T-001');
    }
    final end = addMinutesToHhmm(start, _durationMinutes);
    if (diffMinutesHhmm(start, end) <= 0) {
      throw const AppException('请填写开始时间 HH:mm', code: 'T-001');
    }

    var classId = _existingClassId;
    var createdStudentId = false;
    if (_mode == 'new') {
      classId = tutoring
          .upsertStudent(
            name: _studentName.text.trim(),
            subject: _subject.text.trim(),
            gradeLevel: _gradeLevel,
            institutionId: _institutionId,
            defaultDurationMinutes: _durationMinutes,
          )
          .id;
      createdStudentId = true;
      _existingClassId = classId;
      _mode = 'existing';
    }

    TutoringSchedule schedule;
    try {
      schedule = tutoring.upsertSchedule(
        classId: classId!,
        startTime: start,
        endTime: normalizeHhmm(end),
        effectiveFrom: from,
        effectiveTo: _recurrence == TutoringRecurrence.once
            ? from
            : (to.isEmpty ? null : to),
        recurrence: _recurrence,
        selectedDates: _selectedDates,
      );
    } on AppException catch (error) {
      if (error.code != 'T-003') rethrow;
      if (AgendaConflictPolicy.strict) {
        throw AppException(
          error.message.isEmpty ? '该时段与已有课程时间冲突，严格模式下不允许排课' : error.message,
          code: 'T-003',
        );
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('时间冲突'),
          content: Text(
            error.message.isEmpty
                ? '该时段与已有课程存在硬冲突，确认仍要保存辅导排课？'
                : '${error.message}\n\n确认仍要保存辅导排课？',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('仍要保存')),
          ],
        ),
      );
      if (confirmed != true) rethrow;
      schedule = tutoring.upsertSchedule(
        classId: classId!,
        startTime: start,
        endTime: normalizeHhmm(end),
        effectiveFrom: from,
        effectiveTo: _recurrence == TutoringRecurrence.once
            ? from
            : (to.isEmpty ? null : to),
        recurrence: _recurrence,
        selectedDates: _selectedDates,
        skipSchoolCheck: true,
      );
    }

    final scheduleId = schedule.id;
    final studentId = classId;
    return HomeUndoEntry(
      label: '新增辅导排课',
      undo: () {
        tutoring.deleteSchedule(scheduleId);
        if (createdStudentId) {
          final remaining = tutoring.repo.listSchedules(classId: studentId);
          if (remaining.isEmpty) {
            tutoring.deleteStudent(studentId);
          }
        }
      },
      redo: () {
        tutoring.upsertSchedule(
          id: scheduleId,
          classId: studentId,
          startTime: schedule.startTime,
          endTime: schedule.endTime,
          effectiveFrom: schedule.effectiveFrom,
          effectiveTo: schedule.effectiveTo,
          recurrence: schedule.recurrence,
          selectedDates: schedule.selectedDates,
          skipSchoolCheck: true,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    _syncInstitutionAndGrade();
    final end = addMinutesToHhmm(
      normalizeHhmm(_startTime.text.trim()),
      _durationMinutes,
    );
    const gap = SizedBox(height: 8);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<String>(
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          style: _softSegmentStyle,
          segments: const [
            ButtonSegment(value: 'regular', label: Text('正式课')),
            ButtonSegment(value: 'trial', label: Text('试听课（40 分钟）')),
          ],
          selected: {_lessonKind},
          onSelectionChanged: (value) => setState(() => _lessonKind = value.first),
        ),
        gap,
        if (_lessonKind == 'trial') ...[
          TextField(
            controller: _studentName,
            style: const TextStyle(fontSize: 12),
            decoration: const InputDecoration(labelText: '试听学生姓名'),
            onTap: () {
              final text = _studentName.text;
              if (text.isEmpty) return;
              _studentName.selection = TextSelection(
                baseOffset: 0,
                extentOffset: text.length,
              );
            },
          ),
          gap,
          SegmentedButton<String>(
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            style: _softSegmentStyle,
            segments: const [
              ButtonSegment(value: trialKindNewSign, label: Text('新签')),
              ButtonSegment(value: trialKindExpand, label: Text('扩科')),
            ],
            selected: {_trialKind},
            onSelectionChanged: (value) => setState(() => _trialKind = value.first),
          ),
          gap,
          _halfRow(
            _institutionDropdown(),
            _gradeDropdown(),
          ),
          gap,
          AppDateField(
            label: '试听日期',
            value: _trialDate.text,
            hint: '点击打开日历',
            onChanged: (value) => setState(() => _trialDate.text = value),
          ),
          gap,
          AppTimeField(
            label: '试听时间',
            value: _trialTime.text,
            onChanged: (value) => setState(() => _trialTime.text = value),
          ),
          gap,
          TextField(
            controller: _trialNotes,
            style: const TextStyle(fontSize: 12),
            decoration: const InputDecoration(labelText: '备注（可选）'),
          ),
        ] else ...[
          SegmentedButton<String>(
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            style: _softSegmentStyle,
            segments: const [
              ButtonSegment(value: 'new', label: Text('新建学生')),
              ButtonSegment(value: 'existing', label: Text('已有学生')),
            ],
            selected: {_mode},
            onSelectionChanged: (value) => setState(() => _mode = value.first),
          ),
          gap,
          if (_mode == 'existing')
            _StudentSearchField(
              key: ValueKey('existing-$_studentFieldGeneration'),
              students: _students,
              selectedId: _existingClassId,
              onSelected: _applyExistingStudent,
            )
          else
            _halfRow(
              _StudentSearchField(
                key: ValueKey('new-name-$_studentFieldGeneration'),
                students: _students,
                selectedId: null,
                allowFreeText: true,
                nameController: _studentName,
                onSelected: _applyExistingStudent,
              ),
              TextField(
                controller: _subject,
                style: const TextStyle(fontSize: 12),
                decoration: const InputDecoration(labelText: '科目'),
              ),
            ),
          gap,
          _halfRow(_institutionDropdown(), _gradeDropdown()),
          gap,
          DropdownButtonFormField<TutoringRecurrence>(
            isExpanded: true,
            isDense: true,
            value: _recurrence,
            decoration: const InputDecoration(labelText: '周期'),
            style: const TextStyle(fontSize: 13, color: Color(0xFF0F172A)),
            items: const [
              DropdownMenuItem(value: TutoringRecurrence.weekly, child: Text('每周')),
              DropdownMenuItem(value: TutoringRecurrence.biweekly, child: Text('每两周')),
              DropdownMenuItem(value: TutoringRecurrence.dates, child: Text('指定日期')),
              DropdownMenuItem(value: TutoringRecurrence.once, child: Text('临时 · 单次')),
            ],
            onChanged: (value) {
              setState(() {
                _recurrence = value ?? TutoringRecurrence.once;
                if (_recurrence == TutoringRecurrence.dates &&
                    _selectedDates.isEmpty &&
                    _effectiveFrom.text.trim().isNotEmpty) {
                  _selectedDates = [_effectiveFrom.text.trim()];
                }
              });
            },
          ),
          gap,
          if (_recurrence == TutoringRecurrence.dates)
            ScheduleDatesField(
              value: _selectedDates,
              holidaysForYear: widget.holidaysForYear,
              onChanged: (value) => setState(() => _selectedDates = value),
            )
          else
            AppDateField(
              label: '生效日期',
              value: _effectiveFrom.text,
              hint: '点击打开日历',
              onChanged: (value) => setState(() => _effectiveFrom.text = value),
            ),
          if (_recurrence == TutoringRecurrence.weekly ||
              _recurrence == TutoringRecurrence.biweekly) ...[
            gap,
            AppDateField(
              label: '截止日期（可空=长期）',
              value: _effectiveTo.text,
              hint: '不选表示长期',
              allowEmpty: true,
              onChanged: (value) => setState(() => _effectiveTo.text = value),
            ),
          ],
          gap,
          AppTimeField(
            label: '开始时间',
            value: _startTime.text,
            onChanged: (value) => setState(() => _startTime.text = value),
          ),
          gap,
          LessonDurationField(
            presets: presetsForInstitutionId(
              _mode == 'existing'
                  ? _students
                      .where((item) => item.id == _existingClassId)
                      .map((item) => item.institutionId)
                      .firstOrNull
                  : _institutionId,
              _institutions,
            ),
            valueMinutes: _durationMinutes,
            onChanged: (value) => setState(() => _durationMinutes = value),
          ),
          const SizedBox(height: 6),
          Text(
            '结束时间 $end（由开始+时长自动计算）',
            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
          ),
        ],
      ],
    );
  }

  Widget _halfRow(Widget left, Widget right) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 8),
        Expanded(child: right),
      ],
    );
  }

  Widget _institutionDropdown() {
    return DropdownButtonFormField<String>(
      isExpanded: true,
      isDense: true,
      value: _institutions.any((item) => item.id == _institutionId)
          ? _institutionId
          : null,
      hint: const Text('请选择', style: TextStyle(fontSize: 12)),
      decoration: const InputDecoration(labelText: '机构'),
      style: const TextStyle(fontSize: 12, color: Color(0xFF0F172A)),
      items: [
        for (final item in _institutions)
          DropdownMenuItem(
            value: item.id,
            child: Text(
              formatInstitutionLabel(item),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) =>
          setState(() => _institutionId = value ?? defaultInstitutionId),
    );
  }

  Widget _gradeDropdown() {
    final grades = gradeOptionsForInstitution(_institutionId, _institutions);
    return DropdownButtonFormField<String>(
      isExpanded: true,
      isDense: true,
      value: grades.any((item) => item.value == _gradeLevel) ? _gradeLevel : null,
      hint: const Text('请选择', style: TextStyle(fontSize: 12)),
      decoration: const InputDecoration(labelText: '年级'),
      style: const TextStyle(fontSize: 12, color: Color(0xFF0F172A)),
      items: [
        for (final item in grades)
          DropdownMenuItem(value: item.value, child: Text(item.label)),
      ],
      onChanged: (value) => setState(() => _gradeLevel = value ?? _gradeLevel),
    );
  }
}

class _TutoringQuickMemory {
  Map<String,dynamic> toJson()=>{
    'lessonKind':lessonKind,'mode':mode,'existingClassId':existingClassId,'studentName':studentName,
    'subject':subject,'gradeLevel':gradeLevel,'institutionId':institutionId,'recurrence':recurrence.index,
    'selectedDates':selectedDates,'durationMinutes':durationMinutes,'startTime':startTime,
    'effectiveFrom':effectiveFrom,'effectiveTo':effectiveTo,'trialDate':trialDate,'trialTime':trialTime,
    'trialNotes':trialNotes,'trialKind':trialKind,
  };
  factory _TutoringQuickMemory.fromJson(Map<String,dynamic> v)=>_TutoringQuickMemory(
    lessonKind:v['lessonKind'] as String,mode:v['mode'] as String,existingClassId:v['existingClassId'] as String?,
    studentName:v['studentName'] as String,subject:v['subject'] as String,gradeLevel:v['gradeLevel'] as String,
    institutionId:v['institutionId'] as String,recurrence:TutoringRecurrence.values[(v['recurrence'] as int).clamp(0,TutoringRecurrence.values.length-1)],
    selectedDates:List<String>.from(v['selectedDates'] as List),durationMinutes:v['durationMinutes'] as int,
    startTime:v['startTime'] as String,effectiveFrom:v['effectiveFrom'] as String,effectiveTo:v['effectiveTo'] as String,
    trialDate:v['trialDate'] as String,trialTime:v['trialTime'] as String,trialNotes:v['trialNotes'] as String,trialKind:v['trialKind'] as String);
  const _TutoringQuickMemory({
    required this.lessonKind,
    required this.mode,
    this.existingClassId,
    required this.studentName,
    required this.subject,
    required this.gradeLevel,
    required this.institutionId,
    required this.recurrence,
    required this.selectedDates,
    required this.durationMinutes,
    required this.startTime,
    required this.effectiveFrom,
    required this.effectiveTo,
    required this.trialDate,
    required this.trialTime,
    required this.trialNotes,
    this.trialKind = trialKindNewSign,
  });

  final String lessonKind;
  final String mode;
  final String? existingClassId;
  final String studentName;
  final String subject;
  final String gradeLevel;
  final String institutionId;
  final TutoringRecurrence recurrence;
  final List<String> selectedDates;
  final int durationMinutes;
  final String startTime;
  final String effectiveFrom;
  final String effectiveTo;
  final String trialDate;
  final String trialTime;
  final String trialNotes;
  final String trialKind;

  _TutoringQuickMemory withoutStudent() {
    return _TutoringQuickMemory(
      lessonKind: lessonKind,
      mode: mode,
      existingClassId: null,
      studentName: '',
      subject: subject,
      gradeLevel: gradeLevel,
      institutionId: institutionId,
      recurrence: recurrence,
      selectedDates: selectedDates,
      durationMinutes: durationMinutes,
      startTime: startTime,
      effectiveFrom: effectiveFrom,
      effectiveTo: effectiveTo,
      trialDate: trialDate,
      trialTime: trialTime,
      trialNotes: trialNotes,
      trialKind: trialKind,
    );
  }
}

class _SoftChip extends StatelessWidget {
  const _SoftChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? _softFill : _chipIdle,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? _softInk : _inkMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _StudentSearchField extends StatefulWidget {
  const _StudentSearchField({
    super.key,
    required this.students,
    required this.onSelected,
    this.selectedId,
    this.allowFreeText = false,
    this.nameController,
  });

  final List<TutoringClass> students;
  final ValueChanged<TutoringClass> onSelected;
  final String? selectedId;
  final bool allowFreeText;
  final TextEditingController? nameController;

  @override
  State<_StudentSearchField> createState() => _StudentSearchFieldState();
}

class _StudentSearchFieldState extends State<_StudentSearchField> {
  String _labelOf(TutoringClass item) {
    final subject = item.subject.trim();
    return subject.isEmpty ? item.name : '${item.name}  $subject';
  }

  void _selectAll(TextEditingController controller) {
    final text = controller.text;
    if (text.isEmpty) return;
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    TutoringClass? selected;
    for (final item in widget.students) {
      if (item.id == widget.selectedId) {
        selected = item;
        break;
      }
    }
    final initial = widget.allowFreeText
        ? (widget.nameController?.text ?? '')
        : (selected == null ? '' : _labelOf(selected));
    return Autocomplete<TutoringClass>(
      initialValue: TextEditingValue(text: initial),
      displayStringForOption: _labelOf,
      optionsBuilder: (value) {
        return [
          for (final item in widget.students)
            if (studentMatchesKeyword(
              name: item.name,
              subject: item.subject,
              query: value.text,
            ))
              item,
        ];
      },
      onSelected: widget.onSelected,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        return TextField(
          controller: controller,
          focusNode: focusNode,
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            labelText: '学生姓名',
            hintText: '搜索姓名 / 科目 / 拼音',
            prefixIcon: Icon(Icons.search, size: 16),
            prefixIconConstraints: BoxConstraints(minWidth: 28, minHeight: 28),
          ),
          onChanged: (value) {
            if (widget.nameController != null &&
                widget.nameController!.text != value) {
              widget.nameController!.text = value;
            }
          },
          onTap: () => _selectAll(controller),
          onSubmitted: (_) => onFieldSubmitted(),
        );
      },
      optionsViewBuilder: (context, onSelectedOption, options) {
        final opts = options.toList();
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200, minWidth: 180),
              child: opts.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(10),
                      child: Text('无匹配学生', style: TextStyle(fontSize: 12)),
                    )
                  : ListView(
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      children: [
                        for (final item in opts)
                          ListTile(
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            title: Text(
                              _labelOf(item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                            onTap: () => onSelectedOption(item),
                          ),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}


