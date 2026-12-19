import 'dart:async';
import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;

import 'package:teacher_time_manager/app/app_services.dart';
import 'package:teacher_time_manager/app/appearance_scope.dart';
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/lesson_feedback_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/lesson_feedback.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/custom_fields.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/agenda_conflict_policy.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/schedule_occurrences.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/app/workspace_write_gate.dart';
import 'package:teacher_time_manager/modules/home/ui/schedule_dates_picker.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/custom_field_form.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/institution_salary_panel.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/lesson_duration_field.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/lesson_feedback_dialog.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/student_profile_fields.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/trial_conversion_prompt.dart';

class _TutoringPageData {
  const _TutoringPageData({
    required this.students,
    required this.institutions,
    required this.selectedClassId,
    required this.schedules,
    required this.sessions,
    required this.classlessTrials,
    required this.monthSummary,
    required this.lessonFields,
  });

  final List<TutoringClass> students;
  final List<SalaryInstitution> institutions;
  final String? selectedClassId;
  final List<TutoringSchedule> schedules;
  final List<TutoringSession> sessions;
  final List<TutoringSession> classlessTrials;
  final MonthSalarySummary monthSummary;
  final bool lessonFields;
}

class TutoringPage extends StatefulWidget {
  const TutoringPage({
    super.key,
    required this.database,
    this.clock = const SystemAppClock(),
  });

  final Database database;
  final AppClock clock;

  @override
  State<TutoringPage> createState() => _TutoringPageState();
}

/// 进程内记忆：应用重启后清空；同一会话内切页返回仍保留。
class _TutoringPageSession {
  static String? selectedClassId;
  static final expandedInstitutionKeys = <String>{};
  static final expandedGradeKeys = <String>{};
}

class _TutoringPageState extends State<TutoringPage> {
  late final AgendaRepository _repo;
  late final TutoringService _service;

  var _loading = true;
  String? _error;
  String _toast = '';
  String? _selectedClassId;

  List<TutoringClass> _students = const [];
  List<SalaryInstitution> _institutions = const [];
  List<TutoringSchedule> _schedules = const [];
  List<TutoringSession> _sessions = const [];
  List<TutoringSession> _classlessTrials = const [];
  MonthSalarySummary? _monthSummary;
  bool _lessonFields = false;

  bool get _writesAllowed {
    try {
      assertDatabaseWritable(widget.database);
      return true;
    } catch (_) {
      return false;
    }
  }

  VoidCallback? _writeAction(VoidCallback action) =>
      _writesAllowed ? action : null;

  @override
  void initState() {
    super.initState();
    _repo = AgendaRepository(widget.database, salaryWritePolicy: OfficialSalaryWritePolicy(widget.database));
    _service = TutoringService(_repo, salary: OfficialSalaryOperations(_repo), clock: widget.clock);
    _selectedClassId = _TutoringPageSession.selectedClassId;
    _reload();
  }

  void _setSelectedClassId(String? id) {
    _selectedClassId = id;
    _TutoringPageSession.selectedClassId = id;
  }

  Future<void> _reload() async {
    if (_students.isEmpty && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      ClientPayroll.bind(widget.database);
      final payroll = SalaryComputeCoordinator.of(widget.database);
      if (!payroll.ledgerReady(widget.database)) {
        payroll.requestLedger(widget.database);
      }
      final loaded = runZoned(
        _readTutoringPage,
        zoneValues: {salaryDeferZoneKey: true},
      );
      if (!payroll.ledgerReady(widget.database)) {
        unawaited(payroll.ensureBaseline(widget.database).then((_) {
          if (mounted && payroll.ledgerReady(widget.database)) {
            unawaited(_reload());
          }
        }));
      }
      if (!mounted) return;
      setState(() {
        _students = loaded.students;
        _institutions = loaded.institutions;
        _selectedClassId = loaded.selectedClassId;
        _schedules = loaded.schedules;
        _sessions = loaded.sessions;
        _classlessTrials = loaded.classlessTrials;
        _monthSummary = loaded.monthSummary;
        _lessonFields = loaded.lessonFields;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userErrorMessage(error);
      });
    }
  }

  _TutoringPageData _readTutoringPage() {
    final students = _service.listActiveStudents();
    final institutions = RulesInstitutionService.pickableInstitutions(_repo);
    final selected = _selectedClassId != null &&
            students.any((item) => item.id == _selectedClassId)
        ? _selectedClassId
        : null;
    if (selected != _selectedClassId) {
      _setSelectedClassId(selected);
    }
    final schedules = selected == null
        ? <TutoringSchedule>[]
        : _repo.listSchedules(classId: selected);
    final sessions = selected == null
        ? <TutoringSession>[]
        : _repo.listSessions(classId: selected);
    final classlessTrials = _repo
        .listSessions()
        .where((item) =>
            item.lessonType == LessonType.trial && item.classId.isEmpty)
        .toList();
    final month = _service.loadMonthSummary();
    final fieldService = CustomFieldService(widget.database);
    final lessonFields = selected != null &&
        fieldService.supported &&
        fieldService
            .declsFor(students.firstWhere((s) => s.id == selected).institutionId, 'lesson')
            .isNotEmpty;
    return _TutoringPageData(
      students: students,
      institutions: institutions,
      selectedClassId: selected,
      schedules: schedules,
      sessions: sessions,
      classlessTrials: classlessTrials,
      monthSummary: month,
      lessonFields: lessonFields,
    );
  }

  Future<void> _openFeedback(TutoringSession session) async {
    final services = AppServicesScope.maybeOf(context);
    if (services == null) return;
    final klass = _repo.classById(session.classId);
    await showLessonFeedbackDialog(
      context: context,
      repo: LessonFeedbackRepository(widget.database),
      settings: UserSettingsRepository(widget.database),
      curriculum: services.curriculum,
      compose: LessonFeedbackComposeContext(
        sessionId: session.id,
        studentName: klass?.name ?? session.classId,
        subject: klass?.subject ?? '',
        classId: session.classId,
        gradeLevel: klass?.gradeLevel ?? '',
        textbookVersion:
            klass?.textbookVersionPreset ?? klass?.textbookVersionCustom ?? '',
        classTime: formatLessonFeedbackClassTime(
          scheduledAt: session.scheduledAt,
          actualStart: session.actualStart,
          actualEnd: session.actualEnd,
          durationMinutes: session.durationMinutes,
        ),
      ),
      clock: widget.clock,
    );
  }

  Future<void> _offerFeedback(TutoringSession session) async {
    // 记课后暂不弹出课后反馈。需要时仍可从课次里手动撰写。
  }

