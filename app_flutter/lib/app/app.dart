import '../official/official_migration_source.dart';
import '../domain/services/local_snapshot_replace.dart';
import '../domain/services/offline_lease.dart';
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:teacher_time_manager/app/error_page.dart';
import 'package:teacher_time_manager/app/cloud_gate.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/services/cloud_membership.dart';
import 'dart:io';
import 'package:teacher_time_manager/app/shell.dart';
import 'package:teacher_time_manager/app/theme.dart';
import 'package:teacher_time_manager/core/paths/app_paths.dart';
import 'package:teacher_time_manager/core/paths/app_paths_factory.dart';
import 'package:teacher_time_manager/core/platform/app_surface_lifecycle.dart';
import 'package:teacher_time_manager/core/platform/desktop_capability.dart';
import 'package:teacher_time_manager/core/result/result.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';

class TeacherTimeApp extends StatelessWidget {
  const TeacherTimeApp({
    super.key,
    this.paths,
    this.migrationSource,
    this.desktop,
  });

  final AppPaths? paths;
  final MigrationSource? migrationSource;
  final DesktopCapability? desktop;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '时间工作台',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [
        Locale('zh', 'CN'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: AppSurfaceLifecycle(
        capability: desktop,
        child: _entry(),
      ),
    );
  }

  Widget _entry() {
    const address = String.fromEnvironment('TTM_CLOUD_URL');
    if (address.isEmpty) {
      return AppBootstrap(
          paths: paths,
          migrationSource: migrationSource,
          desktop: desktop ?? const UnsupportedDesktopCapability());
    }
    return FutureBuilder<AppPaths>(
      future: paths == null ? createDefaultAppPaths() : Future.value(paths),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Scaffold(body: Center(child: Text('无法读取本机资料目录')));
        }
        if (!snapshot.hasData) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        return CloudGate(
            offlineAccess: OfflineLease(address),
            address: address,
            paths: snapshot.data!,
            builder: (account, client, logout) => AppBootstrap(
                key: ObjectKey(client),
                paths: account,
                legacyPaths: snapshot.data!,
                migrationSource: migrationSource,
                desktop: desktop ?? const UnsupportedDesktopCapability(),
                cloud: client,
                logout: logout));
      },
    );
  }
}

class AppBootstrap extends StatefulWidget {
  const AppBootstrap({
    super.key,
    this.paths,
    this.migrationSource,
    this.desktop = const UnsupportedDesktopCapability(),
    this.cloud,
    this.logout,
    this.legacyPaths,
  });

  final AppPaths? paths;
  final MigrationSource? migrationSource;
  final DesktopCapability desktop;
  final AppPaths? legacyPaths;
  final CloudClient? cloud;
  final VoidCallback? logout;

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  Object? _result;
  var _loading = true;
  var _seedJson = '{"editions":[],"defaultCustomTopics":[]}';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final paths = widget.paths ?? await createDefaultAppPaths();
    final source = widget.migrationSource ?? OfficialMigrationSource(createDefaultMigrationSource(), rootBundle);
    try {
      _seedJson = await rootBundle.loadString('assets/curriculum_seed.json');
    } catch (_) {}
    final result = await DatabaseBootstrap(
      beforeOpen: LocalSnapshotReplace.commitIfStaged,
      paths: paths,
      migrationSource: source,
    ).run();
    if (!mounted) {
      if (result is Ok<BootstrapSuccess>) result.value.database.dispose();
      return;
    }
    setState(() {
      _result = result;
      _loading = false;
    });
  }

  @override
  void dispose() {
    final result = _result;
    if (result is Ok<BootstrapSuccess>) result.value.database.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final result = _result;
    if (result is Ok<BootstrapSuccess>) {
      Widget shell([CloudMembership? membership]) => AppShell(
            cloud: widget.cloud,
            bootstrap: result.value,
            curriculumSeedJson: _seedJson,
            desktop: widget.desktop,
            license: membership == null
                ? null
                : CloudLicenseService(
                    membership: membership,
                    storeFile: File(result.value.licenseStorePath)),
          );
      if (widget.cloud != null) {
        return CloudWorkspace(
            bootstrap: result.value,
            legacyPaths: widget.legacyPaths,
            migrationSource:
                widget.migrationSource ?? OfficialMigrationSource(createDefaultMigrationSource(), rootBundle),
            client: widget.cloud!,
            logout: widget.logout!,
            builder: shell);
      }
      return shell();
    }
    if (result is Err<BootstrapSuccess>) {
      final error = result.error;
      final failure = error is BootstrapFailure
          ? error
          : BootstrapFailure(message: userErrorMessage(error));
      return BootstrapErrorPage(
          failure: failure,
          logout: widget.logout,
          retry: () {
            setState(() => _loading = true);
            _start();
          });
    }
    return const BootstrapErrorPage(
      failure: BootstrapFailure(message: '启动状态未知'),
    );
  }
}

