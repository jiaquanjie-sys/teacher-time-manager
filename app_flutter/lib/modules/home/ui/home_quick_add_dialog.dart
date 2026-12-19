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
import 'package:teacher_time_manager/domain/models/user_preferences.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';
import 'package:teacher_time_manager/domain/services/home_undo_stack.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/student_search.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/home/ui/common_tasks_panel.dart';
import 'package:teacher_time_manager/modules/home/ui/custom_task_form_dialog.dart';
import 'package:teacher_time_manager/modules/home/ui/quick_card_style.dart';
import 'package:teacher_time_manager/modules/home/ui/schedule_dates_picker.dart';
import 'package:teacher_time_manager/app/workspace_write_gate.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/lesson_duration_field.dart';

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
  var _showCommonTasks = false;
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
        !await ensureWorkspaceCanWrite(context: context, access: services.access, onDenied: services.onWriteDenied)) {
      return;
    }
    if (!mounted) return;
    if (_tab == 0) {
      final editor = _tutorKey.currentState;
      // 试听仍要先有机构。正式课可以给已有的自定义时薪学生排课，
      // 零机构时也可以直接新建自定义时薪学生，不再先弹出加入机构。
      if (editor != null && editor.lessonKind == 'trial') {
        final allowed =
            await ensureRulesOnboarding(context, widget.tutoring.repo.db);
        if (!allowed || !mounted) return;
      }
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
                    salaryAmount: draft.salaryAmount,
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
                    salaryAmount: draft.salaryAmount,
                  );
                }
              },
            ),
          );
        }
      }
      if (!mounted) return;
      widget.onSaved();
      final trialNotice = _tab == 0 && _tutorKey.currentState?.lessonKind == 'trial'
          ? _tutorKey.currentState!.trialSavedMessage(widget.tutoring)
          : null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trialNotice ?? (_tab == 0 ? '排课已保存，可继续添加' : '任务已保存，可继续添加'))),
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
    final palette = QuickPalette(theme);
    final radius = BorderRadius.circular(8);
    final compact = theme.copyWith(
      visualDensity: VisualDensity.compact,
      iconTheme: IconThemeData(color: palette.muted, size: 18),
      textTheme: theme.textTheme.copyWith(
        bodyLarge: theme.textTheme.bodyLarge?.copyWith(fontSize: 13, height: 1.2, color: palette.ink),
        bodyMedium: theme.textTheme.bodyMedium?.copyWith(fontSize: 13, height: 1.2, color: palette.ink),
        bodySmall: theme.textTheme.bodySmall?.copyWith(fontSize: 11, height: 1.2, color: palette.muted),
        titleMedium: theme.textTheme.titleMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: palette.ink),
        labelLarge: theme.textTheme.labelLarge?.copyWith(fontSize: 12, color: palette.ink),
        labelMedium: theme.textTheme.labelMedium?.copyWith(fontSize: 12, color: palette.ink),
      ),
      chipTheme: theme.chipTheme.copyWith(
        labelStyle: TextStyle(fontSize: 12, color: palette.ink, fontWeight: FontWeight.w600),
        secondaryLabelStyle: TextStyle(fontSize: 12, color: palette.ink),
        backgroundColor: palette.fieldFill,
        selectedColor: palette.softFill,
        side: BorderSide(color: palette.border),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: palette.fieldFill,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        labelStyle: TextStyle(fontSize: 12, color: palette.muted),
        floatingLabelStyle: TextStyle(fontSize: 12, color: palette.accentOn(palette.card)),
        hintStyle: TextStyle(fontSize: 12, color: palette.muted),
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: palette.border)),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: palette.border)),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: palette.accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: palette.error)),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: palette.error, width: 1.4),
        ),
      ),
    );
    // 悬浮层必须不透明，否则侧栏下层内容会透出来叠在一起。
    final opaqueCard = Color.alphaBlend(
      palette.card,
      theme.brightness == Brightness.dark
          ? const Color(0xFF1E293B)
          : const Color(0xFFFFFFFF),
    );
    return Stack(
      children: [
        Card(
          margin: EdgeInsets.zero,
          elevation: 10,
          shadowColor: Colors.black.withValues(alpha: 0.18),
          color: opaqueCard,
          surfaceTintColor: Colors.transparent,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: palette.border.withValues(alpha: 0.9)),
          ),
          child: Theme(
            data: compact.copyWith(cardColor: opaqueCard),
            child: ColoredBox(
              color: opaqueCard,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _QuickTab(
                          label: '排课',
                          icon: Icons.calendar_view_week_outlined,
                          selected: _tab == 0,
                          onTap: () => setState(() {
                            _tab = 0;
                            _showCommonTasks = false;
                            HomeQuickAddDialog.lastTab = 0;
                          }),
                        ),
                        const SizedBox(width: 4),
                        _QuickTab(
                          label: '任务',
                          icon: Icons.task_alt,
                          selected: _tab == 1,
                          onTap: () => setState(() {
                            _tab = 1;
                            HomeQuickAddDialog.lastTab = 1;
                          }),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: '关闭',
                          visualDensity: VisualDensity.compact,
                          onPressed: _saving ? null : widget.onClose,
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: palette.border),
                  if (_tab == 1)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Material(
                        color: palette.fieldFill,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(() => _showCommonTasks = true),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.bolt_outlined,
                                    size: 18, color: palette.accent),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '常用任务',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: palette.ink,
                                    ),
                                  ),
                                ),
                                Text(
                                  '管理 / 拖到周视图',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: palette.muted,
                                  ),
                                ),
                                Icon(Icons.chevron_right,
                                    size: 18, color: palette.muted),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: Text(
                        _error!,
                        style: TextStyle(color: palette.error, fontSize: 12),
                      ),
                    ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      child: _tab == 0
                          ? _TutoringQuickForm(
                              key: _tutorKey,
                              tutoring: widget.tutoring,
                              clock: widget.clock,
                              holidaysForYear: widget.holidaysForYear,
                            )
                          : CustomTaskFormEditor(
                              key: _customKey,
                              service: widget.customTasks,
                              typeLabels: widget.typeLabels,
                              clock: widget.clock,
                              holidaysForYear: widget.holidaysForYear,
                              rememberDraft: true,
                              onChanged: () => setState(() {}),
                              onOpenCommonTasks: () =>
                                  setState(() => _showCommonTasks = true),
                            ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 12, 10),
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: _saving ? null : widget.onClose,
                          child: const Text('取消'),
                        ),
                        const Spacer(),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 10,
                            ),
                          ),
                          onPressed: _saving ? null : _save,
                          child: Text(_saveLabel),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_showCommonTasks && _tab == 1)
          Positioned.fill(
            child: CommonTasksPanel(
              service: widget.customTasks,
              onClose: () => setState(() => _showCommonTasks = false),
              onChanged: () => setState(() {}),
            ),
          ),
      ],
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
  late final TextEditingController _customRate;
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
  final _studentFieldGeneration = 0;

  List<TutoringClass> get _students => widget.tutoring.listActiveStudents();
  List<SalaryInstitution> get _institutions => RulesInstitutionService.pickableInstitutions(widget.tutoring.repo);
  List<SalaryInstitution> get _newStudentInstitutions =>
      RulesInstitutionService.usableForNewStudents(widget.tutoring.repo);
  bool get createsNewStudent => _lessonKind != 'trial' && _mode == 'new';
  String get lessonKind => _lessonKind;

  String trialSavedMessage(TutoringService tutoring) {
    var startHour = defaultAgendaGridStartHour;
    var endHour = defaultAgendaGridEndHour;
    try {
      final rows = tutoring.repo.db.select(
        'SELECT agenda_grid_start_hour, agenda_grid_end_hour FROM user_preferences LIMIT 1',
      );
      if (rows.isNotEmpty) {
        startHour = (rows.first['agenda_grid_start_hour'] as int?) ?? startHour;
        endHour = (rows.first['agenda_grid_end_hour'] as int?) ?? endHour;
      }
    } catch (_) {}
    final date = _trialDate.text.trim();
    final time = _trialTime.text.trim();
    final parsed = DateTime.tryParse(combineLocalDateAndTime(date, time));
    final reason = parsed == null
        ? null
        : outsideGridReason(
            startLocal: parsed.toLocal(),
            durationMinutes: trialDurationMinutes,
            gridStartHour: startHour,
            gridEndHour: endHour,
          );
    final when = '$date $time';
    return reason == null ? '试听已保存：$when' : '试听已保存：$when。$reason';
  }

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
    _customRate = TextEditingController();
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
    _customRate.dispose();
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
      final usable = _newStudentInstitutions;
      if (usable.isEmpty) {
        final parsed = parseCustomHourlyRateText(_customRate.text);
        if (parsed.error != null) throw AppException(parsed.error!);
        classId = tutoring
            .upsertStudent(
              name: _studentName.text.trim(),
              subject: _subject.text.trim(),
              gradeLevel: _gradeLevel,
              customHourlyRate: parsed.value,
              defaultDurationMinutes: _durationMinutes,
            )
            .id;
      } else {
        var institutionId = _institutionId;
        if (!usable.any((item) => item.id == institutionId)) {
          if (usable.length == 1) {
            institutionId = usable.single.id;
          } else {
            throw const AppException(newStudentChooseRulesInstitutionMessage);
          }
        }
        classId = tutoring
            .upsertStudent(
              name: _studentName.text.trim(),
              subject: _subject.text.trim(),
              gradeLevel: _gradeLevel,
              institutionId: institutionId,
              defaultDurationMinutes: _durationMinutes,
            )
            .id;
      }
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
    final palette = QuickPalette(Theme.of(context));
    const gap = SizedBox(height: 8);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 240;
        final courseFields = _lessonKind == 'trial'
            ? _trialCourseFields(palette, wide)
            : _regularCourseFields(palette, wide);
        final timeFields = _lessonKind == 'trial'
            ? _trialTimeFields(palette)
            : _regularTimeFields(palette, end);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _QuickSection(
              index: '01',
              icon: Icons.menu_book_outlined,
              title: '课程信息',
            ),
            _lessonKindSwitch(),
            gap,
            ...courseFields,
            const SizedBox(height: 4),
            _QuickSection(
              index: '02',
              icon: Icons.calendar_today_outlined,
              title: '时间安排',
            ),
            ...timeFields,
          ],
        );
      },
    );
  }

  List<Widget> _regularCourseFields(QuickPalette palette, bool wide) {
    const gap = SizedBox(height: 8);
    final name = _labeled(
      palette,
      icon: Icons.person_outline,
      label: '学生姓名',
      child: _StudentSearchField(
        key: ValueKey('$_mode-$_studentFieldGeneration'),
        students: _students,
        selectedId: _mode == 'existing' ? _existingClassId : null,
        allowFreeText: _mode != 'existing',
        nameController: _mode == 'existing' ? null : _studentName,
        onSelected: _applyExistingStudent,
      ),
    );
    return [
      _studentModeRow(palette),
      gap,
      _pair(
        wide,
        name,
        _labeled(
          palette,
          icon: createsNewStudent && _newStudentInstitutions.isEmpty
              ? Icons.payments_outlined
              : Icons.apartment_outlined,
          label: createsNewStudent && _newStudentInstitutions.isEmpty
              ? '自定义时薪'
              : '机构',
          child: _institutionDropdown(palette),
        ),
      ),
      gap,
      _pair(
        wide,
        _labeled(palette, icon: Icons.trending_up, label: '年级', child: _gradeDropdown(palette)),
        _labeled(palette, icon: Icons.autorenew, label: '周期', child: _recurrenceDropdown(palette)),
      ),
      if (_mode != 'existing') ...[
        gap,
        _labeled(
          palette,
          icon: Icons.menu_book_outlined,
          label: '科目',
          child: TextField(
            controller: _subject,
            style: TextStyle(fontSize: 13, color: palette.ink),
            decoration: const InputDecoration(),
          ),
        ),
      ],
    ];
  }

  List<Widget> _trialCourseFields(QuickPalette palette, bool wide) {
    const gap = SizedBox(height: 8);
    return [
      _labeled(
        palette,
        icon: Icons.person_outline,
        label: '试听学生姓名',
        child: TextField(
          controller: _studentName,
          style: TextStyle(fontSize: 13, color: palette.ink),
          decoration: const InputDecoration(),
          onTap: () {
            final text = _studentName.text;
            if (text.isEmpty) return;
            _studentName.selection = TextSelection(
              baseOffset: 0,
              extentOffset: text.length,
            );
          },
        ),
      ),
      gap,
      _miniModeRow(
        palette,
        label: '类型',
        icon: Icons.headphones_outlined,
        options: [
          (value: trialKindNewSign, icon: Icons.person_add_alt_1_outlined, text: '新签'),
          (value: trialKindExpand, icon: Icons.add_circle_outline, text: '扩科'),
        ],
        selected: _trialKind,
        onSelected: (value) => setState(() => _trialKind = value),
      ),
      gap,
      _pair(
        wide,
        _labeled(palette, icon: Icons.apartment_outlined, label: '机构', child: _institutionDropdown(palette)),
        _labeled(palette, icon: Icons.trending_up, label: '年级', child: _gradeDropdown(palette)),
      ),
    ];
  }

  List<Widget> _regularTimeFields(QuickPalette palette, String end) {
    const gap = SizedBox(height: 8);
    final start = _labeled(
      palette,
      icon: Icons.schedule,
      label: '开始时间',
      child: AppTimeField(
        label: '',
        compact: true,
        value: _startTime.text,
        onChanged: (value) => setState(() => _startTime.text = value),
      ),
    );
    final finish = _computedEnd(palette, end);
    return [
      if (_recurrence == TutoringRecurrence.dates)
        ScheduleDatesField(
          value: _selectedDates,
          holidaysForYear: widget.holidaysForYear,
          onChanged: (value) => setState(() => _selectedDates = value),
        )
      else
        _labeled(
          palette,
          icon: Icons.event_outlined,
          label: '生效日期',
          child: AppDateField(
            label: '',
            compact: true,
            value: _effectiveFrom.text,
            onChanged: (value) => setState(() => _effectiveFrom.text = value),
          ),
        ),
      if (_recurrence == TutoringRecurrence.weekly ||
          _recurrence == TutoringRecurrence.biweekly) ...[
        gap,
        _labeled(
          palette,
          icon: Icons.event_busy_outlined,
          label: '截止日期',
          child: AppDateField(
            label: '',
            compact: true,
            value: _effectiveTo.text,
            allowEmpty: true,
            onChanged: (value) => setState(() => _effectiveTo.text = value),
          ),
        ),
      ],
      gap,
      // 侧栏较窄时也尽量并排：开始在左、预计结束在右，避免叠盖。
      LayoutBuilder(
        builder: (context, constraints) {
          final sideBySide = constraints.maxWidth >= 220;
          if (!sideBySide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [start, gap, finish],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(flex: 5, child: start),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Icon(Icons.arrow_forward, size: 14, color: palette.accent),
              ),
              Flexible(flex: 4, child: finish),
            ],
          );
        },
      ),
      gap,
      _durationBlock(palette),
    ];
  }

  List<Widget> _trialTimeFields(QuickPalette palette) {
    const gap = SizedBox(height: 8);
    final date = _labeled(
      palette,
      icon: Icons.event_outlined,
      label: '试听日期',
      child: AppDateField(
        label: '',
        compact: true,
        value: _trialDate.text,
        onChanged: (value) => setState(() => _trialDate.text = value),
      ),
    );
    final time = _labeled(
      palette,
      icon: Icons.schedule,
      label: '试听时间',
      child: AppTimeField(
        label: '',
        compact: true,
        value: _trialTime.text,
        onChanged: (value) => setState(() => _trialTime.text = value),
      ),
    );
    return [
      date,
      gap,
      time,
      gap,
      _labeled(
        palette,
        icon: Icons.notes_outlined,
        label: '备注（可选）',
        child: TextField(
          controller: _trialNotes,
          style: TextStyle(fontSize: 13, color: palette.ink),
          decoration: const InputDecoration(),
        ),
      ),
    ];
  }

  Widget _lessonKindSwitch() {
    return Row(
      children: [
        Expanded(
          child: QuickSolidChoice(
            selected: _lessonKind == 'regular',
            icon: Icons.school_outlined,
            label: '正式课',
            onTap: () => setState(() => _lessonKind = 'regular'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: QuickSolidChoice(
            selected: _lessonKind == 'trial',
            icon: Icons.headphones_outlined,
            label: '试听课  40 分钟',
            onTap: () => setState(() => _lessonKind = 'trial'),
          ),
        ),
      ],
    );
  }

  Widget _studentModeRow(QuickPalette palette) {
    return _miniModeRow(
      palette,
      label: '学生',
      icon: Icons.person_outline,
      options: [
        (value: 'new', icon: Icons.add_circle_outline, text: '新建学生'),
        (value: 'existing', icon: Icons.people_outline, text: '已有学生'),
      ],
      selected: _mode,
      onSelected: (value) => setState(() => _mode = value),
    );
  }

  Widget _miniModeRow(
    QuickPalette palette, {
    required String label,
    required IconData icon,
    required List<({String value, IconData icon, String text})> options,
    required String selected,
    required ValueChanged<String> onSelected,
  }) {
    return Row(
      children: [
        Icon(icon, size: 15, color: palette.accent),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.ink)),
        const SizedBox(width: 8),
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final option in options)
                _SoftChoice(
                  selected: selected == option.value,
                  icon: option.icon,
                  label: option.text,
                  onTap: () => onSelected(option.value),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _durationBlock(QuickPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.hourglass_bottom_outlined, size: 15, color: palette.accent),
            const SizedBox(width: 4),
            Text('课时长度', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.ink)),
            const SizedBox(width: 6),
            Text('分钟', style: TextStyle(fontSize: 11, color: palette.muted)),
          ],
        ),
        const SizedBox(height: 6),
        LessonDurationField(
          label: '',
          showLabel: false,
          appearance: LessonDurationAppearance.solid,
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
      ],
    );
  }

  Widget _computedEnd(QuickPalette palette, String end) {
    final shown = end.trim().isEmpty ? '—' : end;
    final ink = palette.accentOn(palette.softFill);
    return Semantics(
      label: '预计结束 $shown，由开始时间加课时自动计算，不可编辑',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.schedule, size: 15, color: palette.accent),
              const SizedBox(width: 4),
              Text(
                '预计结束',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Container(
            height: 36,
            width: double.infinity,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: palette.softFill,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.softBorder),
            ),
            child: Text(
              shown,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _labeled(
    QuickPalette palette, {
    required IconData icon,
    required String label,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: palette.accent),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.ink),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        child,
      ],
    );
  }

  Widget _pair(bool wide, Widget left, Widget right) {
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          left,
          const SizedBox(height: 8),
          right,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 8),
        Expanded(child: right),
      ],
    );
  }

  Widget _recurrenceDropdown(QuickPalette palette) {
    return DropdownButtonFormField<TutoringRecurrence>(
      isExpanded: true,
      isDense: true,
      value: _recurrence,
      decoration: const InputDecoration(),
      style: TextStyle(fontSize: 13, color: palette.ink),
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
    );
  }

  Widget _institutionDropdown(QuickPalette palette) {
    final choices = createsNewStudent ? _newStudentInstitutions : _institutions;
    if (choices.isEmpty) {
      if (!createsNewStudent) {
        return Align(
          alignment: Alignment.centerLeft,
          child: Text('按学生档案计薪', style: TextStyle(fontSize: 13, color: palette.ink)),
        );
      }
      return TextField(
        controller: _customRate,
        style: TextStyle(fontSize: 13, color: palette.ink),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          hintText: '自定义时薪（元/时），可不加入机构',
        ),
      );
    }
    return DropdownButtonFormField<String>(
      isExpanded: true,
      isDense: true,
      value: choices.any((item) => item.id == _institutionId)
          ? _institutionId
          : null,
      hint: Text('请选择', style: TextStyle(fontSize: 12, color: palette.muted)),
      decoration: const InputDecoration(),
      style: TextStyle(fontSize: 13, color: palette.ink),
      items: [
        for (final item in choices)
          DropdownMenuItem(
            value: item.id,
            child: Text(
              formatInstitutionLabel(item),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) {
        if (value == null) return;
        setState(() => _institutionId = value);
      },
    );
  }

  Widget _gradeDropdown(QuickPalette palette) {
    final grades = gradeOptionsForInstitution(_institutionId, _institutions);
    if (grades.isEmpty) {
      final fallback = gradeOptionsKeepingCurrent(
        options: defaultSystemGradeOptions(),
        currentGrade: _gradeLevel,
      );
      return DropdownButtonFormField<String>(
        isExpanded: true,
        isDense: true,
        value: fallback.any((item) => item.value == _gradeLevel)
            ? _gradeLevel
            : null,
        decoration: const InputDecoration(),
        style: TextStyle(fontSize: 13, color: palette.ink),
        items: [
          for (final item in fallback)
            DropdownMenuItem(value: item.value, child: Text(item.label)),
        ],
        onChanged: (value) => setState(() => _gradeLevel = value ?? _gradeLevel),
      );
    }
    return DropdownButtonFormField<String>(
      isExpanded: true,
      isDense: true,
      value: grades.any((item) => item.value == _gradeLevel) ? _gradeLevel : null,
      hint: Text('请选择', style: TextStyle(fontSize: 12, color: palette.muted)),
      decoration: const InputDecoration(),
      style: TextStyle(fontSize: 13, color: palette.ink),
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

class _QuickTab extends StatelessWidget {
  const _QuickTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    final color = selected ? palette.accentOn(palette.card) : palette.muted;
    final motion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: color),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              AnimatedContainer(
                duration: motion ? Duration.zero : const Duration(milliseconds: 150),
                height: 2,
                width: selected ? 56 : 28,
                decoration: BoxDecoration(
                  color: selected ? palette.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickSection extends StatelessWidget {
  const _QuickSection({
    required this.index,
    required this.icon,
    required this.title,
  });

  final String index;
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    final badgeInk = palette.accentOn(palette.softFill);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: palette.accent),
          const SizedBox(width: 6),
          Text(
            title,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: palette.ink),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: palette.softFill,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              index,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: badgeInk),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Divider(height: 1, color: palette.border)),
        ],
      ),
    );
  }
}

class _SoftChoice extends StatelessWidget {
  const _SoftChoice({
    required this.selected,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final bool selected;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    final ink = selected ? palette.accentOn(palette.softFill) : palette.muted;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? palette.softFill : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(selected ? Icons.check_circle : icon, size: 14, color: ink),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ink),
                ),
              ],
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
        return Semantics(
          label: '学生姓名',
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              hintText: '搜索',
              prefixIcon: Icon(Icons.search, size: 16),
              prefixIconConstraints: BoxConstraints(minWidth: 28, minHeight: 32),
            ),
            onChanged: (value) {
              if (widget.nameController != null &&
                  widget.nameController!.text != value) {
                widget.nameController!.text = value;
              }
            },
            onTap: () => _selectAll(controller),
            onSubmitted: (_) => onFieldSubmitted(),
          ),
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



