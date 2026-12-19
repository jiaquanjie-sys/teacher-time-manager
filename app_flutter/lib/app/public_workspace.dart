import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import '../core/result/user_error.dart';
import '../data/repositories/notification_repository.dart';
import '../data/repositories/stats_source_repository.dart';
import '../data/repositories/user_settings_repository.dart';
import '../domain/models/tutoring.dart';
import '../domain/services/basic_workspace_controller.dart';
import '../domain/services/date_utils.dart';
import '../domain/services/notification_service.dart';
import '../domain/services/notification_scheduler.dart';
import '../domain/services/occurrence_key.dart';
import '../modules/notifications/ui/notifications_page.dart';
import 'workspace_access.dart';
import 'workspace_composition.dart';
import 'routes.dart';

class PublicWorkspace extends StatefulWidget {
  const PublicWorkspace({super.key, required this.workspace});
  final WorkspaceContext workspace;
  @override
  State<PublicWorkspace> createState() => _PublicWorkspaceState();
}

class _PublicWorkspaceState extends State<PublicWorkspace> {
  static const sections = [
    AppSection.home,
    AppSection.tutoring,
    AppSection.stats,
    AppSection.notifications,
    AppSection.settings
  ];
  int selected = 0;
  late final db = widget.workspace.bootstrap.database;
  late final controller = BasicWorkspaceController(db,
      access: LocalWorkspaceAccess(widget.workspace.account,
          isReadOnly: () =>
              db.select('PRAGMA query_only').first['query_only'] == 1));
  late final settings = UserSettingsRepository(db);
  late final notifications = NotificationService(
      jobs: NotificationRepository(db),
      agenda: controller.repo,
      settings: settings,
      source: StatsSourceRepository(db));
  late final scheduler = NotificationScheduler(
      service: notifications,
      settings: settings,
      desktop: widget.workspace.desktop);
  String month = toLocalDateString(DateTime.now()).substring(0, 7);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) scheduler.start();
    });
  }

  @override
  void dispose() {
    scheduler.stop();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _error(Object error) {
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userErrorMessage(error))));
  }

  Future<void> _form(String title, Map<String, String> defaults,
      void Function(Map<String, String>) save,
      {Map<String, List<String>> choices = const {}}) async {
    final fields = {
      for (final e in defaults.entries)
        e.key: TextEditingController(text: e.value)
    };
    String? error;
    await showDialog<void>(
        context: context,
        builder: (dialog) => StatefulBuilder(
            builder: (context, setLocal) => AlertDialog(
                  title: Text(title),
                  content: SizedBox(
                      width: 420,
                      child: SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        for (final e in fields.entries)
                          Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: choices.containsKey(e.key)
                                  ? DropdownButtonFormField<String>(
                                      initialValue: e.value.text,
                                      decoration:
                                          InputDecoration(labelText: e.key),
                                      items: [
                                        for (final item in choices[e.key]!)
                                          DropdownMenuItem(
                                              value: item, child: Text(item))
                                      ],
                                      onChanged: (value) =>
                                          e.value.text = value ?? '')
                                  : TextField(
                                      controller: e.value,
                                      decoration:
                                          InputDecoration(labelText: e.key),
                                      key: ValueKey('field-${e.key}'))),
                        if (error != null)
                          Text(error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialog),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () {
                          try {
                            save({
                              for (final e in fields.entries)
                                e.key: e.value.text
                            });
                            Navigator.pop(dialog);
                            _changed();
                          } catch (e) {
                            setLocal(() => error = userErrorMessage(e));
                          }
                        },
                        child: const Text('保存'))
                  ],
                )));
    // Controllers are released after dialog animations have detached their fields.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    for (final c in fields.values) c.dispose();
  }

  void _student([TutoringClass? student]) => _form(
      student == null ? '添加学生 / 班级' : '编辑学生 / 班级',
      {
        '名称': student?.name ?? '',
        '科目': student?.subject ?? '',
        '固定时薪（元）': student?.customHourlyRate?.toString() ?? '100',
      },
      (v) => controller.saveStudent(
          id: student?.id,
          name: v['名称']!,
          subject: v['科目']!,
          hourlyRate: double.parse(v['固定时薪（元）']!)));
  List<TutoringClass> get students => controller.repo
      .listClasses()
      .where((s) => s.isActive && controller.supports(s))
      .toList();
  void _schedule() {
    final all = students;
    if (all.isEmpty) {
      _error(StateError('请先添加学生或班级'));
      return;
    }
    _form('添加排课', {
      '学生 / 班级': all.first.name,
      '开始日期': toLocalDateString(DateTime.now()),
      '开始时间': '10:00',
      '结束时间': '11:30',
      '重复': '每周',
      '结束日期（可留空）': ''
    }, (v) {
      controller.schedule(
          classId: all.firstWhere((s) => s.name == v['学生 / 班级']).id,
          date: v['开始日期']!,
          start: v['开始时间']!,
          end: v['结束时间']!,
          recurrence: switch (v['重复']) {
            '单次' => TutoringRecurrence.once,
            '隔周' => TutoringRecurrence.biweekly,
            _ => TutoringRecurrence.weekly
          },
          until: v['结束日期（可留空）']);
    }, choices: {
      '学生 / 班级': [for (final s in all) s.name],
      '重复': ['每周', '隔周', '单次']
    });
  }

  void _record({TutoringClass? student, TimeBlock? block}) {
    final all = students;
    if (all.isEmpty) {
      _error(StateError('请先添加学生或班级'));
      return;
    }
    final at =
        block == null ? DateTime.now() : DateTime.parse(block.start).toLocal();
    final initial = student ?? all.first;
    final minutes = block == null
        ? 60
        : DateTime.parse(block.end)
            .difference(DateTime.parse(block.start))
            .inMinutes;
    _form(
        '记录普通课',
        {
          '学生 / 班级': initial.name,
          '上课日期': toLocalDateString(at),
          '开始时间':
              '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
          '时长（分钟）': '$minutes',
          '备注': ''
        },
        (v) => controller.complete(
            classId: all.firstWhere((s) => s.name == v['学生 / 班级']).id,
            at: DateTime.parse(
                '${requireValidDateOnly(v['上课日期']!)}T${v['开始时间']}:00'),
            minutes: int.parse(v['时长（分钟）']!),
            scheduleId: block?.sourceEntityId,
            notes: v['备注']!),
        choices: {
          '学生 / 班级':
              block == null ? [for (final s in all) s.name] : [initial.name]
        });
  }

  Widget _card(String label, String value, IconData icon) => Expanded(
      child: Card(
          child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 15),
                    Text(value,
                        style: Theme.of(context).textTheme.headlineMedium),
                    Text(label),
                  ]))));
  Widget _home() {
    final now = DateTime.now();
    final repo = controller.repo;
    final summary = controller.salary
        .loadMonthSummary(toLocalDateString(now).substring(0, 7));
    final classes = {for (final s in repo.listClasses()) s.id: s};
    final schedules = {for (final s in repo.listSchedules()) s.id: s};
    final completed = {
      for (final s in repo.listSessions())
        if (s.status == TutoringSessionStatus.completed) s.occurrenceKey
    };
    final blocks = repo
        .getTutoringBlocks(
            start: DateTime(now.year, now.month, now.day),
            end: now.add(const Duration(days: 7)))
        .where((b) => !completed.contains(buildOccurrenceKey(b.sourceEntityId,
            toLocalDateString(DateTime.parse(b.start).toLocal()))))
        .toList();
    return ListView(children: [
      Text('把时间留给教学', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 8),
      const Text('安排课程、记录课时，按固定时薪计算。资料保存在本机。'),
      const SizedBox(height: 24),
      Row(children: [
        _card('本月已存工资', '¥${summary.earnedSalary.toStringAsFixed(2)}',
            Icons.account_balance_wallet_outlined),
        _card('本月已记课时', '${summary.completedHours.toStringAsFixed(1)} 小时',
            Icons.schedule),
        _card(
            '学生 / 班级',
            '${repo.listClasses().where((s) => s.isActive).length}',
            Icons.people_outline),
      ]),
      const SizedBox(height: 28),
      Row(children: [
        Text('未来七天', style: Theme.of(context).textTheme.titleLarge),
        const Spacer(),
        OutlinedButton.icon(
            onPressed: _schedule,
            icon: const Icon(Icons.add),
            label: const Text('排课')),
        const SizedBox(width: 12),
        FilledButton.icon(
            onPressed: _record,
            icon: const Icon(Icons.check),
            label: const Text('记课'))
      ]),
      const SizedBox(height: 12),
      if (blocks.isEmpty)
        const Card(
            child: Padding(
                padding: EdgeInsets.all(28), child: Text('暂无排课，添加第一节课程吧。'))),
      for (final block in blocks)
        Card(
            child: ListTile(
                title: Text(
                    classes[schedules[block.sourceEntityId]?.classId]?.name ??
                        '已存课程'),
                subtitle: Text(
                    '${DateTime.parse(block.start).toLocal().toString().substring(0, 16)} — ${DateTime.parse(block.end).toLocal().toString().substring(11, 16)}'),
                trailing: OutlinedButton(
                    onPressed: () {
                      final s =
                          classes[schedules[block.sourceEntityId]?.classId];
                      if (s != null) _record(student: s, block: block);
                    },
                    child: const Text('记课')))),
    ]);
  }

  Widget _students() => ListView(children: [
        Row(children: [
          Text('学生与班级', style: Theme.of(context).textTheme.headlineMedium),
          const Spacer(),
          FilledButton.icon(
              onPressed: () => _student(),
              icon: const Icon(Icons.add),
              label: const Text('添加'))
        ]),
        const SizedBox(height: 20),
        for (final s in controller.repo.listClasses())
          Card(
              child: ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(s.name),
                  subtitle: Text(controller.supports(s)
                      ? '${s.subject} · 固定时薪 ${s.customHourlyRate ?? '未设置'} 元'
                      : '高级机构历史资料 · 只读'),
                  trailing: controller.supports(s)
                      ? IconButton(
                          tooltip: '编辑',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _student(s))
                      : const Icon(Icons.lock_outline))),
        const SizedBox(height: 24),
        Row(children: [
          Text('排课模板', style: Theme.of(context).textTheme.titleLarge),
          const Spacer(),
          TextButton(onPressed: _schedule, child: const Text('添加排课'))
        ]),
        for (final s in controller.repo.listSchedules())
          Card(
              child: ListTile(
                  title: Text(
                      controller.repo.classById(s.classId)?.name ?? '已存课程'),
                  subtitle: Text(
                      '${s.effectiveFrom} 起 · ${s.startTime}–${s.endTime} · ${s.recurrence.name}'),
                  trailing: IconButton(
                      tooltip: '删除排课模板',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        final yes = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                                    title: const Text('删除排课模板？'),
                                    content: const Text('已保存的记课和工资记录会保留。'),
                                    actions: [
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.pop(c, false),
                                          child: const Text('取消')),
                                      FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(c, true),
                                          child: const Text('删除'))
                                    ]));
                        if (yes == true) {
                          try {
                            controller.deleteSchedule(s.id);
                            _changed();
                          } catch (e) {
                            _error(e);
                          }
                        }
                      }))),
      ]);
  Widget _stats() {
    final summary = controller.salary.loadMonthSummary(month);
    return ListView(children: [
      Row(children: [
        Text('课时与工资', style: Theme.of(context).textTheme.headlineMedium),
        const Spacer(),
        OutlinedButton(
            onPressed: () => _form('选择月份', {'月份（YYYY-MM）': month}, (v) {
                  controller.salary.loadMonthSummary(v.values.first);
                  month = v.values.first;
                }),
            child: Text(month))
      ]),
      const SizedBox(height: 20),
      Row(children: [
        _card('已存工资', '¥${summary.earnedSalary.toStringAsFixed(2)}',
            Icons.payments_outlined),
        _card('完成课次', '${summary.sessionCount}', Icons.fact_check_outlined)
      ]),
      const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Text('工资使用已存金额；基础版不会重新计算高级机构的历史工资。')),
      for (final notice in summary.coverageNotices)
        ListTile(leading: const Icon(Icons.info_outline), title: Text(notice)),
      for (final row in summary.records)
        Card(
            child: ListTile(
                title: Text(row.className),
                subtitle: Text(
                    '${row.session.scheduledAt} · ${row.session.durationMinutes ?? 0} 分钟'),
                trailing: Text(
                    '¥${(row.record.adjustedAmount ?? row.record.calculatedAmount).toStringAsFixed(2)}'))),
    ]);
  }

  Future<void> _backup() async {
    try {
      final directory =
          await FilePicker.getDirectoryPath(dialogTitle: '选择备份保存目录');
      if (directory == null || !mounted) return;
      final path = p.join(directory,
          'teacher-framework-${DateTime.now().microsecondsSinceEpoch}.db');
      db.execute('VACUUM INTO ?', [path]);
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('备份已保存：$path')));
    } catch (e) {
      _error(e);
    }
  }

  Widget _settings() => ListView(children: [
        Text('设置与本地资料', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 24),
        const Card(
            child: ListTile(
                leading: Icon(Icons.cloud_off_outlined),
                title: Text('本地工作区'),
                subtitle: Text('首次登录验证账号；学生、课时和工资不自动上传。'))),
        Card(
            child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('当前资料目录'),
                      const SizedBox(height: 8),
                      SelectableText(widget.workspace.bootstrap.dataDir),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                          onPressed: _backup,
                          icon: const Icon(Icons.save_alt),
                          label: const Text('导出本地数据库备份'))
                    ]))),
        const ListTile(
            title: Text('简单计薪'),
            subtitle: Text('固定时薪 × 实际分钟 ÷ 60。已记课金额固定保存，价格调整不改写历史。')),
        const ListTile(
            title: Text('源码公开，附使用限制'),
            subtitle: Text('请参阅仓库 LICENSE。高级计薪、云同步和插件市场不包含在基础版中。')),
        Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                onPressed: widget.workspace.account.logout,
                icon: const Icon(Icons.logout),
                label: const Text('退出账号'))),
      ]);
  @override
  Widget build(BuildContext context) => Scaffold(
          body: SafeArea(
              child: Row(children: [
        NavigationRail(
            selectedIndex: selected,
            onDestinationSelected: (index) => setState(() => selected = index),
            labelType: NavigationRailLabelType.all,
            leading: const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Icon(Icons.school_outlined, size: 32)),
            destinations: [
              for (final s in sections)
                NavigationRailDestination(
                    icon: Icon(s.icon), label: Text(s.label))
            ]),
        const VerticalDivider(width: 1),
        Expanded(
            child: Padding(
                padding: const EdgeInsets.all(28),
                child: switch (sections[selected]) {
                  AppSection.home => _home(),
                  AppSection.tutoring => _students(),
                  AppSection.stats => _stats(),
                  AppSection.notifications => NotificationsPage(
                      database: db,
                      scheduler: scheduler,
                      service: notifications,
                      desktop: widget.workspace.desktop),
                  _ => _settings(),
                })),
      ])));
}
