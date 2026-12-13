import 'dart:async';

import 'package:teacher_time_manager/app/connection_startup.dart';
import 'package:teacher_time_manager/app/cloud_gate.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/workspace_changes.dart';
import 'package:teacher_time_manager/domain/services/workspace_diagnostics.dart';
import 'package:teacher_time_manager/domain/services/agenda_edit_service.dart';
import 'package:teacher_time_manager/domain/services/agenda_shortcuts.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;

import 'package:teacher_time_manager/app/app_services.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/lesson_feedback_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/services/preferences_validation.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/lesson_feedback.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/agenda_day_stats.dart';
import 'package:teacher_time_manager/domain/services/agenda_conflict_policy.dart';
import 'package:teacher_time_manager/domain/services/custom_task_service.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/home_dashboard_service.dart';
import 'package:teacher_time_manager/domain/services/home_toolbar_order.dart';
import 'package:teacher_time_manager/domain/services/home_undo_stack.dart';
import 'package:teacher_time_manager/domain/services/holiday_display.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/month_agenda_aggregator.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/student_block_colors.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/lesson_block_markers.dart';
import 'package:teacher_time_manager/domain/services/lesson_server_commit.dart';
import 'package:teacher_time_manager/domain/services/student_hour_bonus.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_layout.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/home/ui/home_quick_add_dialog.dart';
import 'package:teacher_time_manager/modules/home/ui/home_agenda_controls.dart';
import 'package:teacher_time_manager/modules/home/ui/student_color_dialog.dart';
import 'package:teacher_time_manager/modules/home/ui/home_sidebar.dart';
import 'package:teacher_time_manager/modules/home/ui/month_agenda_panel.dart';
import 'package:teacher_time_manager/modules/home/ui/week_agenda_panel.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/lesson_feedback_dialog.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/student_profile_fields.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/trial_conversion_prompt.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.database,
    this.clock = const SystemAppClock(),
    this.onOpenStats,
    this.reloadToken = 0,
  });

  final Database database;
  final AppClock clock;
  final VoidCallback? onOpenStats;
  final int reloadToken;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final AgendaRepository _repo;
  late final HomeDashboardService _dashboard;
  late final TutoringCommands _commands;
  late final CustomTaskService _customTasksService;
  final _undoStack = HomeUndoStack();
  late final UserSettingsRepository _settings;
  var _toolbarOrder = List<String>.from(kHomeToolbarDefaultOrder);

  var _mode = 'week';
  var _showSalary = true;
  var _showTrialStar = true;
  var _showLessonPrep = true;
  var _showHolidaySticker = true;
  Map<String, bool> _prepDoneByKey = {};
  Map<String, HolidayInfo> _holidays = {};
  var _loading = true;
  String? _error;
  String _toast = '';
  WeekAgenda? _week;
  MonthAgenda? _month;
  AgendaTaskFocus _focus = const AgendaTaskFocus();
  List<CustomTask> _todayTasks = const [];
  String _studentFilter = '';
  int? _teachingWeek;
  DateTime? _weekAnchor;
  String? _yearMonth;
  var _addingTask = false;
  String? _agendaPickDate;
  var _agendaPickToken = 0;
  var _sidebarReloadToken = 0;
  var _sidebarCollapsed = false;
  Timer? _focusAlignTimer;
  Timer? _focusTickTimer;

  @override
  void initState() {
    super.initState();
    WorkspaceChanges.forDatabase(widget.database).addListener(_remoteChanged);
    WorkspaceDiagnostics.of(widget.database)?.event('page.init', page: 'home');
    _repo = AgendaRepository(widget.database);
    _dashboard = HomeDashboardService(_repo, clock: widget.clock);
    _commands = TutoringCommands(_repo, clock: widget.clock);
    _customTasksService = CustomTaskService(_repo, clock: widget.clock);
    _settings = UserSettingsRepository(widget.database);
    _toolbarOrder =
        normalizeHomeToolbarOrder(_settings.getHomeToolbarOrderRaw());
    _sidebarCollapsed = _settings.isHomeSidebarCollapsed();
    final prefs = _settings.getPreferences();
    _showTrialStar = prefs.showTrialStar;
    _showLessonPrep = prefs.showLessonPrep;
    _showHolidaySticker = prefs.showHolidaySticker;
    _prepDoneByKey = _repo.listLessonPrepDone();
    _undoStack.addListener(_onUndoStackChanged);
    _scheduleFocusTick();
    _reload();
  }

  @override
  void dispose() {
    _focusAlignTimer?.cancel();
    _focusTickTimer?.cancel();
    WorkspaceChanges.forDatabase(widget.database)
        .removeListener(_remoteChanged);
    WorkspaceDiagnostics.of(widget.database)
        ?.event('page.dispose', page: 'home');
    _undoStack.removeListener(_onUndoStackChanged);
    super.dispose();
  }

  /// 与周视图时刻线同节奏：对齐到下一整分后，每分钟只重读当前/下一任务。
  void _scheduleFocusTick() {
    _focusAlignTimer?.cancel();
    _focusTickTimer?.cancel();
    final now = widget.clock.now();
    final nextMinute =
        DateTime(now.year, now.month, now.day, now.hour, now.minute + 1);
    var delay = nextMinute.difference(now);
    if (delay <= Duration.zero) {
      delay = const Duration(minutes: 1);
    }
    _focusAlignTimer = Timer(delay, () {
      _refreshFocusOnly();
      _focusTickTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        _refreshFocusOnly();
      });
    });
  }

  void _refreshFocusOnly() {
    if (!mounted) return;
    setState(() {
      _focus = _dashboard.loadFocus();
    });
  }

  void _remoteChanged() {
    if (mounted) _reload();
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clock != widget.clock) {
      _scheduleFocusTick();
    }
    if (oldWidget.reloadToken != widget.reloadToken) {
      // Refresh data without replacing the page or its open editor subtree.
      _reload();
    }
  }

  void _onUndoStackChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _confirmCompletedLesson(String sessionId) async {
    final client = CloudAccountScope.clientOf(context);
    final store = CloudAccountScope.syncOf(context);
    if (client == null || store == null) return;
    await LessonServerCommit.confirm(
        client: client, store: store, sessionId: sessionId);
  }

  bool _allowWrite() {
    try {
      assertDatabaseWritable(widget.database);
      return true;
    } on AppException catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(userErrorMessage(error))),
      );
      return false;
    }
  }

  void _recordUndo({
    required String label,
    required VoidCallback undo,
    required VoidCallback redo,
  }) {
    _undoStack.push(
      HomeUndoEntry(
        label: label,
        undo: undo,
        redo: redo,
      ),
    );
  }

  Future<void> _performUndo() async {
    if (!_allowWrite()) return;
    if (!_undoStack.canUndo) return;
    final label = _undoStack.undoLabel;
    try {
      _undoStack.undo();
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已回撤：${label ?? '上一步'}')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userErrorMessage(error)),
        ),
      );
    }
  }

  Future<void> _performRedo() async {
    if (!_allowWrite()) return;
    if (!_undoStack.canRedo) return;
    final label = _undoStack.redoLabel;
    try {
      _undoStack.redo();
      await _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已恢复：${label ?? '下一步'}')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userErrorMessage(error)),
        ),
      );
    }
  }

  Future<void> _reload({
    int? teachingWeek,
    DateTime? weekAnchor,
    String? yearMonth,
  }) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prefs = _settings.getPreferences();
      final grid = resolveAgendaGridHours(
        startTime: prefs.wakeTime,
        endTime: prefs.sleepTime,
      );
      final week = _dashboard.loadWeek(
        teachingWeek:
            weekAnchor != null ? null : (teachingWeek ?? _teachingWeek),
        anchor: weekAnchor ?? _weekAnchor,
        gridStartHour: grid.startHour,
        gridEndHour: grid.endHour,
      );
      final month = _dashboard.loadMonth(yearMonth: yearMonth ?? _yearMonth);
      final focus = _dashboard.loadFocus();
      final todayTasks = _dashboard.listTodayCustomTasks();
      final prep = _repo.listLessonPrepDone();
      final holidays = mergeHolidayYears(
        yearsFromDateKeys([
          week.weekStart,
          week.weekEnd,
          month.monthStart,
          month.monthEnd,
          for (final day in month.days) day.date,
        ]),
        _repo.listPublicHolidays,
      );
      if (!mounted) return;
      setState(() {
        _week = week;
        _month = month;
        _focus = focus;
        _todayTasks = todayTasks;
        _teachingWeek = week.weekIndex;
        // 存本地周一，不用 weekStart 的 UTC 时刻（东八区会落在周日，重载后跳到上一周）。
        _weekAnchor = week.days.isNotEmpty
            ? parseDateOnly(week.days.first.date)
            : null;
        _yearMonth = month.yearMonth;
        _showTrialStar = prefs.showTrialStar;
        _showLessonPrep = prefs.showLessonPrep;
        _showHolidaySticker = prefs.showHolidaySticker;
        _sidebarCollapsed = _settings.isHomeSidebarCollapsed();
        _prepDoneByKey = prep;
        _holidays = holidays;
        _sidebarReloadToken += 1;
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

  Future<void> _toggleLessonPrep(AgendaBlock block) async {
    if (!_allowWrite()) return;
    final key = lessonPrepKeyFor(block);
    if (key == null) return;
    final next = !(_prepDoneByKey[key] == true);
    _repo.setLessonPrepDone(
      prepKey: key,
      done: next,
      nowIso: widget.clock.now().toUtc().toIso8601String(),
    );
    setState(() {
      _prepDoneByKey = {..._prepDoneByKey, key: next};
    });
  }

  Future<void> _saveStudentProfile(
    String classId,
    StudentProfileValues profile,
  ) async {
    if (!_allowWrite()) return;
    final existing = _repo.classById(classId);
    if (existing == null) {
      throw const AppException('学生不存在');
    }
    TutoringService(_repo, clock: widget.clock).upsertStudent(
      id: existing.id,
      name: existing.name,
      subject: existing.subject,
      gradeLevel: existing.gradeLevel,
      customHourlyRate: existing.customHourlyRate,
      institutionId: existing.institutionId,
      defaultDurationMinutes: existing.defaultDurationMinutes,
      defaultLocation: existing.defaultLocation,
      province: existing.province,
      city: existing.city,
      textbookVersionPreset: profile.textbookVersionPreset,
      textbookVersionCustom: profile.textbookVersionCustom,
      academicPerformance: profile.academicPerformance,
      schoolProgress: profile.schoolProgress,
      isActive: existing.isActive,
    );
    await _reload();
  }

  List<({String id, String name, String subject})> _weekStudents() {
    // 对照旧版：全部活跃且非试听池班级，而不仅是本周已出现的块。
    return [
      for (final item in _repo.listClasses())
        if (item.isActive &&
            !isTrialPoolClass(name: item.name, subject: item.subject))
          (id: item.id, name: item.name, subject: item.subject),
    ]..sort((a, b) => a.name.compareTo(b.name));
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
    // 记课后暂不弹出课后反馈。课块菜单「撰写反馈」仍可手动进入。
  }

  Future<void> _offerTrialConversion(TutoringSession session) async {
    try {
      final converted = await promptTrialConversion(
        context: context,
        tutoring: TutoringService(_repo, clock: widget.clock),
        session: session,
        institutions: RulesInstitutionService.pickableInstitutions(_repo),
      );
      if (!mounted) return;
      if (converted) {
        _toast = '已转化为正式学生';
        await _reload();
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userErrorMessage(error),
          ),
        ),
      );
    }
  }

  Future<void> _updateTrialKind(AgendaBlock block, String trialKind) async {
    if (!_allowWrite()) return;
    final sessionId = block.meta?.sessionId;
    if (sessionId == null || sessionId.isEmpty) {
      throw const AppException('找不到试听课记录');
    }
    final previous = normalizeTrialKind(block.meta?.trialKind);
    _commands.updateTrialKind(sessionId: sessionId, trialKind: trialKind);
    _recordUndo(
      label: '修改试听类型',
      undo: () =>
          _commands.updateTrialKind(sessionId: sessionId, trialKind: previous),
      redo: () =>
          _commands.updateTrialKind(sessionId: sessionId, trialKind: trialKind),
    );
    await _reload();
  }

  Future<void> _moveAgendaBlock(AgendaBlock block, DateTime target) async {
    if (!_allowWrite()) return;
    if (!canDragAgendaBlock(block))
      throw const AppException('已记课和鸽子课不能拖动，请先按记课规则取消');
    if (block.category == AgendaCategory.school) {
      final action = AgendaEditService(_repo, clock: widget.clock)
          .moveSchool(block, target);
      _recordUndo(label: '移动学校课次', undo: action.undo, redo: action.redo);
      await _reload();
    } else {
      final duration =
          DateTime.parse(block.end).difference(DateTime.parse(block.start));
      await _saveBlockTime(
          block,
          snapAgendaTime(target).toUtc().toIso8601String(),
          snapAgendaTime(target).add(duration).toUtc().toIso8601String());
    }
  }

  Future<void> _pasteAgendaBlocks(
      List<AgendaBlock> blocks, DateTime target) async {
    assertDatabaseWritable(_repo.db);
    final action =
        AgendaEditService(_repo, clock: widget.clock).paste(blocks, target);
    _recordUndo(
        label: '粘贴 ${blocks.length} 个任务', undo: action.undo, redo: action.redo);
    await _reload();
  }

  Future<void> _saveBlockTime(
    AgendaBlock block,
    String startIso,
    String endIso,
  ) async {
    if (!_allowWrite()) return;
    final mutation = AgendaEditService(_repo, clock: widget.clock)
        .changeTaskTime(block, startIso, endIso);
    _recordUndo(label: '修改上课时间', undo: mutation.undo, redo: mutation.redo);
    _toast = '上课时间已更新';
    await _reload();
    if (mounted && _toast.isNotEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_toast)));
    }
  }

  Future<bool> _confirmCancelDeletedStudentLesson() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('学生已删除'),
        content: const Text(
          '该学生已被删除。取消记课将删除该课程信息（课表上不再保留）。是否继续？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('返回'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('取消记课并删除'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  void _restoreSessionSnapshot(TutoringSession session) {
    _repo.upsertSession(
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
      nowIso: widget.clock.now().toUtc().toIso8601String(),
    );
  }

  void _markBlockCompleted(AgendaBlock block, {bool noShow = false}) {
    if (block.category == AgendaCategory.custom) {
      _commands.toggleCustomTask(
        id: block.meta!.customTaskId!,
        completed: true,
      );
      return;
    }
    if (block.meta?.lessonType == 'trial' && block.meta?.sessionId != null) {
      _commands.markTrialCompleted(block.meta!.sessionId!, noShow: noShow);
    } else if (block.meta?.scheduleId != null &&
        block.meta?.occurrenceDate != null &&
        block.meta?.scheduleMissing != true) {
      _commands.markOccurrenceCompleted(
        noShow: noShow,
        scheduleId: block.meta!.scheduleId!,
        occurrenceDate: block.meta!.occurrenceDate!,
        startIso: block.start,
        endIso: block.end,
        sessionId: block.meta?.sessionId,
        occurrenceKey: block.meta?.occurrenceKey,
      );
    } else if (block.meta?.sessionId != null && block.meta?.classId != null) {
      _commands.recordOrphanCompleted(
        noShow: noShow,
        sessionId: block.meta!.sessionId!,
        classId: block.meta!.classId!,
        startIso: block.start,
        endIso: block.end,
      );
    }
  }

  void _cancelBlockCompleted(AgendaBlock block) {
    if (block.category == AgendaCategory.custom) {
      _commands.toggleCustomTask(
        id: block.meta!.customTaskId!,
        completed: false,
      );
      return;
    }
    if (block.meta?.lessonType == 'trial' && block.meta?.sessionId != null) {
      _commands.cancelTrialCompleted(block.meta!.sessionId!);
    } else if (block.meta?.scheduleId != null &&
        block.meta?.occurrenceDate != null &&
        block.meta?.scheduleMissing != true) {
      _commands.cancelOccurrenceCompleted(
        scheduleId: block.meta!.scheduleId!,
        occurrenceDate: block.meta!.occurrenceDate!,
        sessionId: block.meta?.sessionId,
        occurrenceKey: block.meta?.occurrenceKey,
      );
    } else if (block.meta?.sessionId != null) {
      _commands.cancelOrphanCompleted(block.meta!.sessionId!);
    }
  }

  Future<String> _cancelCompleteWithPolicy(AgendaBlock block) async {
    if (block.category == AgendaCategory.custom) {
      _cancelBlockCompleted(block);
      _recordUndo(
        label: '取消完成自定义任务',
        undo: () => _markBlockCompleted(block),
        redo: () => _cancelBlockCompleted(block),
      );
      return '已取消记课';
    }

    final sessionId = _commands.completedSessionIdOf(block);
    final session = sessionId == null ? null : _repo.sessionById(sessionId);
    final classId = block.meta?.classId ?? session?.classId;
    final isTrial = block.meta?.lessonType == 'trial' ||
        session?.lessonType == LessonType.trial;
    // 试听挂在「试听课池」班级上，不能当「学生已删除」删掉整节试听。
    if (sessionId != null && !isTrial && _commands.isStudentDeleted(classId)) {
      final confirmed = await _confirmCancelDeletedStudentLesson();
      if (!confirmed) return '';
      final snapshot = _repo.sessionById(sessionId);
      if (snapshot == null) {
        throw const AppException('课时记录不存在');
      }
      _commands.purgeCompletedLessonForDeletedStudent(sessionId);
      _recordUndo(
        label: '取消记课（已删学生）',
        undo: () => _restoreSessionSnapshot(snapshot),
        redo: () => _commands.purgeCompletedLessonForDeletedStudent(sessionId),
      );
      return '已删除该课程信息';
    }

    _cancelBlockCompleted(block);
    _recordUndo(
      label: '取消记课',
      undo: () => _markBlockCompleted(block),
      redo: () => _cancelBlockCompleted(block),
    );
    return '已取消记课';
  }

  ({VoidCallback undo, VoidCallback redo})? _captureDeleteLessonRestore(
    AgendaBlock block,
  ) {
    if (block.meta?.lessonType == 'trial' && block.meta?.sessionId != null) {
      final session = _repo.sessionById(block.meta!.sessionId!);
      if (session == null) return null;
      return (
        undo: () => _restoreSessionSnapshot(session),
        redo: () => _commands.deletePendingLesson(block),
      );
    }

    final scheduleId = block.meta?.scheduleId;
    final occurrenceDate = block.meta?.occurrenceDate;
    if (scheduleId == null || occurrenceDate == null) {
      if (block.meta?.sessionId != null) {
        final session = _repo.sessionById(block.meta!.sessionId!);
        if (session == null) return null;
        return (
          undo: () => _restoreSessionSnapshot(session),
          redo: () => _commands.deletePendingLesson(block),
        );
      }
      return null;
    }

    final schedules =
        _repo.listSchedules().where((item) => item.id == scheduleId);
    if (schedules.isEmpty) return null;
    final schedule = schedules.first;

    if (schedule.recurrence == TutoringRecurrence.dates) {
      final dates = [...schedule.selectedDates];
      return (
        undo: () {
          _repo.upsertSchedule(
            id: schedule.id,
            classId: schedule.classId,
            dayOfWeek: schedule.dayOfWeek,
            startTime: schedule.startTime,
            endTime: schedule.endTime,
            effectiveFrom: dates.isEmpty ? schedule.effectiveFrom : dates.first,
            effectiveTo: schedule.effectiveTo,
            recurrence: TutoringRecurrence.dates,
            selectedDates: dates,
            nowIso: widget.clock.now().toUtc().toIso8601String(),
          );
        },
        redo: () => _commands.deletePendingLesson(block),
      );
    }

    if (schedule.recurrence == TutoringRecurrence.once) {
      return (
        undo: () {
          _repo.upsertSchedule(
            id: schedule.id,
            classId: schedule.classId,
            dayOfWeek: schedule.dayOfWeek,
            startTime: schedule.startTime,
            endTime: schedule.endTime,
            effectiveFrom: schedule.effectiveFrom,
            effectiveTo: schedule.effectiveTo,
            recurrence: TutoringRecurrence.once,
            nowIso: widget.clock.now().toUtc().toIso8601String(),
          );
        },
        redo: () => _commands.deletePendingLesson(block),
      );
    }

    // weekly / biweekly → skip session；回撤即去掉 skip
    return (
      undo: () {
        final key = block.meta?.occurrenceKey ??
            buildOccurrenceKey(scheduleId, occurrenceDate);
        final templateDate = occurrenceKeyTemplateDate(key) ?? occurrenceDate;
        final sessions = _repo.listSessions();
        for (final session in sessions) {
          if (session.status == TutoringSessionStatus.cancelled &&
              session.notes.contains(occurrenceSkipNote) &&
              (session.occurrenceKey == key ||
                  (session.linkedScheduleId == scheduleId &&
                      (toLocalDateString(
                                DateTime.parse(session.scheduledAt),
                              ) ==
                              occurrenceDate ||
                          toLocalDateString(
                                DateTime.parse(session.scheduledAt),
                              ) ==
                              templateDate ||
                          sessionActualDate(session) == occurrenceDate ||
                          sessionActualDate(session) == templateDate)))) {
            _repo.deleteSessionPermanently(session.id);
          }
        }
      },
      redo: () => _commands.deletePendingLesson(block),
    );
  }

  Future<void> _handleBatchBlockAction(
    List<AgendaBlock> blocks,
    BatchBlockAction action,
  ) async {
    if (!_allowWrite()) return;
    final target = <AgendaBlock>[
      for (final block in blocks)
        if (action == BatchBlockAction.deleteLesson ||
            block.category == AgendaCategory.tutoring)
          block,
    ];
    if (target.isEmpty) return;
    try {
      switch (action) {
        case BatchBlockAction.complete:
          for (final block in target) {
            if (!canMarkComplete(block)) continue;
            _markBlockCompleted(block);
          }
          _recordUndo(
            label: '批量记课完成',
            undo: () {
              for (final block in target) {
                if (!canCancelComplete(block) &&
                    block.meta?.completionStatus != 'completed') {
                  // after undo reload state differs; best-effort cancel
                }
                try {
                  _cancelBlockCompleted(block);
                } catch (_) {}
              }
            },
            redo: () {
              for (final block in target) {
                try {
                  _markBlockCompleted(block);
                } catch (_) {}
              }
            },
          );
          _toast = '已批量记课完成';
          break;
        case BatchBlockAction.cancelComplete:
          for (final block in target) {
            if (!canCancelComplete(block)) continue;
            final message = await _cancelCompleteWithPolicy(block);
            if (message.isEmpty) continue;
          }
          _toast = '已批量取消记课';
          break;
        case BatchBlockAction.deleteLesson:
          final deletable = target
              .where((block) =>
                  block.category != AgendaCategory.tutoring ||
                  canDeleteLesson(block))
              .toList();
          if (deletable.isEmpty) return;
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('批量删除'),
              content: Text('确定删除选中的 ${deletable.length} 项？'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('删除'),
                ),
              ],
            ),
          );
          if (confirmed != true || !mounted) return;
          final restores = <({VoidCallback undo, VoidCallback redo})>[];
          for (final block in deletable) {
            if (block.category == AgendaCategory.custom) {
              final id = block.meta?.customTaskId;
              final task = id == null ? null : _repo.customTaskById(id);
              if (task == null) continue;
              _customTasksService.delete(task.id);
              restores.add((
                undo: () {
                  _customTasksService.upsert(
                    id: task.id,
                    typeLabel: task.typeLabel,
                    title: task.title,
                    color: task.color,
                    scheduledAt: task.scheduledAt,
                    durationMinutes: task.durationMinutes,
                    notes: task.notes,
                    status: task.status,
                    salaryAmount: task.salaryAmount,
                  );
                },
                redo: () => _customTasksService.delete(task.id),
              ));
              continue;
            }
            if (block.category == AgendaCategory.school) {
              if (!block.id.startsWith('school:')) continue;
              final entry = _repo.entryById(block.id.substring(7));
              if (entry == null) continue;
              _repo.deleteScheduleEntry(entry.id);
              restores.add((
                undo: () {
                  _repo.upsertScheduleEntry(
                    id: entry.id,
                    teachingWeek: entry.teachingWeek,
                    courseId: entry.courseId,
                    dayOfWeek: entry.dayOfWeek,
                    startTime: entry.startTime,
                    endTime: entry.endTime,
                    isCancelled: entry.isCancelled,
                    notes: entry.notes,
                    nowIso: widget.clock.now().toUtc().toIso8601String(),
                  );
                },
                redo: () => _repo.deleteScheduleEntry(entry.id),
              ));
              continue;
            }
            final restore = _captureDeleteLessonRestore(block);
            _commands.deletePendingLesson(block);
            if (restore != null) restores.add(restore);
          }
          if (restores.isNotEmpty) {
            _recordUndo(
              label: '批量删除',
              undo: () {
                for (final item in restores.reversed) {
                  item.undo();
                }
              },
              redo: () {
                for (final item in restores) {
                  item.redo();
                }
              },
            );
          }
          _toast = '已批量删除';
          break;
      }
      await _reload();
      if (mounted && _toast.isNotEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_toast)));
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userErrorMessage(error)),
        ),
      );
      rethrow;
    }
  }

  Future<void> _handleBlockAction(AgendaBlock block, BlockAction action) async {
    if (!_allowWrite()) return;
    try {
      _toast = '';
      switch (action) {
        case BlockAction.complete:
        case BlockAction.noShow:
          final noShow = action == BlockAction.noShow;
          if (block.category != AgendaCategory.custom) {
            final store = CloudAccountScope.syncOf(context);
            if (store != null &&
                store.generation != null &&
                store.hasOpenBatch) {
              throw const AppException('已有同步正在提交，请稍后再记课');
            }
          }
          TutoringSession? completed;
          var acted = false;
          if (block.category == AgendaCategory.custom) {
            _markBlockCompleted(block);
            acted = true;
            _recordUndo(
              label: '完成自定义任务',
              undo: () => _cancelBlockCompleted(block),
              redo: () => _markBlockCompleted(block, noShow: noShow),
            );
          } else if (block.meta?.lessonType == 'trial' &&
              block.meta?.sessionId != null) {
            completed = _commands.markTrialCompleted(block.meta!.sessionId!);
            acted = true;
            _recordUndo(
              label: '记课完成',
              undo: () => _cancelBlockCompleted(block),
              redo: () => _markBlockCompleted(block, noShow: noShow),
            );
          } else if (block.meta?.scheduleId != null &&
              block.meta?.occurrenceDate != null &&
              block.meta?.scheduleMissing != true) {
            completed = _commands.markOccurrenceCompleted(
              noShow: noShow,
              scheduleId: block.meta!.scheduleId!,
              occurrenceDate: block.meta!.occurrenceDate!,
              startIso: block.start,
              endIso: block.end,
              sessionId: block.meta?.sessionId,
              occurrenceKey: block.meta?.occurrenceKey,
            );
            acted = true;
            _recordUndo(
              label: '记课完成',
              undo: () => _cancelBlockCompleted(block),
              redo: () => _markBlockCompleted(block, noShow: noShow),
            );
          } else if (block.meta?.sessionId != null &&
              block.meta?.classId != null) {
            completed = _commands.recordOrphanCompleted(
              noShow: noShow,
              sessionId: block.meta!.sessionId!,
              classId: block.meta!.classId!,
              startIso: block.start,
              endIso: block.end,
            );
            acted = true;
            _recordUndo(
              label: '记课完成',
              undo: () => _cancelBlockCompleted(block),
              redo: () => _markBlockCompleted(block, noShow: noShow),
            );
          }
          if (!acted) {
            throw const AppException('无法记课：缺少有效的排课或课次信息');
          }
          if (completed != null) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('提交中…')),
              );
            }
            try {
              await _confirmCompletedLesson(completed.id);
            } on LessonAmountPending catch (error) {
              _toast = error.message;
            } catch (error) {
              final message = userErrorMessage(error);
              if (message.contains('没有保存') || message.contains('无法连接')) {
                _cancelBlockCompleted(block);
              }
              rethrow;
            }
          }
          if (_toast.isEmpty) {
            _toast = noShow ? '已记录鸽子课（学生未出勤）' : '已记课完成';
          }
          if (completed != null && !noShow) {
            if (completed.lessonType == LessonType.trial) {
              await _offerTrialConversion(completed);
            } else {
              await _offerFeedback(completed);
            }
          }
        case BlockAction.cancelComplete:
          final message = await _cancelCompleteWithPolicy(block);
          if (message.isEmpty) return;
          _toast = message;
        case BlockAction.feedback:
          final sessionId = block.meta?.sessionId?.trim() ?? '';
          if (sessionId.isEmpty) {
            throw const AppException('该课次还没有记课记录，无法写反馈');
          }
          final session = _repo.sessionById(sessionId);
          if (session == null) {
            throw const AppException('找不到该课次');
          }
          await _openFeedback(session);
          return;
        case BlockAction.editTime:
          return;
        case BlockAction.deleteCustom:
          final id = block.meta?.customTaskId;
          if (id == null) throw const AppException('无法删除该任务');
          final existing = _repo.customTaskById(id);
          if (existing == null) throw const AppException('任务不存在');
          _customTasksService.delete(id);
          _recordUndo(
            label: '删除自定义任务',
            undo: () {
              _customTasksService.upsert(
                id: existing.id,
                typeLabel: existing.typeLabel,
                title: existing.title,
                color: existing.color,
                scheduledAt: existing.scheduledAt,
                durationMinutes: existing.durationMinutes,
                notes: existing.notes,
                status: existing.status,
                salaryAmount: existing.salaryAmount,
              );
            },
            redo: () => _customTasksService.delete(existing.id),
          );
          _toast = '自定义任务已删除';
        case BlockAction.deleteLesson:
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('删除本节课'),
              content: Text(
                block.meta?.lessonType == 'trial' ? '确定删除这节试听课？' : '确定删除本节辅导课？',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('删除'),
                ),
              ],
            ),
          );
          if (confirmed != true || !mounted) return;
          final restore = _captureDeleteLessonRestore(block);
          _commands.deletePendingLesson(block);
          if (restore != null) {
            _recordUndo(
              label: '删除本节课',
              undo: restore.undo,
              redo: restore.redo,
            );
          }
          _toast = '已删除本节课';
        case BlockAction.convertTrial:
          final sessionId = block.meta?.sessionId?.trim() ?? '';
          if (sessionId.isEmpty) {
            throw const AppException('找不到试听课记录');
          }
          final session = _repo.sessionById(sessionId);
          if (session == null) {
            throw const AppException('试听课不存在');
          }
          await _offerTrialConversion(session);
          return;
        case BlockAction.cancelTrialConversion:
          final sessionId = block.meta?.sessionId?.trim() ?? '';
          if (sessionId.isEmpty) {
            throw const AppException('找不到试听课记录');
          }
          final session = _repo.sessionById(sessionId);
          if (session == null) {
            throw const AppException('试听课不存在');
          }
          final studentName = extractTrialStudentName(session.notes);
          final ok = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('取消转化'),
              content: Text(
                studentName.isEmpty
                    ? '确定取消该试听的转化？已转化出的学生将被停用，未结算的转化奖励会撤回。'
                    : '确定取消「$studentName」的试听转化？已转化出的学生将被停用，未结算的转化奖励会撤回。',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('返回'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('取消转化'),
                ),
              ],
            ),
          );
          if (ok != true || !mounted) return;
          TutoringService(_repo, clock: widget.clock)
              .cancelTrialConversion(sessionId);
          _toast = '已取消试听转化';
        case BlockAction.editColor:
          await _editBlockColor(block);
          if (_toast.isEmpty) return;
      }
      await _reload();
      if (mounted && _toast.isNotEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_toast)));
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userErrorMessage(error)),
        ),
      );
    }
  }

  Future<void> _editBlockColor(AgendaBlock block) async {
    if (!_allowWrite()) return;
    final nowIso = widget.clock.now().toUtc().toIso8601String();
    final completedColors = _repo.completedBlockColors();
    if (block.category == AgendaCategory.tutoring) {
      final classId = block.meta?.classId?.trim();
      if (classId == null || classId.isEmpty) {
        throw const AppException('无法编辑该学生颜色');
      }
      final klass = _repo.classById(classId);
      final lessonCompleted = block.meta?.completionStatus == 'completed';
      if (lessonCompleted) {
        final picked = await showStudentColorDialog(
          context: context,
          studentName: '已记课',
          title: '记课完成颜色（全部统一）',
          fillHex: completedColors.fill,
          accentHex: completedColors.accent,
          defaultFill: defaultStudentCompletedFill,
          defaultAccent: defaultStudentAccent,
          restoreDefaultLabel: '还原紫罗兰',
          allowRestorePrevious: false,
        );
        if (picked == null || !mounted) return;
        _repo.updateCompletedBlockColors(
          fillColor: picked.fillHex,
          accentColor: picked.accentHex,
        );
        final conflictCount = _repo.resetConflictingPendingStudentColors(
          completedFillHex: effectiveCompletedFillHex(picked.fillHex),
          nowIso: nowIso,
        );
        _toast = conflictCount > 0
            ? '记课完成颜色已保存；有 $conflictCount 名学生的未记课颜色与之冲突，已还原为默认紫罗兰'
            : '记课完成颜色已保存';
        return;
      }
      final prev = _repo.tutoringPrevBlockColors(classId);
      final picked = await showStudentColorDialog(
        context: context,
        studentName: klass?.name ?? block.title,
        fillHex: klass?.blockFillColor,
        accentHex: klass?.blockAccentColor,
        previousFillHex: prev.fill,
        previousAccentHex: prev.accent,
        restoreDefaultLabel: '还原紫罗兰',
        reservedFillHex: effectiveCompletedFillHex(completedColors.fill),
        reservedHint: '未记课颜色不能使用记课完成色',
      );
      if (picked == null || !mounted) return;
      if (pendingFillReserved(
        pendingFillHex: picked.fillHex ?? defaultStudentFillHex,
        completedFillHex: completedColors.fill,
      )) {
        throw const AppException('未记课颜色不能使用记课完成色');
      }
      _repo.updateClassBlockColors(
        classId: classId,
        fillColor: picked.fillHex,
        accentColor: picked.accentHex,
        nowIso: nowIso,
      );
      _toast = '学生颜色已保存';
      return;
    }
    if (block.category == AgendaCategory.school) {
      final courseId = block.meta?.courseId?.trim();
      if (courseId == null || courseId.isEmpty) {
        throw const AppException('无法编辑该课程颜色');
      }
      final course = _repo.courseById(courseId);
      final fallbackAccent =
          parseHexColor(course?.color) ?? defaultSchoolAccent;
      final prev = _repo.coursePrevBlockColors(courseId);
      final picked = await showStudentColorDialog(
        context: context,
        studentName: course?.name ?? block.title,
        fillHex: course?.blockFillColor,
        accentHex: course?.blockAccentColor,
        previousFillHex: prev.fill,
        previousAccentHex: prev.accent,
        defaultFill: deriveFillFromAccent(fallbackAccent),
        defaultAccent: fallbackAccent,
        restoreDefaultLabel: '恢复默认',
      );
      if (picked == null || !mounted) return;
      _repo.updateCourseBlockColors(
        courseId: courseId,
        fillColor: picked.fillHex,
        accentColor: picked.accentHex,
        nowIso: nowIso,
      );
      _toast = '课程颜色已保存';
      return;
    }
    if (block.category == AgendaCategory.custom) {
      final taskId = block.meta?.customTaskId?.trim();
      if (taskId == null || taskId.isEmpty) {
        throw const AppException('无法编辑该任务颜色');
      }
      final task = _repo.customTaskById(taskId);
      if (block.meta?.completionStatus == 'completed') {
        final colors = _repo.customCompletedBlockColors();
        final picked = await showStudentColorDialog(
          context: context,
          studentName: '已完成任务',
          title: '任务完成颜色（自建任务统一）',
          fillHex: colors.fill,
          accentHex: colors.accent,
          defaultFill: defaultStudentCompletedFill,
          defaultAccent: defaultStudentAccent,
          restoreDefaultLabel: '恢复默认',
          allowRestorePrevious: false,
        );
        if (picked == null || !mounted) return;
        _repo.updateCustomCompletedBlockColors(
            fillColor: picked.fillHex, accentColor: picked.accentHex);
        _toast = '任务完成颜色已保存';
        return;
      }
      final picked = await showStudentColorDialog(
        context: context,
        studentName: task?.title ?? block.title,
        accentHex: task?.color,
        previousAccentHex: _repo.customTaskPrevColor(taskId),
        defaultFill: defaultCustomFill,
        defaultAccent: defaultCustomAccent,
        restoreDefaultLabel: '恢复默认',
        singleColor: true,
      );
      if (picked == null || !mounted) return;
      _customTasksService.updateColor(
        taskId,
        picked.accentHex ?? picked.fillHex ?? defaultCustomAccentHex,
      );
      _toast = '任务颜色已保存';
      return;
    }
    throw const AppException('该任务不能改颜色');
  }

  Future<void> _dropCommonTemplate(
    CommonTaskTemplate template,
    DateTime at,
  ) async {
    if (!_allowWrite()) return;
    try {
      final created = _customTasksService.createFromTemplate(
        template: template,
        scheduledAt: at,
      );
      _recordUndo(
        label: '添加常用任务',
        undo: () => _customTasksService.delete(created.id),
        redo: () {
          _customTasksService.upsert(
            id: created.id,
            typeLabel: created.typeLabel,
            title: created.title,
            color: created.color,
            scheduledAt: created.scheduledAt,
            durationMinutes: created.durationMinutes,
            notes: created.notes,
            status: created.status,
          );
        },
      );
      setState(() => _toast = '已添加「${created.title}」');
      _reload();
    } catch (error) {
      if (!mounted) return;
      setState(() => _toast = userErrorMessage(error));
    }
  }

  void _toggleTodayTask(CustomTask task) {
    if (!_allowWrite()) return;
    final nextStatus = task.status == CustomTaskStatus.done
        ? CustomTaskStatus.planned
        : CustomTaskStatus.done;
    _customTasksService.upsert(
      id: task.id,
      typeLabel: task.typeLabel,
      title: task.title,
      color: task.color,
      scheduledAt: task.scheduledAt,
      durationMinutes: task.durationMinutes,
      status: nextStatus,
      notes: task.notes,
    );
    _reload();
  }

  void _goToWeekFromMonth(String weekStartDate) {
    final semester = _dashboard.activeSemester;
    if (semester == null) {
      setState(() => _mode = 'week');
      return;
    }
    final weekIndex = computeWeekIndexFromDate(
      parseDateOnly(weekStartDate),
      semester,
    );
    setState(() => _mode = 'week');
    _reload(teachingWeek: weekIndex);
  }

  void _shiftAgenda(int delta) {
    if (_mode == 'week') {
      final week = _week;
      final start = week != null && week.days.isNotEmpty
          ? parseDateOnly(week.days.first.date)
          : widget.clock.now();
      _reload(weekAnchor: addCalendarDays(start, delta * 7));
      return;
    }
    final current = resolveYearMonth(
      yearMonth: _yearMonth,
      anchor: widget.clock.now(),
    );
    final parts = current.split('-').map(int.parse).toList();
    final next = DateTime(parts[0], parts[1] + delta, 1);
    _reload(
      yearMonth: '${next.year}-${next.month.toString().padLeft(2, '0')}',
    );
  }

  void _goCurrentAgenda() {
    if (_mode == 'week') {
      _reload(weekAnchor: widget.clock.now());
      return;
    }
    _yearMonth = null;
    _reload(yearMonth: resolveYearMonth(anchor: widget.clock.now()));
  }

  String _toolbarStatsText(WeekAgenda? week, MonthAgenda? month) {
    final filterId = _studentFilter;
    var selectedName = '';
    if (filterId.isNotEmpty) {
      for (final item in _weekStudents()) {
        if (item.id == filterId) {
          selectedName = item.name;
          break;
        }
      }
    }

    bool visible(AgendaBlock block) {
      if (filterId.isEmpty) return true;
      return blockMatchesStudentFilter(
        block: block,
        filterClassId: filterId,
        selectedStudentName: selectedName,
      );
    }

    // 与当前周/月格子一致：本视图内 + 学生筛选后的辅导块。
    final blocks = _mode == 'week'
        ? [
            for (final day in week?.days ?? const <WeekAgendaDay>[])
              for (final block in day.blocks)
                if (visible(block)) block,
          ]
        : [
            for (final day in month?.days ?? const <MonthAgendaDay>[])
              if (day.inMonth)
                for (final block in day.blocks)
                  if (visible(block)) block,
          ];
    final stats = formatTutoringDayStatsLines(blocks);
    if (stats == null) return '—';
    return _showSalary ? '${stats.hours} ${stats.money}' : stats.hours;
  }

  String _toolbarPeriodText(WeekAgenda? week, MonthAgenda? month) {
    if (_mode == 'week') {
      if (week == null) return '—';
      // 无活动学期：只显示日期区间，不逼用户设学期。
      if (_dashboard.activeSemester == null) {
        return week.rangeLabel;
      }
      final weekLabel =
          week.teachingWeek == null ? '非教学周' : '第 ${week.teachingWeek} 教学周';
      return '$weekLabel  ${week.rangeLabel}';
    }
    return month?.rangeLabel ?? '—';
  }

  void _saveToolbarOrder(List<String> order) {
    if (!_allowWrite()) return;
    final normalized = normalizeHomeToolbarOrder(order.join(','));
    _settings.setHomeToolbarOrderRaw(encodeHomeToolbarOrder(normalized));
    setState(() => _toolbarOrder = normalized);
  }

  void _resetToolbarOrder() {
    if (!_allowWrite()) return;
    _settings.setHomeToolbarOrderRaw('');
    setState(() => _toolbarOrder = List<String>.from(kHomeToolbarDefaultOrder));
  }

  Widget _agendaToolbar(WeekAgenda? week, MonthAgenda? month,
      {double scale = 1}) {
    final students = _weekStudents();
    final filterValue =
        students.any((item) => item.id == _studentFilter) ? _studentFilter : '';
    final connection = CloudAccountScope.connectionOf(context);
    final byId = <String, HomeToolbarSlot>{
      'controls': HomeToolbarSlot(
        id: 'controls',
        width: HomeToolbarSizes.controls,
        decorated: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            StrictConflictButton(
              strict: AgendaConflictPolicy.strict,
              onChanged: (value) => setState(() {
                AgendaConflictPolicy.strict = value;
              }),
            ),
            const SizedBox(width: 4),
            SalaryVisibilityButton(
              showSalary: _showSalary,
              onChanged: (value) => setState(() => _showSalary = value),
            ),
            const SizedBox(width: 4),
            WeekMonthSwitch(
              mode: _mode,
              onChanged: (value) => setState(() => _mode = value),
            ),
            IconButton(
              tooltip: connection?.connectionOffline == true
                  ? '离线只读，点击重新连接'
                  : '刷新与同步',
              visualDensity: VisualDensity.compact,
              onPressed: () async {
                if (connection?.reconnect != null) {
                  await connection!.reconnect!();
                }
                if (mounted && !_loading) await _reload();
              },
              icon: ConnectionRefreshIcon(
                offline: connection?.connectionOffline ?? false,
                busy: connection?.connectionBusy ?? false,
              ),
            ),
          ],
        ),
      ),
      'stats': HomeToolbarSlot(
        id: 'stats',
        width: HomeToolbarSizes.stats,
        child: ToolbarEllipsisText(_toolbarStatsText(week, month)),
      ),
      'period': HomeToolbarSlot(
        id: 'period',
        width: HomeToolbarSizes.period,
        child: ToolbarEllipsisText(_toolbarPeriodText(week, month)),
      ),
      'student': HomeToolbarSlot(
        id: 'student',
        width: HomeToolbarSizes.student,
        child: StudentFilterChip(
          students: students,
          value: filterValue,
          onChanged: (value) => setState(() => _studentFilter = value),
        ),
      ),
      'nav': HomeToolbarSlot(
        id: 'nav',
        width: HomeToolbarSizes.nav,
        child: Row(
          children: [
            IconButton(
              tooltip: _mode == 'week' ? '上一周' : '上一月',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: () => _shiftAgenda(-1),
              icon: const Icon(Icons.chevron_left, color: homeToolbarTeal),
            ),
            Expanded(
              child: InkWell(
                onTap: _goCurrentAgenda,
                child: ToolbarEllipsisText(
                  _mode == 'week' ? '当前教学周' : '本月',
                ),
              ),
            ),
            IconButton(
              tooltip: _mode == 'week' ? '下一周' : '下一月',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: () => _shiftAgenda(1),
              icon: const Icon(Icons.chevron_right, color: homeToolbarTeal),
            ),
          ],
        ),
      ),
    };

    return HomeAgendaToolbar(
      scale: scale,
      leading: HomeUndoRedoButtons(
        canUndo: _undoStack.canUndo,
        canRedo: _undoStack.canRedo,
        undoLabel: _undoStack.undoLabel,
        redoLabel: _undoStack.redoLabel,
        onUndo: _performUndo,
        onRedo: _performRedo,
      ),
      showResetOrder: !isDefaultHomeToolbarOrder(_toolbarOrder),
      onResetOrder: _resetToolbarOrder,
      onReorder: _saveToolbarOrder,
      slots: [
        for (final id in _toolbarOrder)
          if (byId[id] != null) byId[id]!,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final week = _week;
    final month = _month;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child:
                Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C))),
          ),
        Expanded(
          child: _loading && week == null
              ? const Center(child: CircularProgressIndicator())
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final scale = homeLayoutScale(constraints.maxWidth);
                    final sidebarW = (280 * scale).clamp(248.0, 320.0);
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: ClipRect(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                LayoutBuilder(
                                    builder: (context, toolbarConstraints) {
                                  return _agendaToolbar(week, month,
                                      scale:
                                          (toolbarConstraints.maxWidth / 1080)
                                              .clamp(0.8, 1.12));
                                }),
                                Expanded(
                                  child: _mode == 'week' && week != null
                                      ? WeekAgendaPanel(
                                          key: const ValueKey(
                                              'interactive-week-agenda'),
                                          agenda: week,
                                          shortcuts:
                                              AgendaShortcuts.load(_settings),
                                          onMoveBlock: _moveAgendaBlock,
                                          onPasteBlocks: _pasteAgendaBlocks,
                                          onShiftWeek: (delta) =>
                                              _shiftAgenda(delta),
                                          onUndo: _performUndo,
                                          onRedo: _performRedo,
                                          clock: widget.clock,
                                          showSalary: _showSalary,
                                          studentFilterClassId: _studentFilter,
                                          studentOptions: [
                                            for (final item in _weekStudents())
                                              (id: item.id, name: item.name),
                                          ],
                                          institutions:
                                              _repo.listSalaryInstitutions(),
                                          showTrialStar: _showTrialStar,
                                          showLessonPrep: _showLessonPrep,
                                          showHolidaySticker:
                                              _showHolidaySticker,
                                          prepDoneByKey: _prepDoneByKey,
                                          onTogglePrep: _toggleLessonPrep,
                                          studentById: _repo.classById,
                                          sessionById: _repo.sessionById,
                                          onSaveStudentProfile:
                                              _saveStudentProfile,
                                          onBlockAction: _handleBlockAction,
                                          onBatchAction:
                                              _handleBatchBlockAction,
                                          onSaveBlockTime: _saveBlockTime,
                                          onUpdateTrialKind: _updateTrialKind,
                                          onDayPicked: _addingTask
                                              ? (date) => setState(() {
                                                    _agendaPickDate = date;
                                                    _agendaPickToken += 1;
                                                  })
                                              : null,
                                          completedFillHex:
                                              _repo.completedBlockColors().fill,
                                          completedAccentHex: _repo
                                              .completedBlockColors()
                                              .accent,
                                          holidays: _holidays,
                                          onDropCommonTemplate:
                                              _dropCommonTemplate,
                                        )
                                      : month == null
                                          ? const Center(child: Text('月视图加载中…'))
                                          : MonthAgendaPanel(
                                              agenda: month,
                                              showSalary: _showSalary,
                                              studentFilterClassId:
                                                  _studentFilter,
                                              institutions: _repo
                                                  .listSalaryInstitutions(),
                                              studentById: _repo.classById,
                                              sessionById: _repo.sessionById,
                                              onSaveStudentProfile:
                                                  _saveStudentProfile,
                                              onStudentFilterChanged: (value) {
                                                setState(() =>
                                                    _studentFilter = value);
                                              },
                                              onBlockAction: _handleBlockAction,
                                              onSaveBlockTime: _saveBlockTime,
                                              onUpdateTrialKind:
                                                  _updateTrialKind,
                                              onOpenWeek: _goToWeekFromMonth,
                                              onDayPicked: _addingTask
                                                  ? (date) => setState(() {
                                                        _agendaPickDate = date;
                                                        _agendaPickToken += 1;
                                                      })
                                                  : null,
                                              completedFillHex: _repo
                                                  .completedBlockColors()
                                                  .fill,
                                              completedAccentHex: _repo
                                                  .completedBlockColors()
                                                  .accent,
                                              holidays: _holidays,
                                            ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        _HomeSidebarRail(
                          collapsed: _sidebarCollapsed,
                          expandedWidth: sidebarW,
                          onToggle: () {
                            final next = !_sidebarCollapsed;
                            setState(() => _sidebarCollapsed = next);
                            _settings.setHomeSidebarCollapsed(next);
                          },
                          child: MediaQuery(
                            data: MediaQuery.of(context).copyWith(
                              textScaler: TextScaler.linear(scale),
                            ),
                            child: HomeSidebar(
                              repo: _repo,
                              clock: widget.clock,
                              reloadToken: _sidebarReloadToken,
                              focus: _focus,
                              todayTasks: _todayTasks,
                              onToggleTodayTask: _toggleTodayTask,
                              tutoring: TutoringService(
                                _repo,
                                clock: widget.clock,
                              ),
                              settings: UserSettingsRepository(widget.database),
                              onScheduleSaved: _reload,
                              onOpenStats: widget.onOpenStats,
                              onAddSchedule: () {
                                HomeQuickAddDialog.lastTab = 0;
                                final wasCollapsed = _sidebarCollapsed;
                                setState(() {
                                  _sidebarCollapsed = false;
                                  _addingTask = true;
                                  _agendaPickDate = null;
                                });
                                if (wasCollapsed) {
                                  _settings.setHomeSidebarCollapsed(false);
                                }
                              },
                              onAddTask: () {
                                HomeQuickAddDialog.lastTab = 1;
                                final wasCollapsed = _sidebarCollapsed;
                                setState(() {
                                  _sidebarCollapsed = false;
                                  _addingTask = true;
                                  _agendaPickDate = null;
                                });
                                if (wasCollapsed) {
                                  _settings.setHomeSidebarCollapsed(false);
                                }
                              },
                              addTaskPanel: _addingTask
                                  ? HomeQuickAddDialog(
                                      key: const ValueKey('home-quick-add'),
                                      tutoring: TutoringService(
                                        _repo,
                                        clock: widget.clock,
                                      ),
                                      customTasks: _customTasksService,
                                      typeLabels:
                                          _customTasksService.listTypeLabels(),
                                      clock: widget.clock,
                                      holidaysForYear: _repo.listPublicHolidays,
                                      pickedDate: _agendaPickDate,
                                      pickedDateToken: _agendaPickToken,
                                      onClose: () {
                                        setState(() {
                                          _addingTask = false;
                                          _agendaPickDate = null;
                                        });
                                      },
                                      onSaved: _reload,
                                      onUndoable: (entry) {
                                        _recordUndo(
                                          label: entry.label,
                                          undo: entry.undo,
                                          redo: entry.redo,
                                        );
                                      },
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// 右侧栏左缘悬停显示三角，单击折叠/展开；折叠后保留窄条以便再次展开。
class _HomeSidebarRail extends StatefulWidget {
  const _HomeSidebarRail({
    required this.collapsed,
    required this.expandedWidth,
    required this.onToggle,
    required this.child,
  });

  final bool collapsed;
  final double expandedWidth;
  final VoidCallback onToggle;
  final Widget child;

  @override
  State<_HomeSidebarRail> createState() => _HomeSidebarRailState();
}

class _HomeSidebarRailState extends State<_HomeSidebarRail> {
  static const _edgeWidth = 12.0;
  static const _collapsedWidth = 18.0;
  var _hoveringEdge = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurfaceVariant;
    final showChevron = widget.collapsed || _hoveringEdge;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      width: widget.collapsed ? _collapsedWidth : widget.expandedWidth,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          if (!widget.collapsed)
            Positioned.fill(
              left: 0,
              child: widget.child,
            ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: widget.collapsed ? _collapsedWidth : _edgeWidth,
            child: MouseRegion(
              onEnter: (_) => setState(() => _hoveringEdge = true),
              onExit: (_) => setState(() => _hoveringEdge = false),
              child: Material(
                color: widget.collapsed
                    ? theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.55)
                    : Colors.transparent,
                child: InkWell(
                  onTap: widget.onToggle,
                  mouseCursor: SystemMouseCursors.click,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 120),
                      opacity: showChevron ? 1 : 0,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Icon(
                          widget.collapsed
                              ? Icons.chevron_left
                              : Icons.chevron_right,
                          size: 18,
                          color: ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
