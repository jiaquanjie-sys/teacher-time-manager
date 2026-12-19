import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import '../core/paths/app_paths.dart';
import '../core/paths/app_paths_factory.dart';
import '../core/platform/desktop_capability.dart';
import '../data/db/bootstrap.dart';
import '../data/db/migration_source.dart';
import '../data/remote/cloud_client.dart';
import 'account_session.dart';
import 'cloud_gate.dart';
import 'theme.dart';
import 'workspace_composition.dart';
import 'public_workspace.dart';

class PublicComposition implements WorkspaceComposition {
  const PublicComposition();
  @override
  Widget buildWorkspace(BuildContext context, WorkspaceContext workspace) =>
      PublicWorkspace(workspace: workspace);
}

class PublicFrameworkApp extends StatefulWidget {
  const PublicFrameworkApp({super.key, required this.desktop});
  final DesktopCapability desktop;
  @override
  State<PublicFrameworkApp> createState() => _PublicFrameworkAppState();
}

class _PublicFrameworkAppState extends State<PublicFrameworkApp> {
  late final paths = createDefaultAppPaths();
  static const address = String.fromEnvironment('TTM_CLOUD_URL');
  @override
  void dispose() {
    widget.desktop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: '时间工作台 · 基础版',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate
        ],
        home: address.isEmpty
            ? const Scaffold(
                body: Center(
                    child: Text(
                        '缺少官方登录服务地址。请按 BUILDING.md 配置 TTM_CLOUD_URL 后重新构建。')))
            : FutureBuilder<AppPaths>(
                future: paths,
                builder: (context, snapshot) {
                  if (snapshot.hasError)
                    return const Scaffold(
                        body: Center(child: Text('无法打开本机资料目录')));
                  if (!snapshot.hasData)
                    return const Scaffold(
                        body: Center(child: CircularProgressIndicator()));
                  try {
                    final store = VerifiedAccountStore(address);
                    return CloudGate(
                        address: address,
                        paths: snapshot.data!,
                        localAccounts: store,
                        builder: (paths, client, logout) => _LocalBootstrap(
                            key: ObjectKey(client),
                            paths: paths,
                            client: client,
                            logout: logout,
                            desktop: widget.desktop));
                  } catch (_) {
                    return const Scaffold(
                        body: Center(child: Text('登录服务地址无效，请检查配置')));
                  }
                }),
      );
}

class _LocalBootstrap extends StatefulWidget {
  const _LocalBootstrap(
      {super.key,
      required this.paths,
      required this.client,
      required this.logout,
      required this.desktop});
  final AppPaths paths;
  final CloudClient client;
  final VoidCallback logout;
  final DesktopCapability desktop;
  @override
  State<_LocalBootstrap> createState() => _LocalBootstrapState();
}

class _LocalBootstrapState extends State<_LocalBootstrap> {
  BootstrapSuccess? opened;
  bool disposed = false;
  late final Future<BootstrapSuccess> loading = _open();
  Future<BootstrapSuccess> _open() async {
    final result = (await DatabaseBootstrap(
                paths: widget.paths,
                migrationSource: AssetMigrationSource(rootBundle))
            .run())
        .unwrap();
    if (disposed) {
      result.database.dispose();
      throw StateError('工作区已关闭');
    }
    opened = result;
    return result;
  }

  @override
  void dispose() {
    disposed = true;
    opened?.database.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<BootstrapSuccess>(
      future: loading,
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return Scaffold(
              body: Center(child: Text('无法打开本地资料：${snapshot.error}')));
        if (!snapshot.hasData)
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        return const PublicComposition().buildWorkspace(
            context,
            WorkspaceContext(
                bootstrap: snapshot.data!,
                account: AccountSession(
                    accountId: widget.client.userId!,
                    client: widget.client,
                    logout: widget.logout,
                    hasVerifiedLogin: true),
                desktop: widget.desktop));
      });
}
