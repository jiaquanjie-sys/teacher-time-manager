import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:convert';
import 'package:teacher_time_manager/domain/services/editor_drafts.dart';
import 'package:teacher_time_manager/domain/services/workspace_changes.dart';
import 'package:teacher_time_manager/domain/services/workspace_diagnostics.dart';
import 'package:teacher_time_manager/modules/settings/ui/agenda_shortcuts_panel.dart';
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/remote/holiday_calendar_client.dart';
import 'package:teacher_time_manager/data/repositories/holiday_calendar_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';
import 'package:teacher_time_manager/domain/services/holiday_calendar_service.dart';
import 'package:teacher_time_manager/domain/services/preferences_validation.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/app/app_services.dart';
import 'package:teacher_time_manager/domain/services/user_settings_service.dart';
import 'package:teacher_time_manager/modules/home/ui/schedule_dates_picker.dart';
import 'package:teacher_time_manager/modules/settings/ui/appearance_panel.dart';
import 'package:teacher_time_manager/modules/settings/ui/llm_settings_panel.dart';
import 'package:teacher_time_manager/modules/settings/ui/curriculum_library_page.dart';
import 'package:teacher_time_manager/modules/settings/ui/license_panel.dart';

const _reminderOptions = [5, 10, 15, 30, 60, 120];

enum _SettingsCategory {
  general('常用', Icons.tune_rounded),
  teaching('教学', Icons.school_outlined),
  appearance('外观', Icons.palette_outlined),
  ai('AI 助手', Icons.auto_awesome_outlined),
  account('账号', Icons.person_outline),
  data('数据', Icons.storage_outlined),
  about('关于与更新', Icons.info_outline);
  const _SettingsCategory(this.label,this.icon);
  final String label;
  final IconData icon;
}