  void _showToast(String message) {
    setState(() => _toast = message);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (!mounted) return;
      if (_toast == message) setState(() => _toast = '');
    });
  }

  TutoringClass? get _selected => _students.cast<TutoringClass?>().firstWhere(
        (item) => item?.id == _selectedClassId,
        orElse: () => null,
      );

  /// 新账号录入第一位学生或第一节课前先加入机构（第九节第五部分）；已有机构时不打扰。
  Future<bool> _ensureInstitution() async {
    if (!RulesInstitutionService.needsOnboarding(widget.database)) return true;
    final ready = await ensureRulesOnboarding(context, widget.database);
    await _reload();
    return ready;
  }

  Future<void> _openStudentForm({TutoringClass? existing}) async {
    if (!mounted) return;
    final institutions = existing == null
        ? RulesInstitutionService.usableForNewStudents(_service.repo)
        : _institutions;
    final result = await showDialog<_StudentFormResult>(
      context: context,
      builder: (context) => _StudentFormDialog(
        institutions: institutions,
        existing: existing,
        database: widget.database,
      ),
    );
    if (result == null) return;
    try {
      final saved = _service.upsertStudent(
        id: existing?.id,
        name: result.name,
        subject: result.subject,
        gradeLevel: result.gradeLevel,
        customHourlyRate: result.customHourlyRate,
        institutionId: result.institutionId,
        defaultDurationMinutes: existing?.defaultDurationMinutes ?? 60,
        textbookVersionPreset: result.profile.textbookVersionPreset,
        textbookVersionCustom: result.profile.textbookVersionCustom,
        academicPerformance: result.profile.academicPerformance,
        schoolProgress: result.profile.schoolProgress,
      );
      if (result.fields != null) {
        CustomFieldService(widget.database).save('student', saved.id, result.fields!);
      }
      _setSelectedClassId(saved.id);
      _showToast(existing == null ? '已新建学生' : '已保存学生');
      await _reload();
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  Future<void> _deleteStudent(TutoringClass student) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除学生'),
        content: Text(
          '确认删除「${student.name}」？\n'
          '已记课完成的课程和金额会保留；未完成的排课将被清除。\n'
          '若已经没有其他已记课课程，未结算的转化奖励会去掉，薪资随之变动。',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      _service.deleteStudent(student.id);
      if (_selectedClassId == student.id) _setSelectedClassId(null);
      _showToast('已删除学生');
      await _reload();
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  Future<void> _openScheduleForm({TutoringSchedule? existing}) async {
    final student = _selected;
    if (student == null) {
      _showToast('请先选择学生');
      return;
    }
    final result = await showDialog<_ScheduleFormResult>(
      context: context,
      builder: (context) => _ScheduleFormDialog(
        existing: existing,
        holidaysForYear: _repo.listPublicHolidays,
        durationPresets: presetsForInstitutionId(
          student.institutionId,
          _institutions,
        ),
        initialDurationMinutes:
            existing == null ? student.defaultDurationMinutes : null,
      ),
    );
    if (result == null) return;
    await _saveSchedule(
      existingId: existing?.id,
      classId: student.id,
      result: result,
    );
  }

  Future<void> _saveSchedule({
    String? existingId,
    required String classId,
    required _ScheduleFormResult result,
    bool skipSchoolCheck = false,
  }) async {
    final services = AppServicesScope.maybeOf(context);
    if (services != null &&
        !await ensureWorkspaceCanWrite(
            context: context, access: services.access, onDenied: services.onWriteDenied)) {
      return;
    }
    try {
      _service.upsertSchedule(
        id: existingId,
        classId: classId,
        startTime: result.startTime,
        endTime: result.endTime,
        effectiveFrom: result.effectiveFrom,
        effectiveTo: result.effectiveTo,
        recurrence: result.recurrence,
        selectedDates: result.selectedDates,
        skipSchoolCheck: skipSchoolCheck,
      );
      _showToast(
        skipSchoolCheck
            ? '排课已保存（已跳过学校课冲突检测）'
            : (existingId == null ? '已添加排课' : '已更新排课'),
      );
      await _reload();
    } catch (error) {
      if (!skipSchoolCheck && error is AppException && error.code == 'T-003') {
        if (AgendaConflictPolicy.strict) {
          _showToast(
            error.message.isEmpty ? '该时段与已有课程时间冲突，严格模式下不允许排课' : error.message,
          );
          return;
        }
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('时间冲突'),
            content: Text(
              error.message.isEmpty
                  ? '该时段与已有课程存在硬冲突，确认仍要保存辅导排课？'
                  : '以下时段存在冲突：\n\n${error.message}\n\n确认仍要保存辅导排课？',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('仍要保存'),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          await _saveSchedule(
            existingId: existingId,
            classId: classId,
            result: result,
            skipSchoolCheck: true,
          );
        }
        return;
      }
      _showToast(userErrorMessage(error));
    }
  }

  Future<void> _openQuickLesson() async {
    if (!mounted) return;
    final result = await showDialog<_QuickLessonResult>(
      context: context,
      builder: (context) => _QuickLessonDialog(
        students: _students,
        institutions: _institutions,
        newStudentInstitutions:
            RulesInstitutionService.usableForNewStudents(_service.repo),
        database: widget.database,
      ),
    );
    if (result == null) return;
    try {
      final classId = result.existingClassId ??
          _service
              .upsertStudent(
                name: result.studentName!,
                subject: result.subject ?? '',
                gradeLevel: result.gradeLevel!,
                institutionId: result.institutionId,
                customHourlyRate: result.customHourlyRate,
              )
              .id;
      _setSelectedClassId(classId);
      await _saveSchedule(
        classId: classId,
        result: _ScheduleFormResult(
          startTime: result.startTime,
          endTime: result.endTime,
          effectiveFrom: result.effectiveFrom,
          effectiveTo: null,
          recurrence: result.recurrence,
          selectedDates: const [],
        ),
      );
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  Future<void> _openTrialForm() async {
    if (!await _ensureInstitution() || !mounted) return;
    final result = await showDialog<_TrialFormResult>(
      context: context,
      builder: (context) => _TrialFormDialog(institutions: _institutions),
    );
    if (result == null) return;
    try {
      final session = _service.recordTrialSession(
        studentName: result.studentName,
        gradeLevel: result.gradeLevel,
        scheduledAt: result.scheduledAt,
        notes: result.notes,
        institutionId: result.institutionId,
        gradeLabel: result.gradeLabel,
        trialKind: result.trialKind,
      );
      _showToast(
        session.status == TutoringSessionStatus.completed ? '已记录试听课' : '已安排试听课',
      );
      await _reload();
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  Future<void> _openSessionForm({bool noShow = false}) async {
    final student = _selected;
    if (student == null) {
      _showToast('请先选择学生');
      return;
    }
    final fields = CustomFieldOwnerEditor.forInstitution(
        widget.database, student.institutionId, 'lesson', null);
    final result = await showDialog<_SessionFormResult>(
      context: context,
      builder: (context) => _SessionFormDialog(noShow: noShow, fields: fields),
    );
    fields?.dispose();
    if (!mounted || result == null) return;
    TutoringSession? session;
    try {
      session = _service.recordSession(
        noShow: noShow,
        classId: student.id,
        scheduledAt: result.startIso,
        actualStart: result.startIso,
        actualEnd: result.endIso,
        status: TutoringSessionStatus.completed,
        durationMinutes: result.durationMinutes,
        notes: result.notes,
      );
      if (result.fields != null) {
        CustomFieldService(widget.database).save('lesson', session.id, result.fields!);
      }
      ClientPayroll.schedule(widget.database);
      _showToast(noShow ? '已记录鸽子课（学生未出勤）' : '已记课');
      await _reload();
      if (!noShow) await _offerFeedback(session);
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  Future<void> _convertTrial(TutoringSession session) async {
    final trialKind = normalizeTrialKind(session.trialKind);
    final result = await showDialog<_StudentFormResult>(
      context: context,
      builder: (context) => _StudentFormDialog(
        institutions: _institutions,
        database: widget.database,
        initialName: extractTrialStudentName(session.notes),
        title: '试听转化',
        subtitle: trialKind == trialKindExpand
            ? '试听类型：扩科（转化不发放奖励课时）'
            : '试听类型：新签（转化发放奖励课时）',
      ),
    );
    if (result == null) return;
    try {
      final saved = _service.convertTrialToStudent(
        trialSessionId: session.id,
        studentName: result.name,
        gradeLevel: result.gradeLevel,
        subject: result.subject,
        customHourlyRate: result.customHourlyRate,
        institutionId: result.institutionId,
        textbookVersionPreset: result.profile.textbookVersionPreset,
        textbookVersionCustom: result.profile.textbookVersionCustom,
        academicPerformance: result.profile.academicPerformance,
        schoolProgress: result.profile.schoolProgress,
      );
      if (result.fields != null) {
        CustomFieldService(widget.database).save('student', saved.id, result.fields!);
      }
      _setSelectedClassId(saved.id);
      _showToast(
        trialKind == trialKindExpand
            ? '已转化正式学生（扩科，未发转化奖励）'
            : '已转化正式学生（新签，将发转化奖励）',
      );
      await _reload();
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  Future<void> _updateTrialKind(
      TutoringSession session, String trialKind) async {
    try {
      _service.updateTrialKind(sessionId: session.id, trialKind: trialKind);
      _showToast('已改为${trialKindLabel(trialKind)}');
      await _reload();
    } catch (error) {
      _showToast(userErrorMessage(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 12),
            FilledButton(onPressed: _reload, child: const Text('重试')),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Row(
            children: [
              Text('课外辅导', style: Theme.of(context).textTheme.headlineSmall),
              const Spacer(),
              if (_toast.isNotEmpty)
                Text(_toast,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.primary)),
            ],
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 260,
                child: _StudentSidebar(
                  students: _students,
                  institutions: _institutions,
                  selectedId: _selectedClassId,
                  onSelect: (id) {
                    _setSelectedClassId(id);
                    setState(() {});
                    _reload();
                  },
                  onCreate: _writeAction(() => _openStudentForm()),
                  onEdit: _writesAllowed
                      ? (student) => _openStudentForm(existing: student)
                      : (_) {},
                  onDelete: _writesAllowed ? _deleteStudent : (_) {},
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: _writeAction(_openQuickLesson),
                          icon: const Icon(Icons.add),
                          label: const Text('新建辅导课'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _writeAction(_openScheduleForm),
                          icon: const Icon(Icons.event),
                          label: const Text('添加排课'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _writeAction(_openTrialForm),
                          icon: const Icon(Icons.hearing),
                          label: const Text('添加试听课'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _writeAction(_openSessionForm),
                          icon: const Icon(Icons.check_circle_outline),
                          label: const Text('记课完成'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _writeAction(
                              () => _openSessionForm(noShow: true)),
                          icon: const Icon(Icons.person_off_outlined),
                          label: const Text('鸽子课'),
                        ),
                      ],
                    ),
                    if (_classlessTrials.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text('无班级试听', style: Theme.of(context).textTheme.titleMedium),
                      for (final session in _classlessTrials)
                        ListTile(
                          title: Text(session.notes.isEmpty ? '试听 ${session.id}' : session.notes),
                          subtitle: Text('${session.scheduledAt} · ${session.status.name}'),
                          trailing: !_writesAllowed
                              ? null
                              : switch (session.status) {
                                  TutoringSessionStatus.scheduled ||
                                  TutoringSessionStatus.rescheduled =>
                                    TextButton(
                                      onPressed: () async {
                                        _service.commands.markTrialCompleted(session.id);
                                        ClientPayroll.schedule(widget.database);
                                        _showToast('试听已记课');
                                        await _reload();
                                      },
                                      child: const Text('记课'),
                                    ),
                                  TutoringSessionStatus.completed => TextButton(
                                      onPressed: () async {
                                        _service.commands.cancelTrialCompleted(session.id);
                                        ClientPayroll.schedule(widget.database);
                                        _showToast('已撤销试听记课');
                                        await _reload();
                                      },
                                      child: const Text('更正'),
                                    ),
                                  TutoringSessionStatus.cancelled =>
                                    const Text('已取消'),
                                },
                        ),
                    ],
                    const SizedBox(height: 16),
                    _SelectedStudentCard(
                      student: _selected,
                      institutions: _institutions,
                    ),
                    const SizedBox(height: 16),
                    _ScheduleList(
                      schedules: [
                        for (final item in _schedules)
                          if (!isScheduleFullyRecorded(item, _sessions)) item,
                      ],
                      history: [
                        for (final item in _schedules)
                          if (isScheduleFullyRecorded(item, _sessions)) item,
                      ],
                      onEdit: _writesAllowed
                          ? (item) => _openScheduleForm(existing: item)
                          : (_) {},
                      onDelete: _writesAllowed
                          ? (item) async {
                        _service.deleteSchedule(item.id);
                        _showToast('已删除排课');
                        await _reload();
                      }
                          : (_) {},
                    ),
                    const SizedBox(height: 16),
                    _SessionList(
                      key: ValueKey(_selectedClassId ?? 'none'),
                      sessions: _sessions,
                      onConvertTrial: _writesAllowed ? _convertTrial : (_) {},
                      onUpdateTrialKind:
                          _writesAllowed ? _updateTrialKind : null,
                      onFeedback: _openFeedback,
                      onFields: _lessonFields
                          ? (session) => showCustomFieldsDialog(context, widget.database,
                              ownerType: 'lesson',
                              ownerId: session.id,
                              title: '课次规则字段',
                              institutionId: CustomFieldService(widget.database)
                                  .lessonInstitution(session.id))
                          : null,
                      onCancelComplete: _writesAllowed
                          ? (session) async {
                        if (session.lessonType == LessonType.trial) {
                          _service.commands.cancelTrialCompleted(session.id);
                        } else {
                          _service.commands.cancelOrphanCompleted(session.id);
                        }
                        ClientPayroll.schedule(widget.database);
                        _showToast('已取消记课');
                        await _reload();
                      }
                          : (_) {},
                      onMarkTrialComplete: _writesAllowed
                          ? (session) async {
                        final completed =
                            _service.commands.markTrialCompleted(session.id);
                        ClientPayroll.schedule(widget.database);
                        _showToast('试听已记课');
                        await _reload();
                        if (!mounted) return;
                        try {
                          final converted = await promptTrialConversion(
                            context: context,
                            tutoring: _service,
                            session: completed,
                            institutions: _institutions,
                          );
                          if (converted) {
                            _showToast('已转化为正式学生');
                            await _reload();
                          }
                        } catch (error) {
                          _showToast(
                            userErrorMessage(error),
                          );
                        }
                      }
                          : (_) {},
                    ),
                    const SizedBox(height: 16),
                    InstitutionSalaryPanel(
                      service: _service,
                      institutions: _institutions,
                      onChanged: _reload,
                      writable: _writesAllowed,
                    ),
                    const SizedBox(height: 16),
                    if (_monthSummary != null)
                      _MonthSummaryCard(
                        database: widget.database,
                        summary: _monthSummary!,
                        payrollPending: CloudAccountScope.syncOf(context)?.payrollPrimary == false,
                        onSealMonth: _writesAllowed
                            ? () async {
                          final store = CloudAccountScope.syncOf(context);
                          if (store != null && !store.payrollPrimary) {
                            _showToast('待主设备计薪');
                            return;
                          }
                          final count = await ClientPayroll.sealWhenReady(widget.database);
                          _showToast(count == 0 ? '没有到期待确认发放的账期' : '已确认发放并封账');
                          await _reload();
                        }
                            : null,
                        onSettle: _writesAllowed
                            ? (recordId) async {
                          try {
                            if (recordId.startsWith(rulesRedemptionRecordPrefix) ||
                                recordId.startsWith('rules:')) {
                              final store = CloudAccountScope.syncOf(context);
                              if (store != null && !store.payrollPrimary) {
                                _showToast('待主设备计薪');
                                return;
                              }
                              final sourceId = recordId.startsWith('rules:')
                                  ? recordId.substring('rules:'.length)
                                  : recordId.substring(rulesRedemptionRecordPrefix.length);
                              await ClientPayroll.settleWhenReady(widget.database, sourceId);
                              _showToast('已在本机记入账本，稍后同步');
                              await _reload();
                              return;
                            }
                            _service.settleSalary(recordId);
                            _showToast('已标记结算');
                            await _reload();
                          } catch (error) {
                            _showToast(
                              userErrorMessage(error),
                            );
                          }
                        }
                            : (_) {},
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StudentSidebar extends StatefulWidget {
  const _StudentSidebar({
    required this.students,
    required this.institutions,
    required this.selectedId,
    required this.onSelect,
    required this.onCreate,
    required this.onEdit,
    required this.onDelete,
  });

  final List<TutoringClass> students;
  final List<SalaryInstitution> institutions;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final VoidCallback? onCreate;
  final ValueChanged<TutoringClass> onEdit;
  final ValueChanged<TutoringClass> onDelete;

  @override
  State<_StudentSidebar> createState() => _StudentSidebarState();
}

class _StudentSidebarState extends State<_StudentSidebar> {
  late final Set<String> _expandedInstitutionKeys;
  late final Set<String> _expandedGradeKeys;

  @override
  void initState() {
    super.initState();
    _expandedInstitutionKeys =
        Set<String>.from(_TutoringPageSession.expandedInstitutionKeys);
    _expandedGradeKeys =
        Set<String>.from(_TutoringPageSession.expandedGradeKeys);
  }

  @override
  void didUpdateWidget(covariant _StudentSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedId != widget.selectedId &&
        _ensureSelectedExpanded()) {
      setState(() {});
    }
  }

  void _persistExpansion() {
    _TutoringPageSession.expandedInstitutionKeys
      ..clear()
      ..addAll(_expandedInstitutionKeys);
    _TutoringPageSession.expandedGradeKeys
      ..clear()
      ..addAll(_expandedGradeKeys);
  }

  String _institutionGroupKey(TutoringClass student) {
    return studentSidebarInstitutionKey(
      institutionId: student.institutionId,
      customHourlyRate: student.customHourlyRate,
    );
  }

  String _gradeGroupKey(String institutionKey, String gradeLevel) {
    return '$institutionKey:$gradeLevel';
  }

  bool _ensureSelectedExpanded() {
    final id = widget.selectedId;
    if (id == null) return false;
    for (final student in widget.students) {
      if (student.id != id) continue;
      final institutionKey = _institutionGroupKey(student);
      final gradeKey = _gradeGroupKey(institutionKey, student.gradeLevel);
      var changed = false;
      if (!_expandedInstitutionKeys.contains(institutionKey)) {
        _expandedInstitutionKeys.add(institutionKey);
        changed = true;
      }
      if (!_expandedGradeKeys.contains(gradeKey)) {
        _expandedGradeKeys.add(gradeKey);
        changed = true;
      }
      if (changed) _persistExpansion();
      return changed;
    }
    return false;
  }

  void _setInstitutionExpanded(String institutionKey, bool expanded) {
    setState(() {
      if (expanded) {
        _expandedInstitutionKeys.add(institutionKey);
      } else {
        _expandedInstitutionKeys.remove(institutionKey);
      }
      _persistExpansion();
    });
  }

  void _setGradeExpanded(String gradeKey, bool expanded) {
    setState(() {
      if (expanded) {
        _expandedGradeKeys.add(gradeKey);
      } else {
        _expandedGradeKeys.remove(gradeKey);
      }
      _persistExpansion();
    });
  }

  @override
  Widget build(BuildContext context) {
    final byInstitution = <String, List<TutoringClass>>{};
    for (final student in widget.students) {
      final key = _institutionGroupKey(student);
      byInstitution.putIfAbsent(key, () => []).add(student);
    }

    final look = AppearanceScope.resolvedOf(context);
    return ColoredBox(
      color: look.cardColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Row(
              children: [
                const Text('学生', style: TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                IconButton(
                  tooltip: '新建学生',
                  onPressed: widget.onCreate,
                  icon: const Icon(Icons.person_add_alt_1),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              children: [
                for (final entry in byInstitution.entries)
                  Builder(
                    builder: (context) {
                      final institutionKey = entry.key;
                      final institutionExpanded =
                          _expandedInstitutionKeys.contains(institutionKey);
                      final institutionLabel =
                          institutionKey == customInstitutionKey
                              ? '自定义单价'
                              : (institutionById(
                                          widget.institutions)[institutionKey]
                                      ?.name ??
                                  institutionKey);
                      final gradeGroups = groupStudentsByGrade(
                        entry.value,
                        institutionById(widget.institutions)[institutionKey],
                        (grade) => resolveClassGradeLabel(
                          grade,
                          institutionKey == customInstitutionKey
                              ? null
                              : institutionKey,
                          widget.institutions,
                        ),
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SidebarGroupHeader(
                              label: institutionLabel,
                              count: entry.value.length,
                              expanded: institutionExpanded,
                              level: _SidebarGroupLevel.institution,
                              onTap: () => _setInstitutionExpanded(
                                institutionKey,
                                !institutionExpanded,
                              ),
                            ),
                            if (institutionExpanded)
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 8,
                                  top: 4,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (final group in gradeGroups)
                                      Builder(
                                        builder: (context) {
                                          final gradeKey = _gradeGroupKey(
                                            institutionKey,
                                            group.gradeLevel,
                                          );
                                          final gradeExpanded =
                                              _expandedGradeKeys
                                                  .contains(gradeKey);
                                          return Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 4,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                _SidebarGroupHeader(
                                                  label: group.label,
                                                  count: group.students.length,
                                                  expanded: gradeExpanded,
                                                  level:
                                                      _SidebarGroupLevel.grade,
                                                  onTap: () =>
                                                      _setGradeExpanded(
                                                    gradeKey,
                                                    !gradeExpanded,
                                                  ),
                                                ),
                                                if (gradeExpanded)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                      left: 10,
                                                      top: 2,
                                                    ),
                                                    child: Column(
                                                      children: [
                                                        for (final student
                                                            in group.students)
                                                          _SidebarStudentTile(
                                                            student: student,
                                                            selected: student
                                                                    .id ==
                                                                widget
                                                                    .selectedId,
                                                            onTap: () =>
                                                                widget.onSelect(
                                                              student.id,
                                                            ),
                                                            onEdit: () =>
                                                                widget.onEdit(
                                                              student,
                                                            ),
                                                            onDelete: () =>
                                                                widget.onDelete(
                                                              student,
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
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                if (widget.students.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('暂无学生，请新建或通过「新建辅导课」添加。'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _SidebarGroupLevel { institution, grade }

class _SidebarGroupHeader extends StatelessWidget {
  const _SidebarGroupHeader({
    required this.label,
    required this.count,
    required this.expanded,
    required this.level,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool expanded;
  final _SidebarGroupLevel level;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isInstitution = level == _SidebarGroupLevel.institution;
    final bg = isInstitution
        ? (expanded ? const Color(0xFFE0E7FF) : const Color(0xFFEEF2FF))
        : (expanded ? const Color(0xFFEDE9FE) : const Color(0xFFF5F3FF));
    final fg =
        isInstitution ? const Color(0xFF312E81) : const Color(0xFF5B21B6);
    final chevron =
        isInstitution ? const Color(0xFF6366F1) : const Color(0xFF7C3AED);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(isInstitution ? 8 : 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(isInstitution ? 8 : 6),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isInstitution ? 10 : 8,
            vertical: isInstitution ? 8 : 6,
          ),
          child: Row(
            children: [
              Text(
                expanded ? '▾' : '▸',
                style: TextStyle(
                  fontSize: isInstitution ? 12 : 11,
                  color: chevron,
                  height: 1,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isInstitution ? 13 : 12,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    height: 1.2,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isInstitution
                        ? const Color(0xFF4338CA)
                        : const Color(0xFF6D28D9),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarStudentTile extends StatelessWidget {
  const _SidebarStudentTile({
    required this.student,
    required this.selected,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final TutoringClass student;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final subject = student.subject.isEmpty ? '未填科目' : student.subject;
    return Material(
      color: selected ? const Color(0x1A0F766E) : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 5, 2, 5),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      student.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected
                            ? const Color(0xFF0F766E)
                            : const Color(0xFF0F172A),
                        height: 1.2,
                      ),
                    ),
                    Text(
                      subject,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF64748B),
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                onSelected: (value) {
                  if (value == 'edit') onEdit();
                  if (value == 'delete') onDelete();
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'edit', child: Text('编辑')),
                  PopupMenuItem(value: 'delete', child: Text('删除')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
class _SelectedStudentCard extends StatelessWidget {
  const _SelectedStudentCard({
    required this.student,
    required this.institutions,
  });

  final TutoringClass? student;
  final List<SalaryInstitution> institutions;

  @override
  Widget build(BuildContext context) {
    if (student == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('请选择左侧学生，或新建辅导课。'),
        ),
      );
    }
    final grade = resolveClassGradeLabel(
      student!.gradeLevel,
      student!.institutionId,
      institutions,
    );
    final rate = hasCustomHourlyRate(student!.customHourlyRate)
        ? '自定义 ¥${student!.customHourlyRate}/时'
        : '机构计价 · $grade';
    return Card(
      child: ListTile(
        title: Text(student!.name),
        subtitle: Text(
          [
            if (student!.subject.isNotEmpty) student!.subject,
            grade,
            rate,
            institutionById(institutions)[student!.institutionId ??
                        (hasCustomHourlyRate(student!.customHourlyRate)
                            ? ''
                            : defaultInstitutionId)]
                    ?.name ??
                '',
          ].where((item) => item.isNotEmpty).join(' · '),
        ),
      ),
    );
  }
}

class _ScheduleList extends StatelessWidget {
  const _ScheduleList({
    required this.schedules,
    required this.history,
    required this.onEdit,
    required this.onDelete,
  });

  final List<TutoringSchedule> schedules;
  final List<TutoringSchedule> history;
  final ValueChanged<TutoringSchedule> onEdit;
  final ValueChanged<TutoringSchedule> onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('排课', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                if (history.isNotEmpty)
                  TextButton(
                    onPressed: () => _openHistory(context),
                    child: Text('历史排课（${history.length}）'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (schedules.isEmpty) const Text('暂无进行中的排课'),
            for (final item in schedules) _scheduleTile(item),
          ],
        ),
      ),
    );
  }

  Widget _scheduleTile(TutoringSchedule item, {VoidCallback? beforeAction}) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        '${dayOfWeekLabel(item.dayOfWeek)} ${item.startTime}–${item.endTime}',
        style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
      ),
      subtitle: Text(
        '${_recurrenceLabel(item.recurrence)} · 自 ${item.effectiveFrom}'
        '${item.effectiveTo == null ? '' : ' 至 ${item.effectiveTo}'}',
        style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
      ),
      trailing: Wrap(
        children: [
          TextButton(
            onPressed: () {
              beforeAction?.call();
              onEdit(item);
            },
            child: const Text('改'),
          ),
          TextButton(
            onPressed: () {
              beforeAction?.call();
              onDelete(item);
            },
            child: const Text('删'),
          ),
        ],
      ),
    );
  }

  Future<void> _openHistory(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('历史排课'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final item in history)
                _scheduleTile(
                  item,
                  beforeAction: () => Navigator.pop(context),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}

String _recurrenceLabel(TutoringRecurrence value) {
  return switch (value) {
    TutoringRecurrence.weekly => '每周',
    TutoringRecurrence.biweekly => '每两周',
    TutoringRecurrence.once => '单次',
    TutoringRecurrence.dates => '指定日期',
  };
}

class _SessionList extends StatefulWidget {
  const _SessionList({
    super.key,
    required this.sessions,
    required this.onConvertTrial,
    required this.onCancelComplete,
    required this.onMarkTrialComplete,
    this.onUpdateTrialKind,
    this.onFeedback,
    this.onFields,
  });

  final List<TutoringSession> sessions;
  final ValueChanged<TutoringSession> onConvertTrial;
  final ValueChanged<TutoringSession> onCancelComplete;
  final ValueChanged<TutoringSession> onMarkTrialComplete;
  final void Function(TutoringSession session, String trialKind)?
      onUpdateTrialKind;
  final ValueChanged<TutoringSession>? onFeedback;

  /// 规则包声明了课次字段时，已上的课可以填写或修改这些字段。
  final ValueChanged<TutoringSession>? onFields;

  /// 每页固定 5 行；列数随宽度自适应，页容量 = 5 × 列数。
  /// 列宽下限按「完整一行信息 + 操作按钮」估算，避免省略号。
  static const _rowsPerPage = 5;
  static const _tileGap = 8.0;
  static const _actionReserve = 92.0;
  static const _lineStyle = TextStyle(
    fontSize: 12,
    height: 1.2,
    color: Color(0xFF0F172A),
  );

  @override
  State<_SessionList> createState() => _SessionListState();
}

class _SessionListState extends State<_SessionList> {
  var _page = 0;

  /// 已删除/取消的不展示。
  List<TutoringSession> get _visible {
    final list = [
      for (final session in widget.sessions)
        if (session.status != TutoringSessionStatus.cancelled) session,
    ];
    return list.reversed.toList();
  }

  double _measureLineWidth(String line) {
    final painter = TextPainter(
      text: TextSpan(text: line, style: _SessionList._lineStyle),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    return painter.width;
  }

  double _minTileWidthFor(Iterable<TutoringSession> sessions) {
    var maxText = _measureLineWidth(
      '2026-12-31 23:59 · 课长1小时30分钟 · 预排 · 试听',
    );
    for (final session in sessions) {
      final w = _measureLineWidth(_sessionRecordLine(session));
      if (w > maxText) maxText = w;
    }
    return maxText + _SessionList._actionReserve + (widget.onFields == null ? 0 : 46);
  }

  int _colsForWidth(double width, double minTileWidth) {
    return ((width + _SessionList._tileGap) /
            (minTileWidth + _SessionList._tileGap))
        .floor()
        .clamp(1, 4);
  }

  int _pageSizeForCols(int cols) => _SessionList._rowsPerPage * cols;

  int _pageCountFor(int pageSize) {
    final total = _visible.length;
    if (total == 0) return 1;
    return ((total - 1) ~/ pageSize) + 1;
  }

  List<TutoringSession> _pageItemsFor(int pageSize) {
    final ordered = _visible;
    final start = _page * pageSize;
    if (start >= ordered.length) return const [];
    final end = (start + pageSize).clamp(0, ordered.length);
    return ordered.sublist(start, end);
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final minTileWidth = _minTileWidthFor(_visible);
                final cols = _colsForWidth(constraints.maxWidth, minTileWidth);
                final pageSize = _pageSizeForCols(cols);
                final pageCount = _pageCountFor(pageSize);
                if (_page >= pageCount) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    if (_page >= pageCount) {
                      setState(() => _page = pageCount - 1);
                    }
                  });
                }
                final items = _pageItemsFor(pageSize);
                // 列宽按内容最小宽度，不拉满整行，避免文字与按钮之间大片空白。
                final tileWidth = minTileWidth;

                Widget buildGrid() {
                  // 列优先：先填满一列（最多 5 行），再进下一列。
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var col = 0; col < cols; col++) ...[
                        if (col > 0)
                          const SizedBox(width: _SessionList._tileGap),
                        SizedBox(
                          width: tileWidth,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var row = 0;
                                  row < _SessionList._rowsPerPage;
                                  row++)
                                if (col * _SessionList._rowsPerPage + row <
                                    items.length)
                                  _SessionRecordTile(
                                    session: items[
                                        col * _SessionList._rowsPerPage + row],
                                    onConvertTrial: widget.onConvertTrial,
                                    onCancelComplete: widget.onCancelComplete,
                                    onMarkTrialComplete:
                                        widget.onMarkTrialComplete,
                                    onUpdateTrialKind: widget.onUpdateTrialKind,
                                    onFeedback: widget.onFeedback,
                                    onFields: widget.onFields,
                                  ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          '课时记录',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const Spacer(),
                        Text(
                          _visible.isEmpty
                              ? '共 0 条'
                              : '共 ${_visible.length} 条 · 第 ${_page + 1}/$pageCount 页',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_visible.isEmpty)
                      const Text('暂无课时', style: TextStyle(fontSize: 12))
                    else
                      buildGrid(),
                    if (_visible.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: _page <= 0
                                ? null
                                : () => setState(() => _page -= 1),
                            child: const Text('上一页'),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: _page >= pageCount - 1
                                ? null
                                : () => setState(() => _page += 1),
                            child: const Text('下一页'),
                          ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SessionRecordTile extends StatelessWidget {
  const _SessionRecordTile({
    required this.session,
    required this.onConvertTrial,
    required this.onCancelComplete,
    required this.onMarkTrialComplete,
    this.onUpdateTrialKind,
    this.onFeedback,
    this.onFields,
  });

  final TutoringSession session;
  final ValueChanged<TutoringSession> onConvertTrial;
  final ValueChanged<TutoringSession> onCancelComplete;
  final ValueChanged<TutoringSession> onMarkTrialComplete;
  final void Function(TutoringSession session, String trialKind)?
      onUpdateTrialKind;
  final ValueChanged<TutoringSession>? onFeedback;
  final ValueChanged<TutoringSession>? onFields;

  @override
  Widget build(BuildContext context) {
    final line = _sessionRecordLine(session);
    final nextKind = session.trialKind == trialKindExpand
        ? trialKindNewSign
        : trialKindExpand;

    return SizedBox(
      height: 28,
      child: Row(
        children: [
          Text(
            line,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: _SessionList._lineStyle,
          ),
          if (session.lessonType == LessonType.trial &&
              session.status == TutoringSessionStatus.scheduled)
            _SessionMiniAction(
              label: '记课',
              onPressed: () => onMarkTrialComplete(session),
            ),
          if (session.lessonType == LessonType.trial &&
              onUpdateTrialKind != null &&
              session.status != TutoringSessionStatus.cancelled)
            _SessionMiniAction(
              label: trialKindLabel(session.trialKind),
              onPressed: () => onUpdateTrialKind!(session, nextKind),
            ),
          if (session.lessonType == LessonType.trial &&
              !isTrialSessionConverted(session.notes) &&
              session.status != TutoringSessionStatus.cancelled)
            _SessionMiniAction(
              label: '转化',
              onPressed: () => onConvertTrial(session),
            ),
          if (session.status == TutoringSessionStatus.completed &&
              !session.isNoShow)
            _SessionMiniAction(
              label: '反馈',
              onPressed: onFeedback == null ? null : () => onFeedback!(session),
            ),
          if (session.status == TutoringSessionStatus.completed && onFields != null)
            _SessionMiniAction(
              label: '字段',
              onPressed: () => onFields!(session),
            ),
          if (session.status == TutoringSessionStatus.completed)
            _SessionMiniAction(
              label: '取消',
              onPressed: () => onCancelComplete(session),
            ),
        ],
      ),
    );
  }
}

String _sessionRecordLine(TutoringSession session) {
  final kind = session.lessonType == LessonType.trial
      ? '试听·${trialKindLabel(session.trialKind)}'
      : '正式';
  final when = _sessionDateTimeLabel(session.scheduledAt);
  final duration = _sessionDurationLabel(session.durationMinutes);
  final attendance =
      session.isNoShow ? '鸽子课（学生未出勤）' : _sessionAttendanceLabel(session.status);
  return '$when · $duration · $attendance · $kind';
}

String _sessionDateTimeLabel(String iso) {
  final date = DateTime.tryParse(iso)?.toLocal();
  if (date == null) return iso;
  return '${toLocalDateString(date)} ${formatHm(date)}';
}

String _sessionDurationLabel(int? minutes) {
  if (minutes == null || minutes <= 0) return '课长—';
  if (minutes % 60 == 0) return '课长${minutes ~/ 60}小时';
  if (minutes > 60) {
    return '课长${minutes ~/ 60}小时${minutes % 60}分钟';
  }
  return '课长$minutes分钟';
}

String _sessionAttendanceLabel(TutoringSessionStatus status) {
  return switch (status) {
    TutoringSessionStatus.completed => '已上',
    TutoringSessionStatus.scheduled => '预排',
    TutoringSessionStatus.rescheduled => '补课',
    TutoringSessionStatus.cancelled => '已取消',
  };
}

class _SessionMiniAction extends StatelessWidget {
  const _SessionMiniAction({
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: TextButton.styleFrom(
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        textStyle: const TextStyle(fontSize: 10, height: 1.2),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}

String sessionStatusLabel(TutoringSessionStatus status) {
  return switch (status) {
    TutoringSessionStatus.completed => '已完成',
    TutoringSessionStatus.scheduled => '已排课',
    TutoringSessionStatus.cancelled => '已取消',
    TutoringSessionStatus.rescheduled => '补课',
  };
}

/// 本月汇总中延迟权益兑现行的结算请求标识前缀，后接兑现的来源 ID。
const rulesRedemptionRecordPrefix = 'rules-redemption:';

/// 机构下拉框的初始值。只返回列表里真实存在的机构；有规则机构时优先规则机构。
String _preferredInstitutionId(List<SalaryInstitution> institutions) {
  if (institutions.any((item) => item.id == defaultInstitutionId && item.rulesMode)) {
    return defaultInstitutionId;
  }
  for (final item in institutions) {
    if (item.rulesMode) return item.id;
  }
  if (institutions.isNotEmpty) return institutions.first.id;
  return '';
}

class _MonthSummaryCard extends StatelessWidget {
  const _MonthSummaryCard({
    required this.database,
    required this.summary,
    required this.onSettle,
    required this.payrollPending,
    required this.onSealMonth,
  });

  final Database database;
  final MonthSalarySummary summary;
  final ValueChanged<String> onSettle;
  final bool payrollPending;
  final VoidCallback? onSealMonth;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('本月汇总（${summary.yearMonth}）',
                style: Theme.of(context).textTheme.titleMedium),
            if (payrollPending)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('待主设备计薪'),
              ),
            if (onSealMonth != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(onPressed: onSealMonth, child: const Text('确认上月已发放并封账')),
              ),
            const SizedBox(height: 8),
            Text(
              '已上课时 ${summary.completedHours}h · ${summary.sessionCount} 次\n'
              '月已上薪资 ¥${summary.earnedSalary.toStringAsFixed(2)}'
              '${summary.overtimeBonus > 0 ? '（含超课时 ¥${summary.overtimeBonus.toStringAsFixed(2)}）' : ''}\n'
              '本月总量（投影） ¥${summary.projectedSalary.toStringAsFixed(2)}',
            ),
            for (final notice in summary.coverageNotices)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(notice, style: Theme.of(context).textTheme.bodySmall),
              ),
            const SizedBox(height: 12),
            for (final task in summary.taskSalaries.where((item) => item.earned))
              Text(
                '任务薪资 · ${task.title} · ¥${task.amount.toStringAsFixed(2)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            for (final task in summary.taskSalaries.where((item) => !item.earned))
              Text(
                '任务薪资（预计） · ${task.title} · ¥${task.amount.toStringAsFixed(2)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            for (final row in summary.records.take(30))
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(
                  '${row.className} · ¥${effectiveRecordAmount(row.record.calculatedAmount, row.record.adjustedAmount).toStringAsFixed(2)}',
                ),
                subtitle: Text(summary.rulesStatus[row.session.id] == null
                    ? formatAgendaTime(row.session.scheduledAt)
                    : '${formatAgendaTime(row.session.scheduledAt)} · ${summary.rulesStatus[row.session.id]!.label}'),
                trailing: row.record.isSettled
                    ? const Text('已结算')
                    : summary.rulesStatus[row.session.id] != null &&
                            summary.rulesStatus[row.session.id]!.status != 'confirmed'
                        ? null
                        : TextButton(
                            onPressed: () => onSettle(row.record.id),
                            child: const Text('标记结算'),
                          ),
              ),
            for (final reward in summary.rewards)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('${reward.className} · ${reward.salary.title} · '
                    '¥${((reward.salary.displayFen ?? 0) / 100).toStringAsFixed(2)}'),
                subtitle: Text('${formatAgendaTime(reward.session.scheduledAt)} · ${reward.salary.label}'),
                trailing: reward.salary.settled
                    ? const Text('已结算')
                    : reward.salary.settleable
                        ? TextButton(
                            onPressed: () => onSettle('$rulesRedemptionRecordPrefix${reward.salary.sourceId}'),
                            child: const Text('标记结算'),
                          )
                        : null,
              ),
            RulesSourcesSection(db: database),
          ],
        ),
      ),
    );
  }
}

class _StudentFormResult {
  const _StudentFormResult({
    required this.name,
    required this.subject,
    required this.gradeLevel,
    required this.institutionId,
    required this.customHourlyRate,
    this.profile = const StudentProfileValues(),
    this.fields,
  });

  final String name;
  final String subject;
  final String gradeLevel;
  final String? institutionId;
  final double? customHourlyRate;
  final StudentProfileValues profile;

  /// 所选机构的规则包声明的学生字段（已校验）；没有声明时为 null。
  final Map<CustomFieldDecl, Object?>? fields;
}

class _StudentFormDialog extends StatefulWidget {
  const _StudentFormDialog({
    required this.institutions,
    this.existing,
    this.initialName,
    this.title = '学生档案',
    this.subtitle,
    this.database,
  });

  final List<SalaryInstitution> institutions;
  final TutoringClass? existing;
  final String? initialName;
  final String title;
  final String? subtitle;
  final Database? database;

  @override
  State<_StudentFormDialog> createState() => _StudentFormDialogState();
}

class _StudentFormDialogState extends State<_StudentFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _subject;
  late final TextEditingController _customRate;
  late String _institutionId;
  late String _gradeLevel;
  var _pricingMode = 'grade';
  late StudentProfileValues _profile;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name =
        TextEditingController(text: existing?.name ?? widget.initialName ?? '');
    _subject = TextEditingController(text: existing?.subject ?? '');
    _customRate = TextEditingController(
      text: existing?.customHourlyRate?.toString() ?? '',
    );
    _institutionId = existing == null
        ? _preferredInstitutionId(widget.institutions)
        : (existing.institutionId?.trim() ?? '');
    _gradeLevel = existing?.gradeLevel ?? 'senior_1';
    _pricingMode =
        hasCustomHourlyRate(existing?.customHourlyRate) ? 'custom' : 'grade';
    _profile = StudentProfileValues.fromClass(existing);
    _rebuildFields();
  }

  CustomFieldOwnerEditor? _fields;

  // 学生字段只对所选机构（及其计薪组）绑定的规则生效；换机构时按新机构的声明重建。
  void _rebuildFields() {
    _fields?.dispose();
    final db = widget.database;
    _fields = db == null || _pricingMode != 'grade'
        ? null
        : CustomFieldOwnerEditor.forInstitution(db, _institutionId, 'student', widget.existing?.id);
  }

  @override
  void dispose() {
    _name.dispose();
    _subject.dispose();
    _customRate.dispose();
    _fields?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gradeOptions =
        gradeOptionsForInstitution(_institutionId, widget.institutions);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.subtitle != null) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    widget.subtitle!,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                    labelText: '学生姓名', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _subject,
                decoration: const InputDecoration(
                    labelText: '科目', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _pricingMode,
                decoration: const InputDecoration(
                    labelText: '计价方式', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'grade', child: Text('机构年级档位')),
                  DropdownMenuItem(value: 'custom', child: Text('自定义单价')),
                ],
                onChanged: (value) => setState(() {
                  _pricingMode = value ?? 'grade';
                  if (_pricingMode == 'grade' &&
                      (_institutionId.trim().isEmpty ||
                          !widget.institutions
                              .any((item) => item.id == _institutionId))) {
                    _institutionId =
                        _preferredInstitutionId(widget.institutions);
                  }
                  _rebuildFields();
                }),
              ),
              if (_pricingMode == 'grade' && widget.institutions.isEmpty) ...[
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(newStudentNeedsRulesInstitutionMessage),
                ),
              ],
              if (widget.institutions.isNotEmpty) ...[
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: widget.institutions
                          .any((item) => item.id == _institutionId)
                      ? _institutionId
                      : (_pricingMode == 'custom'
                          ? (_institutionId.trim().isEmpty
                              ? ''
                              : _institutionId)
                          : _preferredInstitutionId(widget.institutions)),
                  decoration: InputDecoration(
                      labelText:
                          _pricingMode == 'custom' ? '机构（可选）' : '机构',
                      border: const OutlineInputBorder()),
                  items: [
                    if (_pricingMode == 'custom')
                      const DropdownMenuItem(
                          value: '', child: Text('不选择机构')),
                    if (_institutionId.trim().isNotEmpty &&
                        !widget.institutions
                            .any((item) => item.id == _institutionId))
                      DropdownMenuItem(
                        value: _institutionId,
                        child: Text(_institutionId),
                      ),
                    for (final item in widget.institutions)
                      DropdownMenuItem(
                        value: item.id,
                        child: Text(formatInstitutionLabel(item)),
                      ),
                  ],
                  onChanged: (value) {
                    setState(() {
                      _institutionId = _pricingMode == 'custom'
                          ? (value ?? '')
                          : (value ??
                              _preferredInstitutionId(widget.institutions));
                      final options = gradeOptionsForInstitution(
                          _institutionId, widget.institutions);
                      if (options.isNotEmpty &&
                          !options.any((item) => item.value == _gradeLevel)) {
                        _gradeLevel = options.first.value;
                      }
                      _rebuildFields();
                    });
                  },
                ),
                const SizedBox(height: 8),
              ],
              if (_pricingMode == 'grade') ...[
                DropdownButtonFormField<String>(
                  value: gradeOptions.any((item) => item.value == _gradeLevel)
                      ? _gradeLevel
                      : (gradeOptions.isEmpty
                          ? _gradeLevel
                          : gradeOptions.first.value),
                  decoration: const InputDecoration(
                      labelText: '年级', border: OutlineInputBorder()),
                  items: [
                    for (final item in gradeOptions)
                      DropdownMenuItem(
                        value: item.value,
                        // 规则模式机构的价格在规则参数里，年级行不带价格。
                        child: Text(widget.institutions.any(
                                (i) => i.id == _institutionId && i.rulesMode)
                            ? item.label
                            : '${item.label}（¥${item.hourlyRate}/时）'),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _gradeLevel = value ?? _gradeLevel),
                ),
              ] else ...[
                TextField(
                  controller: _customRate,
                  decoration: const InputDecoration(
                    labelText: '自定义单价（元/时）',
                    border: OutlineInputBorder(),
                    helperText: '可保留机构，也可不选机构。留空、非数字、负数都不能保存。',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: 8),
                Builder(builder: (context) {
                  final customGradeOptions = gradeOptionsKeepingCurrent(
                    options: gradeOptionsForCustomPricing(
                        _institutionId, widget.institutions),
                    currentGrade: _gradeLevel,
                    currentLabel: resolveClassGradeLabel(
                      _gradeLevel,
                      _institutionId.trim().isEmpty ? null : _institutionId,
                      widget.institutions,
                    ),
                  );
                  return DropdownButtonFormField<String>(
                    value: customGradeOptions
                            .any((item) => item.value == _gradeLevel)
                        ? _gradeLevel
                        : (customGradeOptions.isEmpty
                            ? _gradeLevel
                            : customGradeOptions.first.value),
                    decoration: const InputDecoration(
                        labelText: '年级档位', border: OutlineInputBorder()),
                    items: [
                      for (final item in customGradeOptions)
                        DropdownMenuItem(
                            value: item.value, child: Text(item.label)),
                    ],
                    onChanged: (value) =>
                        setState(() => _gradeLevel = value ?? _gradeLevel),
                  );
                }),
              ],
              const SizedBox(height: 12),
              StudentProfileFields(
                value: _profile,
                onChanged: (value) => setState(() => _profile = value),
              ),
              if (_fields != null) ...[
                const SizedBox(height: 12),
                CustomFieldForm(
                  key: ValueKey('student-fields-$_institutionId'),
                  controller: _fields!.controller,
                  title: '规则字段（由所选机构的规则包声明）',
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            Map<CustomFieldDecl, Object?>? fields;
            try {
              fields = _fields?.controller.values().map(
                  (decl, value) => MapEntry(decl, checkCustomFieldValue(decl, value)));
            } catch (error) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(userErrorMessage(error))));
              return;
            }
            double? customHourlyRate;
            if (_pricingMode == 'custom') {
              final parsed = parseCustomHourlyRateText(_customRate.text);
              if (parsed.error != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(parsed.error!)),
                );
                return;
              }
              customHourlyRate = parsed.value;
            }
            final String? institutionId;
            if (_pricingMode == 'custom') {
              // 自定义时薪可保留所选机构；空字符串表示明确不选机构。
              institutionId = _institutionId.trim();
            } else {
              institutionId =
                  _institutionId.trim().isEmpty ? null : _institutionId.trim();
            }
            Navigator.pop(
              context,
              _StudentFormResult(
                name: _name.text,
                subject: _subject.text,
                gradeLevel: _gradeLevel,
                institutionId: institutionId,
                customHourlyRate: customHourlyRate,
                profile: _profile,
                fields: fields,
              ),
            );
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

@visibleForTesting
Widget buildStudentFormDialogForTest({
  required List<SalaryInstitution> institutions,
  TutoringClass? existing,
}) {
  return _StudentFormDialog(
    institutions: institutions,
    existing: existing,
  );
}

class _ScheduleFormResult {
  const _ScheduleFormResult({
    required this.startTime,
    required this.endTime,
    required this.effectiveFrom,
    required this.effectiveTo,
    required this.recurrence,
    this.selectedDates = const [],
  });

  final String startTime;
  final String endTime;
  final String effectiveFrom;
  final String? effectiveTo;
  final TutoringRecurrence recurrence;
  final List<String> selectedDates;
}

class _ScheduleFormDialog extends StatefulWidget {
  const _ScheduleFormDialog({
    this.existing,
    this.holidaysForYear,
    this.durationPresets = const [],
    this.initialDurationMinutes,
  });

  final TutoringSchedule? existing;
  final Map<String, ({String kind, String? name})> Function(int year)?
      holidaysForYear;
  final List<int> durationPresets;
  final int? initialDurationMinutes;

  @override
  State<_ScheduleFormDialog> createState() => _ScheduleFormDialogState();
}

class _ScheduleFormDialogState extends State<_ScheduleFormDialog> {
  late String _start;
  late int _durationMinutes;
  late String _from;
  late String _to;
  late TutoringRecurrence _recurrence;
  late List<String> _selectedDates;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _start = existing?.startTime ?? nextDetailedTimeSlot();
    if (existing != null) {
      final minutes = diffMinutesHhmm(existing.startTime, existing.endTime);
      _durationMinutes = minutes > 0 ? minutes : 60;
    } else {
      final initial = widget.initialDurationMinutes ?? 60;
      _durationMinutes = initial > 0 ? initial : 60;
    }
    _from = existing?.effectiveFrom ?? toLocalDateString(DateTime.now());
    _to = existing?.effectiveTo ?? '';
    _recurrence = existing?.recurrence ?? TutoringRecurrence.weekly;
    _selectedDates = [...?existing?.selectedDates];
  }

  @override
  Widget build(BuildContext context) {
    final end = addMinutesToHhmm(_start, _durationMinutes);
    final presets = resolveLessonDurationPresets(widget.durationPresets);
    return AlertDialog(
      title: Text(widget.existing == null ? '添加排课' : '编辑排课'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<TutoringRecurrence>(
                value: _recurrence,
                decoration: const InputDecoration(
                    labelText: '类型', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(
                      value: TutoringRecurrence.weekly, child: Text('周期 · 每周')),
                  DropdownMenuItem(
                      value: TutoringRecurrence.biweekly,
                      child: Text('周期 · 每两周')),
                  DropdownMenuItem(
                      value: TutoringRecurrence.dates,
                      child: Text('周期 · 指定日期')),
                  DropdownMenuItem(
                      value: TutoringRecurrence.once, child: Text('临时 · 单次')),
                ],
                onChanged: (value) => setState(() {
                  _recurrence = value ?? TutoringRecurrence.weekly;
                  if (_recurrence == TutoringRecurrence.dates &&
                      _selectedDates.isEmpty &&
                      _from.trim().isNotEmpty) {
                    _selectedDates = [_from.trim()];
                  }
                }),
              ),
              const SizedBox(height: 8),
              if (_recurrence == TutoringRecurrence.dates)
                ScheduleDatesField(
                  value: _selectedDates,
                  holidaysForYear: widget.holidaysForYear,
                  onChanged: (value) => setState(() => _selectedDates = value),
                )
              else
                AppDateField(
                  label: '生效日期',
                  value: _from,
                  onChanged: (value) => setState(() => _from = value),
                ),
              const SizedBox(height: 8),
              AppTimeField(
                label: '开始时间',
                value: _start,
                onChanged: (value) => setState(() => _start = value),
              ),
              const SizedBox(height: 8),
              LessonDurationField(
                presets: presets,
                valueMinutes: _durationMinutes,
                onChanged: (value) => setState(() => _durationMinutes = value),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('结束时间 $end（由开始+时长自动计算）'),
              ),
              if (_recurrence == TutoringRecurrence.weekly ||
                  _recurrence == TutoringRecurrence.biweekly) ...[
                const SizedBox(height: 8),
                AppDateField(
                  label: '结束日期（可空=长期）',
                  value: _to,
                  hint: null,
                  allowEmpty: true,
                  onChanged: (value) => setState(() => _to = value),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            try {
              final start = requireValidHhmm(_start);
              if (_recurrence == TutoringRecurrence.dates) {
                if (_selectedDates.isEmpty) {
                  throw const AppException('请至少选择一个上课日期');
                }
                for (final date in _selectedDates) {
                  requireValidDateOnly(date);
                }
              } else {
                requireValidDateOnly(_from);
              }
              if (_to.trim().isNotEmpty) requireValidDateOnly(_to);
              Navigator.pop(
                context,
                _ScheduleFormResult(
                  startTime: start,
                  endTime: addMinutesToHhmm(start, _durationMinutes),
                  effectiveFrom: _recurrence == TutoringRecurrence.dates
                      ? _selectedDates.first
                      : _from,
                  effectiveTo: _to.trim().isEmpty ? null : _to.trim(),
                  recurrence: _recurrence,
                  selectedDates: _selectedDates,
                ),
              );
            } on AppException catch (error) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(userErrorMessage(error))),
              );
            }
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _QuickLessonResult {
  const _QuickLessonResult({
    this.existingClassId,
    this.studentName,
    this.subject,
    this.gradeLevel,
    this.institutionId,
    this.customHourlyRate,
    required this.startTime,
    required this.endTime,
    required this.effectiveFrom,
    required this.recurrence,
  });

  final String? existingClassId;
  final String? studentName;
  final String? subject;
  final String? gradeLevel;
  final String? institutionId;
  final double? customHourlyRate;
  final String startTime;
  final String endTime;
  final String effectiveFrom;
  final TutoringRecurrence recurrence;
}

class _QuickLessonDialog extends StatefulWidget {
  const _QuickLessonDialog({
    required this.students,
    required this.institutions,
    required this.newStudentInstitutions,
    required this.database,
  });

  final List<TutoringClass> students;
  final List<SalaryInstitution> institutions;
  final List<SalaryInstitution> newStudentInstitutions;
  final Database database;

  @override
  State<_QuickLessonDialog> createState() => _QuickLessonDialogState();
}

class _QuickLessonDialogState extends State<_QuickLessonDialog> {
  var _mode = 'new';
  String? _existingClassId;
  final _name = TextEditingController();
  final _subject = TextEditingController();
  final _customRate = TextEditingController();
  late var _institutionId = _preferredInstitutionId(widget.newStudentInstitutions);
  var _gradeLevel = 'senior_1';
  late String _start;
  var _durationMinutes = 60;
  late String _from;
  var _recurrence = TutoringRecurrence.weekly;

  @override
  void initState() {
    super.initState();
    _start = nextDetailedTimeSlot();
    _from = toLocalDateString(DateTime.now());
    if (widget.students.isNotEmpty) {
      _existingClassId = widget.students.first.id;
      _durationMinutes = widget.students.first.defaultDurationMinutes > 0
          ? widget.students.first.defaultDurationMinutes
          : 60;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _subject.dispose();
    _customRate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = addMinutesToHhmm(_start, _durationMinutes);
    final institutionGrades =
        gradeOptionsForInstitution(_institutionId, widget.institutions);
    final grades = gradeOptionsKeepingCurrent(
      options: institutionGrades.isNotEmpty
          ? institutionGrades
          : defaultSystemGradeOptions(),
      currentGrade: _gradeLevel,
    );
    final presetInstitutionId = _mode == 'existing'
        ? widget.students
            .where((item) => item.id == _existingClassId)
            .map((item) => item.institutionId)
            .firstOrNull
        : _institutionId;
    final presets =
        presetsForInstitutionId(presetInstitutionId, widget.institutions);
    return AlertDialog(
      title: const Text('新建辅导课'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: _mode,
                decoration: const InputDecoration(
                    labelText: '学生', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'new', child: Text('新建学生')),
                  DropdownMenuItem(value: 'existing', child: Text('已有学生')),
                ],
                onChanged: (value) => setState(() => _mode = value ?? 'new'),
              ),
              const SizedBox(height: 8),
              if (_mode == 'existing')
                DropdownButtonFormField<String>(
                  value: _existingClassId,
                  decoration: const InputDecoration(
                      labelText: '选择学生', border: OutlineInputBorder()),
                  items: [
                    for (final item in widget.students)
                      DropdownMenuItem(value: item.id, child: Text(item.name)),
                  ],
                  onChanged: (value) {
                    setState(() {
                      _existingClassId = value;
                      final student = widget.students
                          .where((item) => item.id == value)
                          .firstOrNull;
                      if (student != null &&
                          student.defaultDurationMinutes > 0) {
                        _durationMinutes = student.defaultDurationMinutes;
                      }
                    });
                  },
                )
              else ...[
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(
                      labelText: '学生姓名', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _subject,
                  decoration: const InputDecoration(
                      labelText: '科目', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                if (widget.newStudentInstitutions.isEmpty) ...[
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('还没有机构时，请填写自定义时薪后再排课。'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _customRate,
                    decoration: const InputDecoration(
                      labelText: '自定义单价（元/时）',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                ] else
                  DropdownButtonFormField<String>(
                    value: widget.newStudentInstitutions
                            .any((item) => item.id == _institutionId)
                        ? _institutionId
                        : widget.newStudentInstitutions.first.id,
                    decoration: const InputDecoration(
                        labelText: '机构', border: OutlineInputBorder()),
                    items: [
                      for (final item in widget.newStudentInstitutions)
                        DropdownMenuItem(value: item.id, child: Text(item.name)),
                    ],
                    onChanged: (value) {
                      setState(() {
                        _institutionId = value ?? widget.newStudentInstitutions.first.id;
                        final options = gradeOptionsForInstitution(
                            _institutionId, widget.newStudentInstitutions);
                        if (options.isNotEmpty) _gradeLevel = options.first.value;
                      });
                    },
                  ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: grades.any((item) => item.value == _gradeLevel)
                      ? _gradeLevel
                      : (grades.isEmpty ? _gradeLevel : grades.first.value),
                  decoration: const InputDecoration(
                      labelText: '年级', border: OutlineInputBorder()),
                  items: [
                    for (final item in grades)
                      DropdownMenuItem(
                          value: item.value, child: Text(item.label)),
                  ],
                  onChanged: (value) =>
                      setState(() => _gradeLevel = value ?? _gradeLevel),
                ),
              ],
              const SizedBox(height: 8),
              AppDateField(
                label: '首课日期',
                value: _from,
                onChanged: (value) => setState(() => _from = value),
              ),
              const SizedBox(height: 8),
              AppTimeField(
                label: '开始时间',
                value: _start,
                onChanged: (value) => setState(() => _start = value),
              ),
              const SizedBox(height: 8),
              LessonDurationField(
                presets: presets,
                valueMinutes: _durationMinutes,
                onChanged: (value) => setState(() => _durationMinutes = value),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<TutoringRecurrence>(
                value: _recurrence,
                decoration: const InputDecoration(
                    labelText: '周期', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(
                      value: TutoringRecurrence.weekly, child: Text('每周')),
                  DropdownMenuItem(
                      value: TutoringRecurrence.biweekly, child: Text('每两周')),
                  DropdownMenuItem(
                      value: TutoringRecurrence.once, child: Text('单次')),
                ],
                onChanged: (value) => setState(
                    () => _recurrence = value ?? TutoringRecurrence.weekly),
              ),
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerLeft, child: Text('结束 $end')),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () async {
            try {
              double? customHourlyRate;
              if (_mode == 'new' && widget.newStudentInstitutions.isEmpty) {
                final parsed = parseCustomHourlyRateText(_customRate.text);
                if (parsed.error != null) {
                  throw AppException(parsed.error!);
                }
                customHourlyRate = parsed.value;
              }
              final start = requireValidHhmm(_start);
              final from = requireValidDateOnly(_from);
              if (!context.mounted) return;
              Navigator.pop(
                context,
                _QuickLessonResult(
                  existingClassId:
                      _mode == 'existing' ? _existingClassId : null,
                  studentName: _mode == 'new' ? _name.text : null,
                  subject: _mode == 'new' ? _subject.text : null,
                  gradeLevel: _mode == 'new' ? _gradeLevel : null,
                  institutionId: _mode == 'new' &&
                          widget.newStudentInstitutions.isNotEmpty
                      ? _institutionId
                      : null,
                  customHourlyRate: customHourlyRate,
                  startTime: start,
                  endTime: addMinutesToHhmm(start, _durationMinutes),
                  effectiveFrom: from,
                  recurrence: _recurrence,
                ),
              );
            } on AppException catch (error) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(userErrorMessage(error))),
              );
            }
          },
          child: const Text('创建'),
        ),
      ],
    );
  }
}

class _TrialFormResult {
  const _TrialFormResult({
    required this.studentName,
    required this.gradeLevel,
    required this.institutionId,
    required this.scheduledAt,
    required this.notes,
    this.gradeLabel,
    this.trialKind = trialKindNewSign,
  });

  final String studentName;
  final String gradeLevel;
  final String institutionId;
  final String scheduledAt;
  final String notes;
  final String? gradeLabel;
  final String trialKind;
}

class _TrialFormDialog extends StatefulWidget {
  const _TrialFormDialog({required this.institutions});

  final List<SalaryInstitution> institutions;

  @override
  State<_TrialFormDialog> createState() => _TrialFormDialogState();
}

class _TrialFormDialogState extends State<_TrialFormDialog> {
  final _name = TextEditingController();
  final _notes = TextEditingController();
  late var _institutionId = _preferredInstitutionId(widget.institutions);
  var _gradeLevel = 'senior_1';
  var _trialKind = trialKindNewSign;
  late String _date;
  late String _time;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _date = toLocalDateString(now);
    _time = nextDetailedTimeSlot(now);
  }

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final grades =
        gradeOptionsForInstitution(_institutionId, widget.institutions);
    return AlertDialog(
      title: const Text('添加试听课'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: '学生姓名', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: trialKindNewSign, label: Text('新签')),
                ButtonSegment(value: trialKindExpand, label: Text('扩科')),
              ],
              selected: {_trialKind},
              onSelectionChanged: (value) =>
                  setState(() => _trialKind = value.first),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _institutionId,
              decoration: const InputDecoration(
                  labelText: '机构', border: OutlineInputBorder()),
              items: [
                for (final item in widget.institutions)
                  DropdownMenuItem(value: item.id, child: Text(item.name)),
              ],
              onChanged: (value) {
                setState(() {
                  _institutionId = value ?? defaultInstitutionId;
                  final options = gradeOptionsForInstitution(
                      _institutionId, widget.institutions);
                  if (options.isNotEmpty) _gradeLevel = options.first.value;
                });
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: grades.any((item) => item.value == _gradeLevel)
                  ? _gradeLevel
                  : (grades.isEmpty ? _gradeLevel : grades.first.value),
              decoration: const InputDecoration(
                  labelText: '年级', border: OutlineInputBorder()),
              items: [
                for (final item in grades)
                  DropdownMenuItem(
                    value: item.value,
                    child: Text('${item.label}（试听 ¥${item.trialRate}）'),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => _gradeLevel = value ?? _gradeLevel),
            ),
            const SizedBox(height: 8),
            AppDateField(
              label: '日期',
              value: _date,
              onChanged: (value) => setState(() => _date = value),
            ),
            const SizedBox(height: 8),
            AppTimeField(
              label: '时间',
              value: _time,
              onChanged: (value) => setState(() => _time = value),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(
                  labelText: '备注', border: OutlineInputBorder()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            late final DateTime local;
            try {
              final date = parseDateOnly(requireValidDateOnly(_date));
              final parts =
                  requireValidHhmm(_time).split(':').map(int.parse).toList();
              local =
                  DateTime(date.year, date.month, date.day, parts[0], parts[1]);
            } on AppException catch (error) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(userErrorMessage(error))),
              );
              return;
            }
            final grade = grades.where((item) => item.value == _gradeLevel);
            Navigator.pop(
              context,
              _TrialFormResult(
                studentName: _name.text,
                gradeLevel: _gradeLevel,
                institutionId: _institutionId,
                scheduledAt: local.toUtc().toIso8601String(),
                notes: _notes.text,
                gradeLabel: grade.isEmpty ? null : grade.first.label,
                trialKind: _trialKind,
              ),
            );
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

class _SessionFormResult {
  const _SessionFormResult({
    required this.startIso,
    required this.endIso,
    required this.durationMinutes,
    required this.notes,
    this.fields,
  });

  final String startIso;
  final String endIso;
  final int durationMinutes;
  final String notes;
  final Map<CustomFieldDecl, Object?>? fields;
}

class _SessionFormDialog extends StatefulWidget {
  const _SessionFormDialog({this.noShow = false, this.fields});
  final bool noShow;

  /// 学生所属机构的规则包声明的课次字段；由调用方创建与释放。
  final CustomFieldOwnerEditor? fields;

  @override
  State<_SessionFormDialog> createState() => _SessionFormDialogState();
}

class _SessionFormDialogState extends State<_SessionFormDialog> {
  late String _date;
  late String _start;
  var _durationMinutes = 60;
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _date = toLocalDateString(now);
    _start = nextDetailedTimeSlot(now);
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final endHm = addMinutesToHhmm(_start, _durationMinutes);
    return AlertDialog(
      title: Text(widget.noShow ? '鸽子课（学生未出勤）' : '记课完成'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppDateField(
              label: '日期',
              value: _date,
              onChanged: (value) => setState(() => _date = value),
            ),
            const SizedBox(height: 8),
            AppTimeField(
              label: '开始时间',
              value: _start,
              onChanged: (value) => setState(() => _start = value),
            ),
            const SizedBox(height: 8),
            LessonDurationField(
              presets: kDefaultLessonDurationPresets,
              valueMinutes: _durationMinutes,
              onChanged: (value) => setState(() => _durationMinutes = value),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(
                  labelText: '备注', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerLeft, child: Text('结束 $endHm')),
            if (widget.fields != null) ...[
              const SizedBox(height: 12),
              CustomFieldForm(controller: widget.fields!.controller, title: '规则字段（课次）'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () {
            late final DateTime start;
            late final DateTime end;
            Map<CustomFieldDecl, Object?>? fields;
            try {
              fields = widget.fields?.controller.values().map(
                  (decl, value) => MapEntry(decl, checkCustomFieldValue(decl, value)));
            } catch (error) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(userErrorMessage(error))));
              return;
            }
            try {
              final date = parseDateOnly(requireValidDateOnly(_date));
              final startParts =
                  requireValidHhmm(_start).split(':').map(int.parse).toList();
              final endParts = addMinutesToHhmm(
                requireValidHhmm(_start),
                _durationMinutes,
              ).split(':').map(int.parse).toList();
              start = DateTime(date.year, date.month, date.day, startParts[0],
                  startParts[1]);
              end = DateTime(
                  date.year, date.month, date.day, endParts[0], endParts[1]);
            } on AppException catch (error) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(userErrorMessage(error))),
              );
              return;
            }
            Navigator.pop(
              context,
              _SessionFormResult(
                startIso: start.toUtc().toIso8601String(),
                endIso: end.toUtc().toIso8601String(),
                durationMinutes: _durationMinutes,
                notes: _notes.text,
                fields: fields,
              ),
            );
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

