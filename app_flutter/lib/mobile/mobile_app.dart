import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';
import '../app/service_terms.dart';
import 'mobile_event.dart';
import 'mobile_notifications.dart';
import 'mobile_runtime.dart';
import 'mobile_store.dart';

class MobileApp extends StatelessWidget {
  const MobileApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
      title: '时间工作台',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff176b61)),
          scaffoldBackgroundColor: const Color(0xfff5f7f8),
          inputDecorationTheme:
              const InputDecorationTheme(border: OutlineInputBorder())),
      home: const MobileHome());
}

class MobileHome extends StatefulWidget {
  const MobileHome({super.key});
  @override
  State<MobileHome> createState() => _MobileHomeState();
}

class _MobileHomeState extends State<MobileHome> with WidgetsBindingObserver {
  final identifier = TextEditingController(),
      password = TextEditingController();
  MobileSnapshot view = const MobileSnapshot();
  bool loading = true, signedIn = false, busy = false, remember = true;
  String? error;
  int tab = 0;
  DateTime date = DateUtils.dateOnly(DateTime.now());
  Timer? timer;
  StreamSubscription<Uri?>? widgetClicks;
  Uri? pendingWidget;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    mobileOpenEvent.addListener(openNotification);
    widgetClicks = HomeWidget.widgetClicked.listen(openWidget);
    unawaited(restore());
  }

  Future<void> restore() async {
    try {
      signedIn = await MobileStore.session() != null;
      if (signedIn) view = await MobileStore.cached();
    } catch (e) {
      error = '无法读取本机资料：$e';
    }
    if (!mounted) return;
    setState(() => loading = false);
    if (signedIn) {
      final initial = await HomeWidget.initiallyLaunchedFromHomeWidget();
      final target = pendingWidget ?? initial;
      pendingWidget = null;
      if (target != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) openWidget(target);
        });
      }
      openNotification();
      await refresh();
      openNotification();
      startTimer();
      unawaited(connectMobilePush());
    }
  }

  void startTimer() {
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 60), (_) => refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && signedIn) {
      startTimer();
      unawaited(refresh());
    } else if (state == AppLifecycleState.paused) {
      timer?.cancel();
    }
  }

  Future<void> login() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await MobileStore.login(identifier.text, password.text, remember);
      password.clear();
      view = await MobileStore.cached();
      signedIn = true;
      await MobileNotifications().permissions();
    } catch (e) {
      error = '$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (signedIn && mounted) {
      await refresh();
      final target = pendingWidget;
      pendingWidget = null;
      if (target != null) openWidget(target);
      startTimer();
      unawaited(connectMobilePush());
    }
  }

  Future<void> refresh() async {
    if (busy || !signedIn) return;
    setState(() => busy = true);
    try {
      final result = await MobileStore.sync();
      if (mounted) {
        setState(() {
          view = result;
          error = null;
        });
      }
    } catch (e) {
      final cached = await MobileStore.cached();
      if (mounted) {
        setState(() {
          view = cached;
          error = '$e · 当前显示缓存资料';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void openNotification() {
    final id = mobileOpenEvent.value;
    if (id == null || !signedIn) return;
    for (final e in view.events) {
      if (e.id == id) {
        mobileOpenEvent.value = null;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) detail(e);
        });
        return;
      }
    }
  }

  void openWidget(Uri? uri) {
    if (uri == null) return;
    if (!signedIn || loading) {
      pendingWidget = uri;
      return;
    }
    final id = uri.queryParameters['event'];
    for (final e in view.events) {
      if (e.id == id) {
        detail(e);
        return;
      }
    }
    if (mounted) setState(() => tab = 0);
  }

  Future<void> logout() async {
    timer?.cancel();
    setState(() => busy = true);
    try {
      await MobileStore.logout();
      await disconnectMobilePush();
      if (mounted) {
        setState(() {
          signedIn = false;
          view = const MobileSnapshot();
          error = null;
          tab = 0;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '退出失败：$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    widgetClicks?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    mobileOpenEvent.removeListener(openNotification);
    identifier.dispose();
    password.dispose();
    super.dispose();
  }

  String time(DateTime d) => DateFormat('HH:mm').format(d);
  DateTime boundedDate(DateTime value) {
    final today = DateUtils.dateOnly(DateTime.now());
    final first = today.subtract(Duration(days: today.weekday - 1));
    final last = today.add(const Duration(days: 55));
    return value.isBefore(first)
        ? first
        : value.isAfter(last)
            ? last
            : value;
  }

  void detail(MobileEvent e) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(e.category,
                            style: Theme.of(ctx).textTheme.labelLarge),
                        const SizedBox(height: 12),
                        Text(e.title,
                            style: Theme.of(ctx).textTheme.headlineSmall),
                        const SizedBox(height: 24),
                        Text(
                            '${DateFormat('M月d日 EEEE', 'zh_CN').format(e.start)}\n${time(e.start)} — ${time(e.end)}'),
                        if (e.location.isNotEmpty)
                          Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: Text('地点：${e.location}')),
                        if (e.notes.isNotEmpty)
                          Padding(
                              padding: const EdgeInsets.only(top: 16),
                              child: SelectableText(e.notes)),
                        const SizedBox(height: 24),
                        Text(e.completed ? '已完成' : '请在电脑端修改任务，手机同步后更新。'),
                      ])))));
  Widget eventTile(MobileEvent e) => Card(
      child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading:
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(time(e.start),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(time(e.end), style: const TextStyle(fontSize: 12))
          ]),
          title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
              '${e.category}${e.location.isEmpty ? '' : ' · ${e.location}'}'),
          trailing: Icon(
              e.completed ? Icons.check_circle_outline : Icons.chevron_right),
          onTap: () => detail(e)));
  Widget agenda() {
    final selected = tab == 0 ? DateUtils.dateOnly(DateTime.now()) : date;
    final items = view.events
        .where((e) => DateUtils.isSameDay(e.start, selected))
        .toList();
    final upcoming = view.events
        .where((e) => !e.completed && e.start.isAfter(DateTime.now()));
    return RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (tab == 0) ...[
                Text(DateFormat('M月d日 EEEE', 'zh_CN').format(selected),
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 12),
                Card(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('下一项安排'),
                              const SizedBox(height: 8),
                              Text(
                                  upcoming.isEmpty
                                      ? '暂无后续安排'
                                      : upcoming.first.title,
                                  style:
                                      Theme.of(context).textTheme.titleLarge),
                              if (upcoming.isNotEmpty)
                                Text(
                                    '${DateFormat('M/d HH:mm').format(upcoming.first.start)} ${upcoming.first.location}'),
                              const SizedBox(height: 12),
                              Text('今日 ${items.length} 项安排'),
                            ]))),
              ] else
                Row(children: [
                  IconButton(
                      onPressed: () => setState(() => date =
                          boundedDate(date.subtract(const Duration(days: 1)))),
                      icon: const Icon(Icons.chevron_left)),
                  Expanded(
                      child: TextButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                                context: context,
                                initialDate: boundedDate(date),
                                firstDate: DateUtils.dateOnly(DateTime.now())
                                    .subtract(Duration(
                                        days: DateTime.now().weekday - 1)),
                                lastDate: DateUtils.dateOnly(DateTime.now())
                                    .add(const Duration(days: 55)));
                            if (picked != null && mounted) {
                              setState(() => date = picked);
                            }
                          },
                          child: Text(DateFormat('M月d日 EEEE', 'zh_CN')
                              .format(selected)))),
                  IconButton(
                      onPressed: () => setState(() => date =
                          boundedDate(date.add(const Duration(days: 1)))),
                      icon: const Icon(Icons.chevron_right)),
                ]),
              if (tab == 1)
                SizedBox(
                    height: 48,
                    child:
                        ListView(scrollDirection: Axis.horizontal, children: [
                      for (var i = 0; i < 7; i++)
                        Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                                label: Text(i == 0
                                    ? '今天'
                                    : DateFormat('M/d').format(
                                        DateTime.now().add(Duration(days: i)))),
                                selected: DateUtils.isSameDay(selected,
                                    DateTime.now().add(Duration(days: i))),
                                onSelected: (_) => setState(() => date =
                                    DateUtils.dateOnly(DateTime.now()
                                        .add(Duration(days: i))))))
                    ])),
              const SizedBox(height: 12),
              if (items.isEmpty)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: Text('这一天暂无安排'))),
              ...items.map(eventTile),
              const SizedBox(height: 16),
              Text(
                  view.synced.isEmpty
                      ? '还没有同步成功'
                      : '最后同步 ${DateFormat('M/d HH:mm').format(DateTime.parse(view.synced).toLocal())}',
                  style: Theme.of(context).textTheme.bodySmall),
            ]));
  }

  Future<void> preferences({int? lead, bool? reminders, bool? changes}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await MobileStore.settings(lead ?? view.lead, reminders ?? view.reminders,
          changes ?? view.changes);
      final cached = await MobileStore.cached();
      if (mounted) setState(() => view = cached);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> permissionAction({bool exact = false, bool test = false}) async {
    try {
      final n = MobileNotifications();
      await n.initialize();
      await n.permissions(exact: exact);
      if (test) {
        await n.test();
      } else {
        await preferences();
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Widget settings() => ListView(padding: const EdgeInsets.all(16), children: [
        Text('提醒与同步', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 16),
        SwitchListTile(
            title: const Text('任务到时提醒'),
            value: view.reminders,
            onChanged: busy ? null : (v) => preferences(reminders: v)),
        ListTile(
            title: const Text('提前提醒'),
            trailing: DropdownButton<int>(
                value: view.lead,
                items: [
                  for (final m in [0, 5, 10, 30])
                    DropdownMenuItem(
                        value: m, child: Text(m == 0 ? '准时' : '$m 分钟'))
                ],
                onChanged: busy ? null : (v) => preferences(lead: v))),
        SwitchListTile(
            title: const Text('日程变更通知'),
            subtitle: const Text('后台同步发现安排变化时通知'),
            value: view.changes,
            onChanged: busy ? null : (v) => preferences(changes: v)),
        ListTile(
            title: const Text('检测通知权限'),
            subtitle: FutureBuilder<bool?>(
                future:
                    MobileNotifications().android?.areNotificationsEnabled(),
                builder: (c, s) =>
                    Text(s.data == true ? '系统通知已允许' : '请允许通知，以接收任务提醒')),
            onTap: () => permissionAction()),
        ListTile(
            title: const Text('允许精确提醒'),
            subtitle: FutureBuilder<bool?>(
                future: MobileNotifications()
                    .android
                    ?.canScheduleExactNotifications(),
                builder: (c, s) =>
                    Text(s.data == true ? '已允许精确提醒' : '未允许时使用系统普通提醒，可能延迟')),
            onTap: () => permissionAction(exact: true)),
        ListTile(
            title: const Text('发送测试通知'),
            leading: const Icon(Icons.notifications_active_outlined),
            onTap: () => permissionAction(test: true)),
        const Divider(),
        ListTile(
            title: const Text('即时推送'),
            subtitle: Text(mobilePushState),
            onTap: () async {
              await connectMobilePush();
              if (mounted) setState(() {});
            }),
        ListTile(
            title: const Text('后台同步'),
            subtitle: Text(
                mobileBackgroundError ?? '系统定期尝试同步；省电或强制停止时可能延后。打开应用会立即刷新。')),
        const ListTile(
            title: Text('桌面小组件'),
            subtitle: Text('在手机桌面长按空白处，选择小组件，添加“时间工作台”。展示今日安排，点击任务可查看详情。')),
        const ListTile(
            title: Text('离线查看'),
            subtitle: Text('缓存当前周及后续八周安排。临时调课请确认最后同步时间；断网期间无法收到新变更。')),
        ListTile(
            title: const Text('退出账号'),
            leading: const Icon(Icons.logout),
            onTap: busy ? null : logout),
      ]);
  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!signedIn) {
      return Scaffold(
          body: SafeArea(
              child: Center(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Icon(Icons.event_note_rounded,
                                    size: 64, color: Color(0xff176b61)),
                                const SizedBox(height: 16),
                                Text('时间工作台',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineMedium),
                                const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 16),
                                    child: Text('电脑管理安排，手机随时查看',
                                        textAlign: TextAlign.center)),
                                TextField(
                                    controller: identifier,
                                    enabled: !busy,
                                    autofillHints: const [
                                      AutofillHints.username
                                    ],
                                    decoration: const InputDecoration(
                                        labelText: '手机号 / 姓名 / 邮箱')),
                                const SizedBox(height: 16),
                                TextField(
                                    controller: password,
                                    enabled: !busy,
                                    obscureText: true,
                                    autofillHints: const [
                                      AutofillHints.password
                                    ],
                                    decoration: const InputDecoration(
                                        labelText: '现有账号密码'),
                                    onSubmitted: (_) => login()),
                                CheckboxListTile(
                                    contentPadding: EdgeInsets.zero,
                                    value: remember,
                                    onChanged: busy
                                        ? null
                                        : (v) => setState(
                                            () => remember = v ?? false),
                                    title: const Text('保持登录'),
                                    subtitle:
                                        const Text('凭据保存在系统安全存储中，用于登录过期后重新连接')),
                                if (error != null)
                                  Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 16),
                                      child: Text(error!,
                                          style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error))),
                                FilledButton(
                                    onPressed: busy ? null : login,
                                    child: Text(busy ? '正在登录…' : '登录')),
                                TextButton(
                                    onPressed: () => showServiceTerms(context),
                                    child: const Text('查看服务条款与云端处理说明')),
                                const SizedBox(height: 16),
                                const Text(
                                    '使用电脑端相同账号。账号资料仅用于连接现有云端服务；手机端只查看业务资料。',
                                    style: TextStyle(fontSize: 12)),
                              ]))))));
    }
    return Scaffold(
        appBar: AppBar(title: Text(['今日安排', '日程', '设置'][tab]), actions: [
          IconButton(
              onPressed: busy ? null : refresh,
              tooltip: '同步',
              icon: const Icon(Icons.sync))
        ]),
        body: Column(children: [
          if (busy) const LinearProgressIndicator(minHeight: 2),
          if (error != null)
            Material(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                    padding: const EdgeInsets.all(12), child: Text(error!))),
          Expanded(child: tab == 2 ? settings() : agenda())
        ]),
        bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.today_outlined), label: '今日'),
              NavigationDestination(
                  icon: Icon(Icons.calendar_month_outlined), label: '日程'),
              NavigationDestination(
                  icon: Icon(Icons.settings_outlined), label: '设置')
            ]));
  }
}