const _workDayOptions = [
  (1, '周一'),
  (2, '周二'),
  (3, '周三'),
  (4, '周四'),
  (5, '周五'),
  (6, '周六'),
  (0, '周日'),
];

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.database,
    this.clock = const SystemAppClock(),
    this.onPreferencesSaved,
  });

  final Database database;
  final AppClock clock;
  final VoidCallback? onPreferencesSaved;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _writable=true;
  bool _loadedOnce=false;
  void _accessChanged(){
    final writable=widget.database.select('PRAGMA query_only').first.values.first==0;
    if(!mounted||_writable==writable) return;
    setState(()=>_writable=writable);
    if(writable&&!_loadedOnce&&!_loading) { unawaited(_reload()); }
  }
  var _category = _SettingsCategory.general;
  Widget _group(_SettingsCategory category,List<Widget> children) => Offstage(
    offstage:_category!=category,
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children));
  Timer? _draftTimer;
  bool _draftRestored=false;
  String? _lastDraft;
  Map<String,dynamic> _draft() => {
    'wake':_wakeTime,'sleep':_sleepTime,'lunchStart':_lunchStart,'lunchEnd':_lunchEnd,'days':_workDays,
    'reminder':_reminderMinutes,'notifications':_enableNotifications,'auto':_enableAutoScheduling,
    'trial':_showTrialStar,'prep':_showLessonPrep,'holiday':_showHolidaySticker,'clock':_clockSource,'timezone':_timezone,
  };
  void _saveDraft() {
    if(_loading||!_draftRestored) return;
    final value=_draft(), encoded=jsonEncode(_draft());
    if(encoded==_lastDraft) return;
    try {EditorDrafts.of(widget.database).save('settings.preferences',value);_lastDraft=encoded;}
    catch (_) {if(mounted) setState(()=>_error='草稿未能保存，请检查磁盘空间后重试');}
  }
  ScrollController? _scrollController;
  PageStorageBucket? _scrollStorage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scrollStorage = PageStorage.maybeOf(context);
    if (_scrollController == null) {
      final saved = _scrollStorage?.readState(context,
          identifier: 'settings-live-scroll-offset');
      _scrollController = ScrollController(
          initialScrollOffset: saved is double ? saved : 0,
          keepScrollOffset: false)
        ..addListener(_rememberScroll);
    }
  }

  void _rememberScroll() {
    if (!mounted || !_scrollController!.hasClients) return;
    _scrollStorage?.writeState(context, _scrollController!.offset,
        identifier: 'settings-live-scroll-offset');
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _saveDraft();
    WorkspaceChanges.forDatabase(widget.database).removeListener(_accessChanged);
    WorkspaceChanges.forDatabase(widget.database).activeEditors--;
    WorkspaceDiagnostics.of(widget.database)?.event('page.dispose',page:'settings');
    _scrollController?.removeListener(_rememberScroll);
    _scrollController?.dispose();
    super.dispose();
  }

  late final UserSettingsRepository _repo;
  late final UserSettingsService _service;
  late final HolidayCalendarService _holidayCalendar;

  var _loading = true;
  String? _error;
  String _toast = '';

  List<Semester> _semesters = const [];
  int? _teachingWeek;
  int? _homeWeekIndex;

  var _wakeTime = '06:30';
  var _sleepTime = '23:00';
  var _lunchStart = '12:00';
  var _lunchEnd = '13:00';
  var _workDays = <int>[1, 2, 3, 4, 5];
  var _reminderMinutes = 30;
  var _enableNotifications = true;
  var _enableAutoScheduling = false;
  var _showTrialStar = true;
  var _showLessonPrep = true;
  var _showHolidaySticker = true;
  String? _holidaySyncedAt;
  var _holidaySyncing = false;
  var _clockSource = clockSourceLocal;
  var _timezone = 'Asia/Shanghai';
  var _showCurriculum = false;

  @override
  void initState() {
    super.initState();
    _writable=widget.database.select('PRAGMA query_only').first.values.first==0;
    WorkspaceChanges.forDatabase(widget.database).addListener(_accessChanged);
    WorkspaceDiagnostics.of(widget.database)?.event('page.init',page:'settings');
    WorkspaceChanges.forDatabase(widget.database).activeEditors++;
    _draftTimer=Timer.periodic(const Duration(milliseconds:800),(_)=>_saveDraft());
    _repo = UserSettingsRepository(widget.database);
    _service = UserSettingsService(_repo, clock: widget.clock);
    _holidayCalendar = HolidayCalendarService(
      repo: HolidayCalendarRepository(widget.database),
      fetcher: HolidayCalendarClient().fetcher,
      clock: widget.clock,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reload();
    });
  }

  Future<void> _reload({bool preserveMessages = false}) async {
    setState(() {
      _loading = true;
      if (!preserveMessages) _error = null;
    });
    try {
      final semesters = _service.listSemesters();
      final prefs = _service.getPreferences();
      final teachingWeek = _service.getTeachingWeek();
      final homeWeek = _service.getHomeWeekIndex();
      if (!mounted) return;
      setState(() {
        _semesters = semesters;
        _teachingWeek = teachingWeek;
        _homeWeekIndex = homeWeek;
        _wakeTime = prefs.wakeTime;
        _sleepTime = prefs.sleepTime;
        _lunchStart = prefs.lunchStart;
        _lunchEnd = prefs.lunchEnd;
        _workDays = parseWorkDays(prefs.workDays);
        _reminderMinutes = prefs.defaultReminderMinutes;
        _enableNotifications = prefs.enableNotifications;
        _enableAutoScheduling = prefs.enableAutoScheduling;
        _showTrialStar = prefs.showTrialStar;
        _showLessonPrep = prefs.showLessonPrep;
        _showHolidaySticker = prefs.showHolidaySticker;
        _holidaySyncedAt = _holidayCalendar.syncedAt;
        _clockSource = prefs.clockSource;
        _timezone = prefs.timezone;
        if(!_draftRestored) {
          final draft=EditorDrafts.of(widget.database).read('settings.preferences');
          if(draft!=null) {
            _wakeTime=draft['wake'] as String? ?? _wakeTime;
            _sleepTime=draft['sleep'] as String? ?? _sleepTime;
            _lunchStart=draft['lunchStart'] as String? ?? _lunchStart;
            _lunchEnd=draft['lunchEnd'] as String? ?? _lunchEnd;
            _workDays=List<int>.from(draft['days'] as List? ?? _workDays);
            _reminderMinutes=draft['reminder'] as int? ?? _reminderMinutes;
            _enableNotifications=draft['notifications'] as bool? ?? _enableNotifications;
            _enableAutoScheduling=draft['auto'] as bool? ?? _enableAutoScheduling;
            _showTrialStar=draft['trial'] as bool? ?? _showTrialStar;
            _showLessonPrep=draft['prep'] as bool? ?? _showLessonPrep;
            _showHolidaySticker=draft['holiday'] as bool? ?? _showHolidaySticker;
            _clockSource=draft['clock'] as String? ?? _clockSource;
            _timezone=draft['timezone'] as String? ?? _timezone;
            _toast='已恢复上次未提交的设置草稿';
          }
          _draftRestored=true;
        }
        _lastDraft=jsonEncode(_draft());
        _loadedOnce=true;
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

  void _showToast(String message) {
    setState(() => _toast = message);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (!mounted) return;
      if (_toast == message) setState(() => _toast = '');
    });
  }

  Future<void> _refreshHolidayCalendar() async {
    if (_holidaySyncing) return;
    setState(() {
      _holidaySyncing = true;
      _error = null;
    });
    try {
      final result = await _holidayCalendar.refreshNow();
      if (!mounted) return;
      setState(() {
        _holidaySyncedAt = result.syncedAt;
        _holidaySyncing = false;
      });
      if (result.wroteAny) {
        widget.onPreferencesSaved?.call();
      }
      _showToast(holidaySyncToast(result));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _holidaySyncing = false;
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _openSemesterForm({Semester? existing}) async {
    final result = await showDialog<_SemesterFormResult>(
      context: context,
      builder: (context) => _SemesterFormDialog(existing: existing),
    );
    if (result == null) return;
    try {
      _service.upsertSemester(
        UpsertSemesterInput(
          id: existing?.id,
          name: result.name,
          startDate: result.startDate,
          endDate: result.endDate,
          totalTeachingWeeks: result.totalTeachingWeeks,
          week1StartDate: result.week1StartDate,
        ),
        allowOutsideTeachingWeekRange: result.allowOutsideWeekRange,
        snapWeek1ToMonday: result.snapWeek1ToMonday,
      );
      _showToast('学期已保存');
      await _reload(preserveMessages: true);
    } catch (error) {
      setState(() {
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _setActive(Semester semester) async {
    if (semester.isActive) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('设为当前学期'),
        content: const Text('设为当前学期将影响周次课表与统计周期，是否继续？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('继续'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      _service.setActiveSemester(semester.id);
      _showToast('已将「${semester.name}」设为当前学期');
      await _reload(preserveMessages: true);
    } catch (error) {
      setState(() {
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _savePreferences() async {
    setState(() => _error = null);
    try {
      final clearNetwork = _clockSource == clockSourceLocal;
      final grid = resolveAgendaGridHours(
        startTime: _wakeTime,
        endTime: _sleepTime,
      );
      _service.updatePreferences(
        UpdatePreferencesInput(
          wakeTime: _wakeTime,
          sleepTime: _sleepTime,
          lunchStart: _lunchStart,
          lunchEnd: _lunchEnd,
          workDays: formatWorkDays(_workDays),
          defaultReminderMinutes: _reminderMinutes,
          enableNotifications: _enableNotifications,
          enableAutoScheduling: _enableAutoScheduling,
          showTrialStar: _showTrialStar,
          showLessonPrep: _showLessonPrep,
          showHolidaySticker: _showHolidaySticker,
          agendaGridStartHour: grid.startHour,
          agendaGridEndHour: grid.endHour,
          clockSource: _clockSource,
          timezone: _timezone,
          networkClockOffsetMs: clearNetwork ? 0 : null,
          clearNetworkClockSyncedAt: clearNetwork,
        ),
      );
      widget.onPreferencesSaved?.call();
      EditorDrafts.of(widget.database).remove('settings.preferences');
      _lastDraft=jsonEncode(_draft());
      _showToast(
        '偏好已保存；首页课表 '
        '${grid.startHour.toString().padLeft(2, '0')}:00–'
        '${grid.endHour.toString().padLeft(2, '0')}:00',
      );
      await _reload(preserveMessages: true);
    } catch (error) {
      setState(() {
        _error = userErrorMessage(error);
      });
    }
  }

  void _toggleWorkDay(int day) {
    setState(() {
      if (_workDays.contains(day)) {
        if (_workDays.length <= 1) {
          _error = '工作日至少保留 1 天';
          return;
        }
        _workDays = [..._workDays]..remove(day);
      } else {
        _error = null;
        _workDays = [..._workDays, day]..sort();
      }
    });
  }

  String get _teachingWeekLabel {
    if (_teachingWeek == null) {
      return '无（未设当前学期或今日不在教学周内）';
    }
    return '第 $_teachingWeek 教学周';
  }

  @override
  Widget build(BuildContext context) {
    final services = AppServicesScope.maybeOf(context);
    if (_showCurriculum && services != null) {
      return CurriculumLibraryPage(
        service: services.curriculum,
        onBack: () => setState(() => _showCurriculum = false),
      );
    }
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('设置', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            '按分类查找设置，点击需要的项目展开修改',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(scrollDirection:Axis.horizontal,
            child:Row(children:[for(final category in _SettingsCategory.values)
              Padding(padding:const EdgeInsets.only(right:8),child:ChoiceChip(
                avatar:Icon(category.icon,size:18),label:Text(category.label),
                selected:_category==category,showCheckmark:false,
                onSelected:(_){
                  setState(()=>_category=category);
                  _scrollController?.jumpTo(0);
                }))])),
          const SizedBox(height:16),
          if(!_writable) const Padding(padding:EdgeInsets.only(bottom:12),
            child:Text('当前设置仅可查看；账号与同步校验完成或解除限制后可保存。',
              style:TextStyle(color:Color(0xFF64748B)))),
          if (_error != null) _Banner(text: _error!, tone: _BannerTone.error),
          if (_toast.isNotEmpty)
            _Banner(text: _toast, tone: _BannerTone.success),
          if (_loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else
            Expanded(
              child: ListView(
                key: const PageStorageKey('settings-scroll'),
                controller: _scrollController,
                children: [
                  _group(_SettingsCategory.general,[
                  _SectionCard(
                    title: '作息与偏好',
                    trailing: FilledButton(
                      onPressed: _writable ? _savePreferences : null,
                      child: const Text('保存偏好'),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 16,
                          runSpacing: 12,
                          children: [
                            _PrefsTimeField(
                              label: '起床时间',
                              value: _wakeTime,
                              onChanged: (v) => setState(() => _wakeTime = v),
                            ),
                            _PrefsTimeField(
                              label: '睡觉时间',
                              value: _sleepTime,
                              allowHour24: true,
                              onChanged: (v) => setState(() => _sleepTime = v),
                            ),
                            _PrefsTimeField(
                              label: '午休开始',
                              value: _lunchStart,
                              onChanged: (v) => setState(() => _lunchStart = v),
                            ),
                            _PrefsTimeField(
                              label: '午休结束',
                              value: _lunchEnd,
                              onChanged: (v) => setState(() => _lunchEnd = v),
                            ),
                            SizedBox(
                              width: 220,
                              child: InputDecorator(
                                decoration: const InputDecoration(
                                  labelText: '默认提醒提前（分钟）',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<int>(
                                    value: _reminderMinutes,
                                    isExpanded: true,
                                    items: [
                                      for (final m in _reminderOptions)
                                        DropdownMenuItem(
                                          value: m,
                                          child: Text('$m 分钟'),
                                        ),
                                    ],
                                    onChanged: (value) {
                                      if (value == null) return;
                                      setState(() => _reminderMinutes = value);
                                    },
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 220,
                              child: TextFormField(
                                initialValue: _timezone,
                                decoration: const InputDecoration(
                                  labelText: '时区（IANA）',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onChanged: (value) =>
                                    setState(() => _timezone = value.trim()),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '起床、睡觉时间同时作为首页课表显示范围（结束填 24:00 可显示到午夜）。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: const Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text('工作日', style: theme.textTheme.titleSmall),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final option in _workDayOptions)
                              FilterChip(
                                label: Text(option.$2),
                                selected: _workDays.contains(option.$1),
                                onSelected: (_) => _toggleWorkDay(option.$1),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('启用通知提醒'),
                          value: _enableNotifications,
                          onChanged: (v) =>
                              setState(() => _enableNotifications = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('启用自动排程'),
                          value: _enableAutoScheduling,
                          onChanged: (v) =>
                              setState(() => _enableAutoScheduling = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('试听转化星标'),
                          value: _showTrialStar,
                          onChanged: (v) => setState(() => _showTrialStar = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('备课书标'),
                          value: _showLessonPrep,
                          onChanged: (v) => setState(() => _showLessonPrep = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('节假日贴图'),
                          value: _showHolidaySticker,
                          onChanged: (v) =>
                              setState(() => _showHolidaySticker = v),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '最近同步：${formatHolidaySyncedAt(_holidaySyncedAt)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            OutlinedButton(
                              onPressed: _holidaySyncing
                                  ? null
                                  : _refreshHolidayCalendar,
                              child: Text(_holidaySyncing ? '更新中…' : '立即更新'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text('当前时间来源', style: theme.textTheme.titleSmall),
                        const SizedBox(height: 8),
                        RadioGroup<String>(
                          groupValue: _clockSource,
                          onChanged: (value) {
                            if (value == null) return;
                            setState(() => _clockSource = value);
                          },
                          child: const Column(
                            children: [
                              RadioListTile<String>(
                                contentPadding: EdgeInsets.zero,
                                title: Text('本机时间'),
                                subtitle: Text('使用操作系统时钟，离线可用'),
                                value: clockSourceLocal,
                              ),
                              RadioListTile<String>(
                                contentPadding: EdgeInsets.zero,
                                title: Text('联网时间'),
                                subtitle: Text('偏好已保存；联网对时同步将在后续阶段完善'),
                                value: clockSourceNetwork,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SectionCard(title:'快捷键',child:AgendaShortcutsPanel(
                      repo: _repo, onChanged: widget.onPreferencesSaved)),
                  ]),
                  _group(_SettingsCategory.teaching,[
                  _SectionCard(
                    title: '当前教学周',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_teachingWeekLabel),
                        const SizedBox(height: 6),
                        Text(
                          _homeWeekIndex == null
                              ? '首页周次：无活动学期'
                              : '首页周次索引：第 $_homeWeekIndex 周'
                                  '${_teachingWeek != null && _teachingWeek == _homeWeekIndex ? '（与教学周一致）' : ''}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SectionCard(
                    title: '学期管理',
                    trailing: FilledButton.icon(
                      onPressed: () => _openSemesterForm(),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('新建学期'),
                    ),
                    child: _semesters.isEmpty
                        ? const Text('暂无学期，请点击「新建学期」。')
                        : Column(
                            children: [
                              for (final semester in _semesters)
                                _SemesterTile(
                                  semester: semester,
                                  onEdit: () =>
                                      _openSemesterForm(existing: semester),
                                  onSetActive: () => _setActive(semester),
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 16),
                  _SectionCard(
                    title: '教材知识点库',
                    trailing: FilledButton(
                      onPressed: () => setState(() => _showCurriculum = true),
                      child: const Text('打开管理'),
                    ),
                    child: const Text(
                      '维护初高中教材版本、章节与自定义专题。课后反馈按学生资料匹配选用。',
                    ),
                  ),
                  ]),
                  _group(_SettingsCategory.appearance,[
                  const _SectionCard(
                    title: '外观',
                    child: AppearancePanel(),
                  ),
                  const SizedBox(height: 16),
                  ]),
                  _group(_SettingsCategory.ai,[
                  _SectionCard(
                    title: '大模型',
                    child: LlmSettingsPanel(repo: _repo),
                  ),
                  const SizedBox(height: 16),
                  ]),
                  _group(_SettingsCategory.account,[
                    _SectionCard(title:'账号与同步',child:CloudAccountScope.panelOf(context)),
                    const SizedBox(height:16),
                    _SectionCard(title:'个人资料与安全',child:CloudAccountScope.profileOf(context)),
                    if(services!=null) ...[
                      const SizedBox(height:16),
                      _SectionCard(title:services.license.isCloud?'会员与续费':'软件授权',
                        child:LicenseStatusPanel(license:services.license,
                          status:services.license.getStatus(),onChanged:()=>setState((){}))),
                    ],
                  ]),
                  _group(_SettingsCategory.data,[
                    _SectionCard(title:'数据导入与备份',child:CloudAccountScope.transfersOf(context)),
                    const SizedBox(height:16),
                    _SectionCard(title:'计薪规则迁移',child:CloudAccountScope.migrationOf(context)),
                    const SizedBox(height:16),
                    _LocalDatabaseCard(database: widget.database),
                  ]),
                  _group(_SettingsCategory.about,[
                    _SectionCard(title:'软件更新',child:CloudAccountScope.updatesOf(context)),
                  ]),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _LocalDatabaseCard extends StatelessWidget {
  const _LocalDatabaseCard({required this.database});

  final Database database;

  @override
  Widget build(BuildContext context) {
    final info = _readLocalDatabaseInfo(database);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return _SectionCard(
      title: '本机数据库',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('数据库位置', style: muted),
          const SizedBox(height: 4),
          SelectableText(info.path.isEmpty ? '未能读取' : info.path),
          TextButton(
            onPressed: info.path.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: info.path));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制数据库位置')),
                    );
                  },
            child: const Text('复制路径'),
          ),
          Text('活动学期：${info.semester ?? '尚未设置'}'),
          const SizedBox(height: 4),
          Text('已应用迁移：${info.migrations ?? '未能读取'}'),
        ],
      ),
    );
  }
}

class _LocalDatabaseInfo {
  const _LocalDatabaseInfo({
    required this.path,
    required this.semester,
    required this.migrations,
  });

  final String path;
  final String? semester;
  final String? migrations;
}

_LocalDatabaseInfo _readLocalDatabaseInfo(Database database) {
  var path = '';
  String? semester;
  String? migrations;
  try {
    for (final row in database.select('PRAGMA database_list')) {
      if (row['name'] == 'main') {
        path = '${row['file'] ?? ''}';
        break;
      }
    }
  } catch (_) {}
  try {
    final rows = database.select(
      'SELECT name FROM semesters WHERE is_active = 1 LIMIT 1',
    );
    if (rows.isNotEmpty) semester = '${rows.first['name']}';
  } catch (_) {}
  try {
    final rows = database.select(
      'SELECT COUNT(*) AS n FROM schema_version',
    );
    if (rows.isNotEmpty) migrations = '${rows.first['n']}';
  } catch (_) {}
  return _LocalDatabaseInfo(
    path: path,
    semester: semester,
    migrations: migrations,
  );
}

class _SectionCard extends StatefulWidget {
  const _SectionCard({
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  State<_SectionCard> createState()=>_SectionCardState();
}

class _SectionCardState extends State<_SectionCard> {
  bool _expanded=false;
  bool _restored=false;
  @override
  void didChangeDependencies(){
    super.didChangeDependencies();
    if(!_restored){
      _expanded=PageStorage.maybeOf(context)?.readState(context,
          identifier:'settings-disclosure-${widget.title}')==true;
      _restored=true;
    }
  }
  void _toggle(){
    setState(()=>_expanded=!_expanded);
    PageStorage.maybeOf(context)?.writeState(context,_expanded,
        identifier:'settings-disclosure-${widget.title}');
  }

  @override
  Widget build(BuildContext context) {
    final title=widget.title,child=widget.child,trailing=widget.trailing;
    final descriptions=<String,String>{
      '作息与偏好':'作息时间、工作日、提醒和课表显示',
      '快捷键':'查看或修改日历操作快捷键',
      '当前教学周':'查看当前教学周与首页周次',
      '学期管理':'新建学期、教学周与当前学期',
      '教材知识点库':'教材版本、章节与自定义专题',
      '外观':'主题、壁纸与显示样式',
      '大模型':'服务商、模型与连接配置',
      '账号与同步':'登录账号、云端同步与连接状态',
      '个人资料与安全':'个人信息与账号安全',
      '会员与续费':'会员状态、有效期与续费',
      '软件授权':'授权状态与激活信息',
      '数据导入与备份':'导入资料、导出数据包与备份',
      '计薪规则迁移':'规则切换、迁移对账与回退',
      '本机数据库':'数据库文件位置、活动学期与已应用迁移',
      '软件更新':'当前版本、检查更新与安装',
    };
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior:Clip.antiAlias,
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Semantics(button:true,expanded:_expanded,
          child:InkWell(onTap:_toggle,child:Padding(
            padding:const EdgeInsets.symmetric(horizontal:20,vertical:18),
            child:Row(children:[Expanded(child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(title,style:Theme.of(context).textTheme.titleMedium),
                const SizedBox(height:4),
                Text(descriptions[title]??'',style:Theme.of(context).textTheme.bodySmall?.copyWith(
                  color:Theme.of(context).colorScheme.onSurfaceVariant)),
              ])),
              AnimatedRotation(turns:_expanded?0.5:0,
                duration:const Duration(milliseconds:180),child:const Icon(Icons.expand_more)),
            ])))),
        AnimatedCrossFade(duration:const Duration(milliseconds:180),
          crossFadeState:_expanded?CrossFadeState.showSecond:CrossFadeState.showFirst,
          firstChild:const SizedBox(width:double.infinity),
          secondChild:Padding(padding:const EdgeInsets.fromLTRB(20,4,20,20),child:Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if(trailing!=null) ...[
              Align(alignment:Alignment.centerRight,child:trailing),
              const SizedBox(height:12),
            ],
            child,
          ],
        ))),
      ]),
    );
  }
}

class _SemesterTile extends StatelessWidget {
  const _SemesterTile({
    required this.semester,
    required this.onEdit,
    required this.onSetActive,
  });

  final Semester semester;
  final VoidCallback onEdit;
  final VoidCallback onSetActive;

  @override
  Widget build(BuildContext context) {
    final alignment = checkSemesterAlignment(semester);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        semester.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (semester.isActive) ...[
                      const SizedBox(width: 8),
                      Chip(
                        label: const Text('当前学期'),
                        visualDensity: VisualDensity.compact,
                        backgroundColor:
                            Theme.of(context).colorScheme.primaryContainer,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${semester.startDate} ~ ${semester.endDate} · '
                  '共 ${semester.totalTeachingWeeks} 周 · '
                  '第 1 周起 ${semester.week1StartDate}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (!alignment.week1Valid)
                  Text(
                    '· ${alignment.week1Message}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          TextButton(onPressed: onEdit, child: const Text('编辑')),
          const SizedBox(width: 4),
          FilledButton.tonal(
            onPressed: semester.isActive ? null : onSetActive,
            child: const Text('设为当前学期'),
          ),
        ],
      ),
    );
  }
}

class _PrefsTimeField extends StatelessWidget {
  const _PrefsTimeField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.allowHour24 = false,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final bool allowHour24;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 200,
      child: AppTimeField(
        label: label,
        value: value,
        allowHour24: allowHour24,
        onChanged: onChanged,
      ),
    );
  }
}

enum _BannerTone { error, success }

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.tone});

  final String text;
  final _BannerTone tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = tone == _BannerTone.error
        ? scheme.errorContainer
        : scheme.primaryContainer;
    final fg = tone == _BannerTone.error
        ? scheme.onErrorContainer
        : scheme.onPrimaryContainer;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(color: fg)),
    );
  }
}

class _SemesterFormResult {
  const _SemesterFormResult({
    required this.name,
    required this.startDate,
    required this.endDate,
    required this.totalTeachingWeeks,
    required this.week1StartDate,
    required this.allowOutsideWeekRange,
    required this.snapWeek1ToMonday,
  });

  final String name;
  final String startDate;
  final String endDate;
  final int totalTeachingWeeks;
  final String week1StartDate;
  final bool allowOutsideWeekRange;
  final bool snapWeek1ToMonday;
}

class _SemesterFormDialog extends StatefulWidget {
  const _SemesterFormDialog({this.existing});

  final Semester? existing;

  @override
  State<_SemesterFormDialog> createState() => _SemesterFormDialogState();
}

class _SemesterFormDialogState extends State<_SemesterFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _start;
  late final TextEditingController _end;
  late final TextEditingController _weeks;
  late final TextEditingController _week1;
  String? _localError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _start = TextEditingController(text: e?.startDate ?? '');
    _end = TextEditingController(text: e?.endDate ?? '');
    _weeks = TextEditingController(
      text: '${e?.totalTeachingWeeks ?? 18}',
    );
    _week1 = TextEditingController(text: e?.week1StartDate ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _start.dispose();
    _end.dispose();
    _weeks.dispose();
    _week1.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _localError = null);
    final name = _name.text.trim();
    final start = _start.text.trim();
    final end = _end.text.trim();
    final week1 = _week1.text.trim();
    final weeks = int.tryParse(_weeks.text.trim());
    if (name.isEmpty) {
      setState(() => _localError = '请填写学期名称');
      return;
    }
    final startError = dateOnlyError(start);
    final endError = dateOnlyError(end);
    final week1Error = dateOnlyError(week1);
    if (startError != null || endError != null || week1Error != null) {
      setState(() => _localError = startError ?? endError ?? week1Error);
      return;
    }
    if (weeks == null) {
      setState(() => _localError = '教学周总数须为整数');
      return;
    }

    var snap = false;
    final week1Check = validateWeek1StartDate(week1);
    var resolvedWeek1 = week1;
    if (!week1Check.valid) {
      final snapped = snapWeek1StartToMonday(week1);
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('起始日不是周一'),
          content: Text('${week1Check.message}\n\n是否自动调整为最近的周一（$snapped）并保存？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('调整并保存'),
            ),
          ],
        ),
      );
      if (ok != true) {
        setState(() => _localError = week1Check.message);
        return;
      }
      resolvedWeek1 = snapped;
      snap = true;
      _week1.text = snapped;
    }

    var allowOutside = false;
    if (weeks < 1 || weeks > 30) {
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('教学周超出建议范围'),
          content: Text('教学周总数为 $weeks，建议范围为 1–30。是否仍要保存？'),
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
      if (ok != true) return;
      allowOutside = true;
    }

    if (!mounted) return;
    Navigator.pop(
      context,
      _SemesterFormResult(
        name: name,
        startDate: start,
        endDate: end,
        totalTeachingWeeks: weeks,
        week1StartDate: resolvedWeek1,
        allowOutsideWeekRange: allowOutside,
        snapWeek1ToMonday: snap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final week1Preview = _week1.text.trim().isEmpty
        ? ''
        : '公历：${dayOfWeekLabel(dayOfWeekFromDateOnly(_week1.text.trim()))}';
    final week1Valid = _week1.text.trim().isEmpty
        ? true
        : validateWeek1StartDate(_week1.text.trim()).valid;

    return AlertDialog(
      title: Text(widget.existing == null ? '新建学期' : '编辑学期'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_localError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _localError!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: '名称',
                  border: OutlineInputBorder(),
                ),
                maxLength: 100,
              ),
              const SizedBox(height: 8),
              AppDateField(
                label: '开始日期',
                value: _start.text,
                hint: null,
                onChanged: (value) => setState(() => _start.text = value),
              ),
              const SizedBox(height: 8),
              AppDateField(
                label: '结束日期',
                value: _end.text,
                hint: null,
                onChanged: (value) => setState(() => _end.text = value),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _weeks,
                decoration: const InputDecoration(
                  labelText: '教学周总数',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 8),
              AppDateField(
                label: '第 1 教学周起始日（须为周一）',
                value: _week1.text,
                hint: null,
                onChanged: (value) => setState(() => _week1.text = value),
              ),
              if (week1Preview.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    week1Preview,
                    style: TextStyle(
                      fontSize: 12,
                      color: week1Valid
                          ? const Color(0xFF64748B)
                          : Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (!week1Valid) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () {
                      final snapped =
                          snapWeek1StartToMonday(_week1.text.trim());
                      setState(() => _week1.text = snapped);
                    },
                    child: const Text('调整为最近周一'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}

