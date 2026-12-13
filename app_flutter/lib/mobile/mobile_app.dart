import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:home_widget/home_widget.dart';
import '../app/service_terms.dart';
import 'mobile_course_page.dart';
import 'mobile_event.dart';
import 'mobile_notifications.dart';
import 'mobile_runtime.dart';
import 'mobile_schedule_page.dart';
import 'mobile_store.dart';
import 'mobile_widget_page.dart';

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
  int focusToken = 0;
  DateTime focusDate = DateTime.now();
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
    final rawDate = uri.queryParameters['date'];
    final parsed = rawDate == null || rawDate.isEmpty
        ? null
        : DateTime.tryParse(rawDate);
    if (parsed != null && mounted) {
      setState(() {
        tab = 0;
        focusDate = parsed;
        focusToken++;
      });
    } else if (mounted) {
      setState(() => tab = 0);
    }
    final id = uri.queryParameters['event'];
    if (id == null || id.isEmpty) return;
    for (final e in view.events) {
      if (e.id == id) {
        detail(e);
        return;
      }
    }
    showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('课程已不在当前资料中'),
                content: const Text('这节课可能已删除或尚未同步到手机。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('返回日程'))
                ]));
  }

  Future<void> saveSnapshot(MobileSnapshot next) async {
    try {
      final saved = await MobileStore.saveView(next);
      if (mounted) setState(() => view = saved);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<String?> ensure(DateTime from, DateTime to) async {
    try {
      final saved = await MobileStore.ensureRange(from, to);
      if (mounted) setState(() => view = saved);
      return null;
    } catch (e) {
      return '这一段尚未缓存，不能当作没有课';
    }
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

  void detail(MobileEvent event) {
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CourseDetailPage(
            event: event,
            hidePay: view.hidePay,
            leadMinutes: view.lead,
            remindersOn: view.reminders,
            onToggleHide: () =>
                saveSnapshot(view.copyWith(hidePay: !view.hidePay)))));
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
            subtitle: Text('在桌面卡片页设置每一张日视图或周视图。金额默认隐藏。长按桌面空白处可添加“时间工作台”。')),
        const ListTile(
            title: Text('离线查看'),
            subtitle: Text('默认同步当前周及后续八周。更早或更晚的日期会用本机资料补齐；没有缓存时不会显示成没有课。')),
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
        appBar: AppBar(title: Text(['日程', '桌面卡片', '我的'][tab]), actions: [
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
          Expanded(
              child: tab == 2
                  ? settings()
                  : tab == 1
                      ? WidgetSettingsPage(view: view, onRemember: saveSnapshot)
                      : SchedulePage(
                          view: view,
                          onRefresh: refresh,
                          onRemember: saveSnapshot,
                          onEnsure: ensure,
                          onEvent: detail,
                          focusToken: focusToken,
                          focusDate: focusDate))
        ]),
        bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.calendar_month_outlined), label: '日程'),
              NavigationDestination(
                  icon: Icon(Icons.widgets_outlined), label: '桌面卡片'),
              NavigationDestination(
                  icon: Icon(Icons.person_outline), label: '我的')
            ]));
  }
}
