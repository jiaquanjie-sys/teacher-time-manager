import 'appearance_backdrop.dart';
import 'dart:async';
import 'package:teacher_time_manager/domain/services/workspace_changes.dart';
import 'package:teacher_time_manager/domain/services/institution_deletion.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/app/cloud_gate.dart';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:teacher_time_manager/app/app_services.dart';
import 'package:teacher_time_manager/app/animated_sidebar.dart';
import 'package:teacher_time_manager/app/appearance_scope.dart';
import 'package:teacher_time_manager/domain/models/appearance.dart';
import 'package:teacher_time_manager/app/routes.dart';
import 'package:teacher_time_manager/app/theme.dart';
import 'package:teacher_time_manager/domain/services/appearance_controller.dart';
import 'package:teacher_time_manager/core/platform/desktop_capability.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/data/repositories/notification_repository.dart';
import 'package:teacher_time_manager/data/repositories/stats_source_repository.dart';
import 'package:teacher_time_manager/data/remote/holiday_calendar_client.dart';
import 'package:teacher_time_manager/data/repositories/holiday_calendar_repository.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/license.dart';
import 'package:teacher_time_manager/domain/services/holiday_calendar_service.dart';
import 'package:teacher_time_manager/domain/services/curriculum_service.dart';
import 'package:teacher_time_manager/domain/services/license_service.dart';
import 'package:teacher_time_manager/domain/services/notification_scheduler.dart';
import 'package:teacher_time_manager/domain/services/notification_service.dart';
import 'package:teacher_time_manager/modules/home/ui/home_page.dart';
import 'package:teacher_time_manager/modules/import_tasks/ui/import_page.dart';
import 'package:teacher_time_manager/modules/notifications/ui/notifications_page.dart';
import 'package:teacher_time_manager/modules/schedule/ui/schedule_page.dart';
import 'package:teacher_time_manager/modules/settings/ui/settings_page.dart';
import 'package:teacher_time_manager/modules/stats/ui/stats_page.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/tutoring_page.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/institution_reviews_page.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/student_reclassification.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.bootstrap,
    required this.curriculumSeedJson,
    this.desktop = const UnsupportedDesktopCapability(),
    this.license,
    this.cloud,
    this.diagnostic = false,
  });

  final BootstrapSuccess bootstrap;
  final String curriculumSeedJson;
  final DesktopCapability desktop;
  final LicenseService? license;
  final CloudClient? cloud;
  final bool diagnostic;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppSection _section = AppSection.home;
  late String? _activeSemesterName = widget.bootstrap.activeSemesterName;
  late final LicenseService _license;
  late final CurriculumService _curriculum;
  late final NotificationService _notifications;
  late final NotificationScheduler _scheduler;
  late final AppearanceController _appearance;
  var _homeReloadToken = 0;
  bool _restoredSection = false;
  int _homeRequest = 0;
  bool? _lastWritable;
  bool _holidayChecking = false;
  void _workspaceChanged() {
    final bus = WorkspaceChanges.forDatabase(widget.bootstrap.database);
    if (bus.writable != _lastWritable) {
      _lastWritable = bus.writable;
      if (bus.writable == true) unawaited(_checkHolidayCalendar());
    }
    if (mounted && bus.homeRequest != _homeRequest) {
      _homeRequest = bus.homeRequest;
      setState(() => _section = AppSection.home);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_restoredSection) {
      _restoredSection = true;
      final saved = PageStorage.maybeOf(context)
          ?.readState(context, identifier: 'workspace-section');
      if (saved is AppSection) _section = saved;
    }
  }

  @override
  void initState() {
    super.initState();
    final db = widget.bootstrap.database;
    WorkspaceChanges.forDatabase(db).addListener(_workspaceChanged);
    _license = widget.license ??
        LicenseService(storeFile: File(widget.bootstrap.licenseStorePath));
    _curriculum = CurriculumService(
      stateFile: File(widget.bootstrap.curriculumStatePath),
      seedJson: widget.curriculumSeedJson,
      readState: () => RecordSyncStore.readResource(db),
      persistState: (value) {
        if (db
            .select("SELECT 1 FROM sqlite_master WHERE name='sync_resources'")
            .isNotEmpty) {
          RecordSyncStore.saveResource(db, value);
        }
      },
    );
    _notifications = NotificationService(
      jobs: NotificationRepository(db),
      agenda: AgendaRepository(db),
      settings: UserSettingsRepository(db),
      source: StatsSourceRepository(db),
    );
    _scheduler = NotificationScheduler(
      service: _notifications,
      settings: UserSettingsRepository(db),
      desktop: widget.desktop,
    );
    if (!widget.diagnostic &&
        (!_license.isCloud || _license.getStatus().canWriteSchedule)) {
      _scheduler.start();
    }
    _appearance = AppearanceController(
      repo: UserSettingsRepository(db),
      dataDir: widget.bootstrap.dataDir,
    );
    final ruleCache = OfficialRulePackCache(
        OfficialRulePackCache.under(widget.bootstrap.dataDir));
    officialRuleCache = ruleCache;
    final declaredColumns = File(
        '${widget.bootstrap.dataDir}${Platform.pathSeparator}record-sync-columns.json');
    rulesFrameworkProbe = () => rulesFrameworkDeclaredBy(declaredColumns);
    InstitutionDeletion.run(db, DateTime.now());
    StudentReclassificationService.studentMoveEventsDeclared = () =>
        syncTableDeclaredBy(declaredColumns, 'student_institution_events');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.diagnostic) unawaited(_checkHolidayCalendar());
      final client = CloudAccountScope.clientOf(context);
      if (client != null)
        unawaited(_appearance.restoreManagedWallpaper(client));
      // 只有已有规则模式机构的账号才联网补齐规则缓存；旧算法账号不发任何新请求。
      if (client != null &&
          RulesInstitutionService.frameworkSupported &&
          !RulesScope.of(db).isEmpty) {
        unawaited(OfficialRuleSync(db, ruleCache, OfficialCatalogClient(client))
            .syncReferenced()
            .then((report) {
          if (mounted && report.downloaded.isNotEmpty) {
            setState(() => _homeReloadToken++);
          }
        }).catchError((Object _) {}));
      }
    });
  }

  Future<void> _checkHolidayCalendar() async {
    if (widget.diagnostic) return;
    if (_holidayChecking) return;
    if (_license.isCloud && !_license.getStatus().canWriteSchedule) return;
    _holidayChecking = true;
    final db = widget.bootstrap.database;
    try {
      final result = await HolidayCalendarService(
        repo: HolidayCalendarRepository(db),
        fetcher: HolidayCalendarClient().fetcher,
      ).checkDaily();
      if (!mounted || !result.wroteAny) return;
      setState(() => _homeReloadToken++);
    } catch (_) {
      // 自动检查失败不占当日额度，也不打断启动。
    } finally {
      _holidayChecking = false;
    }
  }

  @override
  void dispose() {
    WorkspaceChanges.forDatabase(widget.bootstrap.database)
        .removeListener(_workspaceChanged);
    _scheduler.stop();
    _appearance.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_license.isCloud) {
      if (_license.getStatus().canWriteSchedule) {
        _scheduler.start();
      } else {
        _scheduler.stop();
      }
    }
  }

  Widget _bodyFor(AppSection section) {
    final db = widget.bootstrap.database;
    return switch (section) {
      AppSection.home => HomePage(
          key: const ValueKey('home'),
          reloadToken: _homeReloadToken,
          database: db,
          onOpenStats: () => setState(() => _section = AppSection.stats),
        ),
      AppSection.stats => StatsPage(database: db),
      AppSection.settings => SettingsPage(
          database: db,
          onActiveSemesterChanged: (name) {
            setState(() => _activeSemesterName = name);
          },
          onPreferencesSaved: () {
            setState(() => _homeReloadToken++);
          },
        ),
      AppSection.schedule => SchedulePage(database: db),
      AppSection.tutoring => TutoringPage(database: db),
      AppSection.reviews =>
        InstitutionReviewsPage(database: db, cloud: widget.cloud),
      AppSection.importTasks => ImportPage(database: db),
      AppSection.notifications => NotificationsPage(
          database: db,
          scheduler: _scheduler,
          service: _notifications,
          desktop: widget.desktop,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    PageStorage.maybeOf(context)
        ?.writeState(context, _section, identifier: 'workspace-section');
    final licenseStatus = _license.getStatus();

    return AppearanceScope(
      controller: _appearance,
      child: ListenableBuilder(
        listenable: _appearance,
        builder: (context, _) {
          final resolved = _appearance.resolved;
          return Theme(
            data: buildAppTheme(resolved),
            child: AppServicesScope(
              license: _license,
              curriculum: _curriculum,
              notifications: _notifications,
              scheduler: _scheduler,
              desktop: widget.desktop,
              child: Scaffold(
                backgroundColor: resolved.hasWallpaper
                    ? Colors.transparent
                    : resolved.scaffoldColor,
                body: WorkspaceBackdrop(
                    appearance: resolved,
                    child: Row(
                      children: [
                        SizedBox(
                          width: sidebarWidth *
                              (MediaQuery.sizeOf(context).shortestSide / 900)
                                  .clamp(0.8, 1.12),
                          child: LayoutBuilder(builder: (context, constraints) {
                            final scale = constraints.maxWidth / sidebarWidth;
                            return FittedBox(
                              fit: BoxFit.fill,
                              child: SizedBox(
                                width: sidebarWidth,
                                height: constraints.maxHeight / scale,
                                child: AnimatedSidebar(
                                  selectedIndex: _section.index,
                                  onSelected: (index) {
                                    setState(() =>
                                        _section = AppSection.values[index]);
                                  },
                                ),
                              ),
                            );
                          }),
                        ),
                        const VerticalDivider(width: 1, thickness: 1),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              _appearance.rememberPageSize(
                                Size(constraints.maxWidth,
                                    constraints.maxHeight),
                              );
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  ColoredBox(
                                    color: resolved.hasWallpaper &&
                                            !resolved.skin.coverBlank
                                        ? Colors.transparent
                                        : resolved.scaffoldColor,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (!licenseStatus.canWriteSchedule &&
                                            !_license.isCloud)
                                          Material(
                                            color: const Color(0xFFFEF3C7),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 16,
                                                vertical: 8,
                                              ),
                                              child: Text(
                                                '未获有效授权：排课仅可查看/删除。${licenseStatus.message}（状态：${licenseStateLabel(licenseStatus.state)}）',
                                              ),
                                            ),
                                          )
                                        else if (licenseStatus.state ==
                                            LicenseState.grace)
                                          Material(
                                            color: const Color(0xFFFEF3C7),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 16,
                                                vertical: 8,
                                              ),
                                              child:
                                                  Text(licenseStatus.message),
                                            ),
                                          )
                                        else if (licenseStatus.deviceWarning !=
                                            null)
                                          Material(
                                            color: const Color(0xFFE0F2FE),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 16,
                                                vertical: 8,
                                              ),
                                              child: Text(
                                                  licenseStatus.deviceWarning!),
                                            ),
                                          ),
                                        Expanded(child: _bodyFor(_section)),
                                        _StatusBar(
                                          bootstrap: widget.bootstrap,
                                          activeSemesterName:
                                              _activeSemesterName,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    )),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.bootstrap,
    required this.activeSemesterName,
  });

  final BootstrapSuccess bootstrap;
  final String? activeSemesterName;

  @override
  Widget build(BuildContext context) {
    final semester = activeSemesterName ?? '尚未设置活动学期';
    final appearance = AppearanceScope.resolvedOf(context);
    final ink = readableInkOn(appearance.cardColor);
    return Material(
      color: appearance.cardColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          '数据库：${bootstrap.dbPath}    活动学期：$semester    已应用迁移：${bootstrap.schemaVersionCount}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: ink),
        ),
      ),
    );
  }
}
