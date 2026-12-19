import 'connection_startup.dart';
import 'package:teacher_time_manager/domain/services/support_copies.dart';
import 'package:teacher_time_manager/modules/settings/ui/support_diagnostics_page.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'dart:async';
import 'package:teacher_time_manager/domain/services/offline_lease.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/domain/services/sync_schema_view.dart';
import 'package:teacher_time_manager/domain/services/workspace_changes.dart';
import 'package:teacher_time_manager/modules/home/ui/sync_conflict_guide.dart';
import 'package:teacher_time_manager/domain/services/workspace_diagnostics.dart';
import 'package:teacher_time_manager/modules/settings/ui/cloud_profile_panel.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/domain/services/legacy_cloud_migration.dart';
import 'package:teacher_time_manager/modules/settings/ui/data_pack_panel.dart';
import 'package:teacher_time_manager/domain/services/cloud_data_pack_transfer.dart';
import 'package:teacher_time_manager/domain/services/data_integrity_cleaner.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' show Database;
import 'package:teacher_time_manager/core/paths/account_paths.dart';
import 'package:teacher_time_manager/core/result/result.dart';
import 'package:teacher_time_manager/core/paths/app_paths.dart';
import 'package:teacher_time_manager/data/db/bootstrap.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/cloud_membership.dart';
import 'package:teacher_time_manager/domain/services/local_snapshot_replace.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/data/remote/remembered_login.dart';
import 'package:teacher_time_manager/app/service_terms.dart';
import 'package:teacher_time_manager/modules/settings/ui/app_update_panel.dart';
import 'package:teacher_time_manager/domain/services/update_version.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration_api.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/modules/settings/ui/legacy_institution_exit_wizard.dart';
import 'package:teacher_time_manager/modules/settings/ui/rule_migration_wizard.dart';
import 'package:teacher_time_manager/modules/settings/ui/rule_rollback_wizard.dart';

typedef CloudBuilder = Widget Function(
    AppPaths paths, CloudClient client, VoidCallback logout);

bool _isConnectionFailure(Object error) =>
    error is CloudFailure && (error.status == 0 || error.status >= 500);

/// Network, timeout, rate limit and server errors. Login rejection and an
/// explicit membership denial are not transient.
bool _isTransientCloudFailure(Object error) =>
    error is CloudFailure &&
    (error.status == 0 ||
        error.status == 408 ||
        error.status == 429 ||
        error.status >= 500);

class CloudGate extends StatefulWidget {
  const CloudGate(
      {super.key,
      required this.address,
      required this.paths,
      this.rememberedLogin,
      this.clientFactory,
      required this.builder});
  final String address;
  final AppPaths paths;
  final CloudBuilder builder;
  final RememberedLogin? rememberedLogin;
  final CloudClient Function(String)? clientFactory;
  @override
  State<CloudGate> createState() => _CloudGateState();
}

class _CloudGateState extends State<CloudGate> {
  final email = TextEditingController();
  final realName = TextEditingController();
  Map<String, dynamic>? profile;
  final password = TextEditingController();
  CloudClient? client;
  AccountPaths? account;
  List<Map<String, String>> commonAccounts = [];
  bool register = false, busy = false;
  bool loginNetworkFailed = false;
  int loginEpoch = 0;
  String? error;
  bool remember = false, accepted = false, loadingLogin = true;
  late final credentials =
      widget.rememberedLogin ?? RememberedLogin(widget.address);

  @override
  void initState() {
    super.initState();
    restoreLogin();
  }

  Future<void> restoreLogin({bool auto = true}) async {
    var shouldLogin = false;
    try {
      final saved = await credentials.read();
      try {
        commonAccounts = await credentials.accounts();
      } catch (_) {}
      if (!mounted) return;
      if (saved != null) {
        email.text = saved['email']!;
        password.text = saved['password']!;
        remember = true;
        accepted = true;
        shouldLogin = auto;
      }
    } catch (_) {
      if (mounted) error = '无法读取已记住的账号，请手动输入。';
    } finally {
      if (mounted) setState(() => loadingLogin = false);
    }
    if (mounted && shouldLogin) await login();
  }

  Future<void> chooseAccount(Map<String, String> saved) async {
    if (busy || loadingLogin) return;
    setState(() {
      register = false;
      email.text = saved['email']!;
      password.text = saved['password'] ?? '';
      remember = saved.containsKey('password');
      accepted = true;
      error = null;
    });
    if (remember) await login();
  }

  Future<void> forgetAccount(String identifier) async {
    if (busy || loadingLogin) return;
    setState(() => busy = true);
    try {
      await credentials.forget(identifier);
      final rows = await credentials.accounts();
      if (mounted) {
        setState(() {
          commonAccounts = rows;
          if (email.text == identifier) {
            password.clear();
            remember = false;
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = '无法移除此常用账号，请重试');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> changeRemember(bool value) async {
    setState(() {
      remember = value;
      busy = true;
    });
    try {
      if (!value) {
        if ((await credentials.read())?['email'] == email.text.trim()) {
          await credentials.clear();
        } else {
          await credentials.clearPassword(email.text.trim());
        }
        final rows = await credentials.accounts();
        if (mounted) setState(() => commonAccounts = rows);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          remember = true;
          error = '未能清除保存的凭据，请重试。';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> login() async {
    if (busy || loadingLogin) return;
    if (!accepted) {
      setState(() => error = '请先阅读并勾选同意服务条款与风险说明。');
      return;
    }
    final attempt = ++loginEpoch;
    setState(() {
      busy = true;
      loginNetworkFailed = false;
      error = null;
    });
    try {
      final api = (widget.clientFactory?.call(widget.address) ??
          CloudClient(widget.address))
        ..appVersion = updateVersion;
      final response = await api.request(
          'POST',
          register ? '/v1/register' : '/v1/login',
          register
              ? {
                  'phone': email.text,
                  'realName': realName.text,
                  'password': password.text
                }
              : {'identifier': email.text, 'password': password.text});
      if (!mounted || attempt != loginEpoch) return;
      final id = response['userId'] as String;
      if (!RegExp(r'^[a-f0-9-]{36}$').hasMatch(id)) {
        throw CloudFailure('账号资料无效');
      }
      api.token = response['token'] as String;
      api.userId = id;
      // The server origin is part of the cache key: identical account IDs on
      // separate deployments must never share local data.
      final origin = sha256.convert(utf8.encode(api.base.origin)).toString();
      final root = await widget.paths.dataDir();
      final paths =
          AccountPaths(Directory(p.join(root.path, 'accounts', origin, id)));
      try {
        final responseProfile = response['profile'];
        final loginIdentifier = responseProfile is Map &&
                (responseProfile['phone'] as String? ?? '').isNotEmpty
            ? responseProfile['phone'] as String
            : email.text.trim();
        if (remember) {
          await credentials.save(loginIdentifier, password.text);
        } else {
          await credentials.clearActive();
        }
        await credentials.rememberAccount(
            loginIdentifier,
            responseProfile is Map
                ? (responseProfile['realName'] as String? ?? '')
                : '',
            id,
            remember ? password.text : null);
        if (remember) {
          unawaited(OfflineLease(widget.address)
              .refresh(api, id,
                  identifier: loginIdentifier,
                  profile: responseProfile is Map
                      ? Map<String, dynamic>.from(responseProfile)
                      : null)
              .catchError((_) {
            /* Online login remains available if lease issuance fails. */
          }));
        }
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('登录成功，但无法保存账号密码；下次请手动输入。')));
        }
      }
      if (!mounted || attempt != loginEpoch) return;
      password.clear();
      setState(() {
        client = api;
        account = paths;
        profile = response['profile'] is Map
            ? Map<String, dynamic>.from(response['profile'] as Map)
            : null;
      });
    } catch (e) {
      if (!mounted || attempt != loginEpoch) return;
      loginNetworkFailed = !register && _isConnectionFailure(e);
      if (mounted) setState(() => error = userErrorMessage(e));
    } finally {
      if (mounted && attempt == loginEpoch) setState(() => busy = false);
    }
  }

  Future<void> enterOffline() async {
    if (!remember || register) return;
    final attempt = loginEpoch;
    final matches = commonAccounts.where((a) =>
        a['email'] == email.text.trim() &&
        a['password'] == password.text &&
        (a['id'] ?? '').isNotEmpty);
    if (matches.isNotEmpty) {
      try {
        final id = matches.first['id']!;
        final saved = await OfflineLease(widget.address).read(id);
        if (saved != null &&
            mounted &&
            (saved['profile'] is! Map ||
                saved['profile']['needsProfile'] != true)) {
          final api = widget.clientFactory?.call(widget.address) ??
              CloudClient(widget.address);
          api.appVersion = updateVersion;
          api.token = saved['token'] as String?;
          api.userId = id;
          api.offlineAuthorization =
              Map<String, dynamic>.from(saved['lease'] as Map);
          api.offlineReadOnly = true;
          final origin =
              sha256.convert(utf8.encode(api.base.origin)).toString();
          final root = await widget.paths.dataDir();
          final paths = AccountPaths(
              Directory(p.join(root.path, 'accounts', origin, id)));
          if (mounted && attempt == loginEpoch)
            setState(() {
              loginEpoch++;
              busy = false;
              client = api;
              account = paths;
              profile = saved['profile'] is Map
                  ? Map<String, dynamic>.from(saved['profile'] as Map)
                  : null;
              error = null;
            });
          return;
        }
      } catch (_) {/* Invalid/expired leases must not unlock a cache. */}
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('本机没有此账号的有效离线授权，请联网登录后再试（错误代码：OFFLINE_AUTH_REQUIRED）')));
    }
  }

  @override
  void dispose() {
    email.dispose();
    realName.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (account != null && profile?['needsProfile'] == true) {
      return Scaffold(
          body: Center(
              child: SingleChildScrollView(
                  child: SizedBox(
                      width: 460,
                      child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: CloudProfilePanel(
                              client: client!,
                              initial: profile,
                              rememberedLogin: credentials,
                              completion: true,
                              onSaved: (value) =>
                                  setState(() => profile = value),
                              onCancel: () async {
                                try {
                                  await client!.request('POST', '/v1/logout');
                                } catch (_) {}
                                if (mounted) {
                                  setState(() {
                                    account = null;
                                    client = null;
                                    profile = null;
                                  });
                                }
                              }))))));
    }
    if (account != null) {
      return widget.builder(account!, client!, () {
        setState(() {
          account = null;
          client = null;
          accepted = false;
          loadingLogin = true;
        });
        restoreLogin(auto: false);
      });
    }
    if (loadingLogin || busy || loginNetworkFailed) {
      return Scaffold(
          body: ConnectionStartup(
        error: loginNetworkFailed ? error : null,
        retryEnabled: !busy && !loadingLogin,
        onBack: () => setState(() {
          loginEpoch++;
          busy = false;
          loginNetworkFailed = false;
        }),
        onRetry: () {
          if (!busy && !loadingLogin) login();
        },
        onOffline: remember && !register ? enterOffline : null,
      ));
    }
    return Scaffold(
        body: Center(
            child: SingleChildScrollView(
                child: SizedBox(
                    width: 420,
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(register ? '创建云端账号' : '登录云端账号',
                            style: Theme.of(context).textTheme.headlineSmall),
                        if (!register && commonAccounts.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Text('常用账号（点击切换）'),
                          SizedBox(
                              height: 140,
                              child: ListView(children: [
                                for (final saved in commonAccounts)
                                  ListTile(
                                    dense: true,
                                    title: Text(
                                        '${saved['name'] ?? ''}  ${saved['email']}'),
                                    subtitle: Text(saved.containsKey('password')
                                        ? '已记住密码'
                                        : '登录时需要输入密码'),
                                    onTap: busy || loadingLogin
                                        ? null
                                        : () => chooseAccount(saved),
                                    trailing: IconButton(
                                        tooltip: '移除此常用账号',
                                        onPressed: busy || loadingLogin
                                            ? null
                                            : () =>
                                                forgetAccount(saved['email']!),
                                        icon: const Icon(Icons.close)),
                                  ),
                              ])),
                        ],
                        const SizedBox(height: 16),
                        TextField(
                            controller: email,
                            enabled: !busy && !loadingLogin,
                            keyboardType: register
                                ? TextInputType.phone
                                : TextInputType.text,
                            decoration: InputDecoration(
                                labelText:
                                    register ? '手机号（必填）' : '手机号 / 姓名 / 邮箱')),
                        if (register)
                          TextField(
                              controller: realName,
                              enabled: !busy && !loadingLogin,
                              maxLength: 40,
                              decoration:
                                  const InputDecoration(labelText: '真实姓名（必填）')),
                        TextField(
                            controller: password,
                            enabled: !busy && !loadingLogin,
                            obscureText: true,
                            decoration:
                                const InputDecoration(labelText: '密码（至少10位）'),
                            onSubmitted: (_) {
                              if (!busy) login();
                            }),
                        const SizedBox(height: 16),
                        CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text('记住账号密码'),
                            subtitle: const Text('下次自动登录，仅在自己的电脑上启用'),
                            value: remember,
                            onChanged: busy || loadingLogin
                                ? null
                                : (v) => changeRemember(v!)),
                        Row(children: [
                          Checkbox(
                              value: accepted,
                              onChanged: busy || loadingLogin
                                  ? null
                                  : (v) => setState(() => accepted = v!)),
                          const Text('我已阅读并同意'),
                          Flexible(
                              child: TextButton(
                                  onPressed: () => showServiceTerms(context),
                                  child: const Text('服务条款与风险说明'))),
                        ]),
                        if (error != null) SelectableText(error!),
                        FilledButton(
                            onPressed: busy || loadingLogin || !accepted
                                ? null
                                : login,
                            child: Text(busy
                                ? '连接中…'
                                : register
                                    ? '注册并登录'
                                    : '登录')),
                        TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() => register = !register),
                            child: Text(register ? '已有账号，去登录' : '没有账号，去注册')),
                        const Text('账号资料自动保存至云端。旧版本单机资料将在登录后自动迁移至当前账号。'),
                      ]),
                    )))));
  }
}

class CloudWorkspace extends StatefulWidget {
  const CloudWorkspace(
      {super.key,
      required this.bootstrap,
      this.legacyPaths,
      this.migrationSource,
      required this.client,
      required this.logout,
      required this.builder});
  final BootstrapSuccess bootstrap;
  final AppPaths? legacyPaths;
  final MigrationSource? migrationSource;
  final CloudClient client;
  final VoidCallback logout;
  final Widget Function(CloudMembership membership) builder;
  @override
  State<CloudWorkspace> createState() => _CloudWorkspaceState();
}

class _CloudWorkspaceState extends State<CloudWorkspace>
    with WidgetsBindingObserver {
  bool supportAllowed = false;
  SupportCopy? diagnosticCopy;
  late final supportCopies = SupportCopies(widget.bootstrap.dataDir,
      migrationSource: widget.migrationSource);
  Future<void> checkSupportAccess() async {
    try {
      final result =
          await widget.client.request('GET', '/v1/support/capabilities');
      if (mounted) setState(() => supportAllowed = result['enabled'] == true);
    } catch (_) {/* Older servers have no support mode. */}
  }

  Future<void> openSupportDiagnostics({String initialQuery = ''}) async {
    if (!supportAllowed) return;
    if (recovering || importing) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('正在导入或恢复资料，请完成后再进入诊断空间')));
      return;
    }
    final password = TextEditingController();
    String? value;
    try {
      value = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
                  title: const Text('验证诊断权限'),
                  content: TextField(
                      controller: password,
                      obscureText: true,
                      autofocus: true,
                      decoration:
                          const InputDecoration(labelText: '请再次输入当前账号密码'),
                      onSubmitted: (_) =>
                          Navigator.pop(context, password.text)),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, password.text),
                        child: const Text('验证'))
                  ]));
    } finally {
      password.dispose();
    }
    if (value == null || !mounted) return;
    try {
      final grant = await widget.client
          .request('POST', '/v1/support/unlock', {'password': value});
      widget.client.supportToken = grant['token'] as String;
      if (!mounted) return;
      final copy = await Navigator.of(context).push<SupportCopy>(
          MaterialPageRoute(
              builder: (_) => SupportDiagnosticsPage(
                  initialQuery: initialQuery,
                  client: widget.client,
                  store: supportCopies)));
      if (copy != null) {
        if (mounted) {
          setState(() => diagnosticCopy = copy);
        } else {
          copy.close();
        }
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(userErrorMessage(e))));
    }
  }

  Future<void> leaveDiagnostic({bool refresh = false}) async {
    final copy = diagnosticCopy;
    if (copy == null) return;
    setState(() => diagnosticCopy = null);
    await WidgetsBinding.instance.endOfFrame;
    copy.close();
    if (refresh && mounted)
      await openSupportDiagnostics(
          initialQuery: (copy.source['phone'] as String?) ?? '');
  }

  RecordSyncStore? recordSync;
  DateTime lastPull = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime retryAt = DateTime.fromMillisecondsSinceEpoch(0);
  int failures = 0;
  bool resolvingConflicts = false;
  late final syncKeysFile =
      File(p.join(widget.bootstrap.dataDir, 'record-sync-keys.json'));
  // Separate from the keys file, which installed 0.2.34 also reads.
  late final syncColumnsFile =
      File(p.join(widget.bootstrap.dataDir, 'record-sync-columns.json'));
  Map<String, dynamic>? get declaredSync {
    try {
      return syncColumnsFile.existsSync()
          ? Map<String, dynamic>.from(
              jsonDecode(syncColumnsFile.readAsStringSync()) as Map)
          : null;
    } on FormatException {
      return null;
    }
  }

  SyncSchemaView get serverSchema =>
      SyncSchemaView(declaredSync?['schema'] as int?);
  late final diagnostics = WorkspaceDiagnostics.attach(
      widget.bootstrap.database, widget.bootstrap.dataDir);
  Timer? timer;
  Timer? reconnectTimer;
  int reconnectFailures = 0;
  bool connectionOffline = false;
  bool startupVisible = true;
  final connectionChanged = ValueNotifier<int>(0);
  late final updates = AppUpdateController(widget.client, () async {
    if (busy || importing || starting || recovering) {
      throw StateError('正在同步或恢复资料，请完成后再更新');
    }
    await backupCache(portableRequired: false);
  }, onReadOnly: (readOnly) {
    membership.setUpdateReadOnly(readOnly);
    memberChanged();
  });
  late final membership = CloudMembership(widget.client);
  bool ready = false, busy = false, blocked = false;
  bool snapshotReplacePending = false;
  bool _replaceDialogOpen = false;
  bool importing = false;
  bool starting = false;
  bool recovering = false;
  bool authRequired = false;
  bool hasCache = false;
  int workspaceEpoch = 0;
  final workspaceStorage = PageStorageBucket();
  String status = '正在读取云端资料…';
  int revision = 0;
  bool adoptRemote = false;
  String? savedDigest;
  Map<String, dynamic> pendingCleanup = {};
  String? _cleanupOperationId;
  late final packService = DataPackService(widget.bootstrap.database,
      dataDir: widget.bootstrap.dataDir);
  late final staging =
      File(p.join(widget.bootstrap.dataDir, 'cloud-staging.json'));
  late final stateFile =
      File(p.join(widget.bootstrap.dataDir, 'cloud-state.json'));
  Map<String, dynamic> export() {
    recordSync?.materializeResource(widget.bootstrap.dataDir);
    packService.exportToPath(
        staging.path,
        const DataPackExportOptions(
            includeNotifications: true, includeSkinFiles: false));
    final pack = jsonDecode(staging.readAsStringSync()) as Map<String, dynamic>;
    if (DataIntegrityCleaner.changed(pendingCleanup)) {
      pack['cleanup'] = DataIntegrityCleaner.combine(
          Map<String, dynamic>.from(pack['cleanup'] as Map? ?? {}),
          pendingCleanup);
    }
    return pack;
  }

  String legacyDigest(Map<String, dynamic> pack) => sha256
      .convert(utf8.encode(jsonEncode({...pack}..remove('exportedAt'))))
      .toString();
  String digest(Map<String, dynamic> pack) =>
      sha256.convert(utf8.encode(content(pack))).toString();
  void saveState() {
    final temp = File('${stateFile.path}.tmp');
    temp.writeAsStringSync(
        jsonEncode({
          'revision': revision,
          'digest': savedDigest,
          'digestFormat': 2,
          'cleanup': pendingCleanup,
          'adoptRemote': adoptRemote,
        }),
        flush: true);
    temp.renameSync(stateFile.path);
  }

  @override
  void initState() {
    super.initState();
    widget.client
      ..appVersion = updateVersion
      ..schemaVersion = widget.bootstrap.database
          .select('SELECT COALESCE(MAX(version),0) AS v FROM schema_version')
          .first['v'] as int;
    membership.addListener(memberChanged);
    membership.onVerified = () {
      if (!mounted || starting || authRequired || snapshotReplacePending) {
        return;
      }
      if (recordSync?.conflicts.isNotEmpty == true) return;
      connectionOffline = false;
      blocked = false;
      membership.syncReadOnly = false;
      reconnectFailures = 0;
      reconnectTimer?.cancel();
      failures = 0;
      retryAt = DateTime.fromMillisecondsSinceEpoch(0);
      final db = widget.bootstrap.database;
      final writable = LocalSnapshotReplace.accepted(
              Directory(widget.bootstrap.dataDir)) &&
          membership.canWrite;
      db.execute('PRAGMA query_only=${writable ? 0 : 1}');
      WorkspaceChanges.forDatabase(db).accessChanged(writable);
      if (mounted) setState(() {});
      if (busy || recordSync?.generation == null) return;
      unawaited(syncRecords(force: true, pullFirst: true));
    };
    WidgetsBinding.instance.addObserver(this);
    diagnostics.event('workspace.open');
    unawaited(checkSupportAccess());
    startupVisible = !widget.client.offlineReadOnly;
    connectionOffline = widget.client.offlineReadOnly;
    membership.openRedeem = redeem;
    membership.start();
    updates.start();
    start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !ready || authRequired) return;
    if (snapshotReplacePending) return;
    if (connectionOffline && !starting && !busy) {
      unawaited(start());
      return;
    }
    unawaited(membership.onAppResumed());
    if (!starting && !busy && !blocked) {
      failures = 0;
      retryAt = DateTime.fromMillisecondsSinceEpoch(0);
      unawaited(syncRecords(force: true, pullFirst: true));
    }
  }

  void memberChanged() {
    if (ready && !blocked && !starting && !connectionOffline && !authRequired) {
      widget.bootstrap.database
          .execute('PRAGMA query_only = ${membership.canWrite ? 0 : 1}');
      WorkspaceChanges.forDatabase(widget.bootstrap.database)
          .accessChanged(membership.canWrite);
    }
    if (mounted) setState(() {});
  }

  Future<void> redeem() async {
    final controller = TextEditingController();
    var submitting = false;
    String? error;
    try {
      await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => StatefulBuilder(
              builder: (dialogContext, update) => AlertDialog(
                    title: const Text('兑换授权码'),
                    content: SizedBox(
                        width: 460,
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          const Text('授权码仅可使用一次，兑换后会员绑定当前账号。续费会在剩余期限上累加。'),
                          TextField(
                              controller: controller,
                              enabled: !submitting,
                              decoration:
                                  const InputDecoration(labelText: '授权码')),
                          if (error != null) Text(error!),
                        ])),
                    actions: [
                      TextButton(
                          onPressed: submitting
                              ? null
                              : () => Navigator.pop(dialogContext),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: submitting
                              ? null
                              : () async {
                                  update(() {
                                    submitting = true;
                                    error = null;
                                  });
                                  try {
                                    await membership.redeem(controller.text);
                                    if (dialogContext.mounted) {
                                      Navigator.pop(dialogContext);
                                    }
                                  } catch (e) {
                                    if (dialogContext.mounted) {
                                      update(() {
                                        error = userErrorMessage(e);
                                        submitting = false;
                                      });
                                    }
                                  }
                                },
                          child: Text(submitting ? '兑换中…' : '确认兑换'))
                    ],
                  )));
    } finally {
      controller.dispose();
    }
  }

  Future<void> start() async {
    if (starting || busy || recovering) return;
    starting = true;
    reconnectTimer?.cancel();
    membership.syncReadOnly = true;
    widget.bootstrap.database.execute('PRAGMA query_only=ON');
    WorkspaceChanges.forDatabase(widget.bootstrap.database)
        .accessChanged(false);
    if (mounted) {
      setState(() {});
      connectionChanged.value++;
    }
    timer?.cancel();
    final db = widget.bootstrap.database;
    final startupWatch = Stopwatch()..start();
    final stageWatch = Stopwatch()..start();
    void markStartup(String stage) {
      diagnostics.event('startup.$stage', milliseconds: stageWatch.elapsedMilliseconds);
      stageWatch.reset();
    }
    try {
      db.execute('PRAGMA query_only=OFF');
      UserSettingsRepository(db).ensureDefaultRow();
      if (syncKeysFile.existsSync()) {
        final declared = declaredSync?['columns'];
        recordSync = RecordSyncStore(db)
          ..install(
              Map<String, dynamic>.from(
                  jsonDecode(syncKeysFile.readAsStringSync()) as Map),
              serverColumns:
                  declared is Map ? Map<String, dynamic>.from(declared) : null);
      }
      if (widget.client.offlineAuthorization != null) {
        membership.acceptOffline(widget.client.offlineAuthorization!);
      }
      membership.syncReadOnly = true;
      ready = true;
      hasCache = true;
      // Stay read-only until the cloud check in the finally block succeeds.
      db.execute('PRAGMA query_only=ON');
      WorkspaceChanges.forDatabase(db).accessChanged(false);
      if (mounted) setState(() {});
      markStartup('local_prepare');
      await membership.refresh();
      markStartup('membership');
      if (!mounted) return;
      if (membership.offline) throw CloudFailure('无法连接云端，请检查网络后重试');
      widget.client.offlineAuthorization = null;
      widget.client.offlineReadOnly = false;

      var local = <String, dynamic>{};
      var damagedState = false;
      if (stateFile.existsSync()) {
        try {
          final decoded = jsonDecode(stateFile.readAsStringSync());
          if (decoded is Map) {
            local = Map<String, dynamic>.from(decoded);
          } else {
            damagedState = true;
          }
        } on FormatException {
          damagedState = true;
        }
      }
      revision = local['revision'] as int? ?? 0;
      adoptRemote = local['adoptRemote'] == true;
      savedDigest = local['digest'] as String?;
      pendingCleanup =
          Map<String, dynamic>.from(local['cleanup'] as Map? ?? {});

      if (widget.legacyPaths != null && recordSync?.generation == null) {
        await migrateLegacy();
        if (!mounted) return;
      }

      if (damagedState) {
        blocked = true;
        authRequired = false;
        status = '本机同步状态文件损坏，请先备份本机资料，再选择恢复方式';
        diagnostics.event('startup.fallback', reason: 'damaged_state');
        return;
      }

      // Cached workspace stays visible but read-only until cloud validation ends.
      if (stateFile.existsSync()) {
        db.execute('PRAGMA query_only=ON');
        WorkspaceChanges.forDatabase(db).accessChanged(false);
      }

      if (_syncBaselineDamaged(db)) {
        blocked = true;
        authRequired = false;
        status = '本机同步基准损坏，请先备份本机资料，再选择恢复方式';
        diagnostics.event('startup.fallback', reason: 'missing_baseline');
        return;
      }

      final incremental = _canIncrementalStartup(db);
      diagnostics.event('startup.mode',
          operation: incremental ? 'incremental' : 'bootstrap');
      if (incremental) {
        await _startupIncremental(db, markStartup);
      } else {
        await _startupBootstrap(db, local, markStartup);
      }

      connectionOffline = false;
      reconnectFailures = 0;
      membership.syncReadOnly = false;
      blocked = recordSync!.conflicts.isNotEmpty;
      status = blocked ? '本机与云端都有不同的修改，请先处理冲突' : '';
      authRequired = false;
      retryAt = DateTime.fromMillisecondsSinceEpoch(0);
      if (!blocked) unawaited(promptEmailBinding());
      if (!blocked) unawaited(checkMigration());
    } catch (e) {
      if (e is _SyncBaselineRecovery) {
        diagnostics.event('startup.fallback', reason: e.reason);
        connectionOffline = false;
        authRequired = false;
        blocked = true;
        status = e.message;
      } else {
        connectionOffline = _isConnectionFailure(e);
        authRequired = e is CloudFailure && e.status == 401;
        if (connectionOffline) scheduleReconnect();
        if (authRequired) membership.rejectWrite();
        blocked = !authRequired;
        status = '尚未保存到云端：${userErrorMessage(e)}';
      }
    } finally {
      diagnostics.event('startup.total', milliseconds: startupWatch.elapsedMilliseconds);
      starting = false;
      if (recordSync != null && !connectionOffline && !authRequired) {
        unawaited(_refreshPayroll(db));
      }
      if (!connectionOffline) startupVisible = false;
      if (mounted) connectionChanged.value++;
      final replaceAccepted = LocalSnapshotReplace.accepted(
          Directory(widget.bootstrap.dataDir));
      final writable = replaceAccepted &&
          membership.canWrite &&
          !blocked &&
          !authRequired;
      db.execute('PRAGMA query_only=${writable ? 0 : 1}');
      WorkspaceChanges.forDatabase(db).accessChanged(writable);
      if (mounted) {
        setState(() {});
        timer = Timer.periodic(const Duration(seconds: 3), (_) => upload());
        if (replaceAccepted &&
            recordSync?.generation != null &&
            !blocked &&
            !authRequired &&
            !snapshotReplacePending) {
          unawaited(upload());
        }
        if (!replaceAccepted && !authRequired && !connectionOffline) {
          unawaited(_offerSnapshotReplace());
        }
      }
    }
  }

  void scheduleReconnect() {
    reconnectTimer?.cancel();
    const delays = [5, 10, 20, 30, 60];
    final delay = delays[reconnectFailures.clamp(0, delays.length - 1)];
    reconnectFailures++;
    reconnectTimer = Timer(Duration(seconds: delay), () {
      if (mounted && connectionOffline && !authRequired) {
        if (editorActive) {
          scheduleReconnect();
        } else {
          start();
        }
      }
    });
  }

  void enterReadOnlyCache() {
    if (!hasCache || authRequired) return;
    membership.syncReadOnly = true;
    widget.bootstrap.database.execute('PRAGMA query_only=ON');
    WorkspaceChanges.forDatabase(widget.bootstrap.database)
        .accessChanged(false);
    setState(() {
      startupVisible = false;
      ready = true;
    });
  }

  Future<void> reconnectWithProgress() async {
    unawaited(showDialog<void>(
        context: context,
        builder: (context) => Dialog(
            child: SizedBox(
                width: 470,
                height: 430,
                child: ValueListenableBuilder<int>(
                    valueListenable: connectionChanged,
                    builder: (_, __, ___) => ConnectionStartup(
                        compact: true,
                        retryEnabled: !starting && !busy,
                        finished: !starting && !busy && !connectionOffline,
                        completionMessage: status.isNotEmpty
                            ? status
                            : (membership.canWrite
                                ? '资料已同步，可以编辑。'
                                : '连接成功，当前账号仅可查看。'),
                        error: !starting && connectionOffline ? status : null,
                        onRetry: () {
                          if (!starting && !busy) start();
                        }))))));
    if (starting || busy) return;
    final db = widget.bootstrap.database;
    membership.syncReadOnly = true;
    db.execute('PRAGMA query_only=ON');
    WorkspaceChanges.forDatabase(db).accessChanged(false);
    if (mounted) {
      setState(() {});
      connectionChanged.value++;
    }
    try {
      if (connectionOffline || blocked || authRequired) {
        await start();
        return;
      }
      await syncRecords(
          force: true, ignoreEditors: true, pullFirst: true, holdReadOnly: true);
      if (!mounted || connectionOffline) return;
      final writable = LocalSnapshotReplace.accepted(
              Directory(widget.bootstrap.dataDir)) &&
          membership.entitled &&
          !membership.offline &&
          !membership.updateReadOnly &&
          !blocked &&
          !authRequired;
      membership.syncReadOnly = !writable;
      db.execute('PRAGMA query_only=${writable ? 0 : 1}');
      WorkspaceChanges.forDatabase(db).accessChanged(writable);
      if (writable && status.isEmpty) {
        status = '资料已同步，可以编辑。';
      }
    } finally {
      if (mounted) {
        setState(() {});
        connectionChanged.value++;
      }
    }
  }

  void _resetSyncState() {
    final db = widget.bootstrap.database;
    db.execute('UPDATE sync_meta SET generation=NULL,cursor=0 WHERE id=1');
    db.execute('DELETE FROM sync_base');
    db.execute('DELETE FROM sync_journal');
    db.execute('DELETE FROM sync_pending');
    db.execute('DELETE FROM sync_conflicts');
  }

  /// Generation exists but baseline tables/files are unsafe for pull or reset.
  bool _syncBaselineDamaged(Database db) {
    final store = recordSync;
    if (store?.generation == null) return false;
    if (!syncKeysFile.existsSync()) return true;
    if (db
        .select(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_base'")
        .isEmpty) {
      return true;
    }
    final bases =
        db.select('SELECT count(*) n FROM sync_base').first['n'] as int;
    return bases == 0 && store!.cursor != 0;
  }

  /// Local generation/cursor and baseline rows are present and usable for pull.
  bool _canIncrementalStartup(Database db) {
    final store = recordSync;
    if (store == null || store.generation == null || !syncKeysFile.existsSync()) {
      return false;
    }
    if (db
        .select(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_base'")
        .isEmpty) {
      return false;
    }
    final bases =
        db.select('SELECT count(*) n FROM sync_base').first['n'] as int;
    if (bases == 0 && store.cursor != 0) return false;
    return true;
  }

  void _applySyncDeclaration(Map<String, dynamic> response) {
    final keys = response['keys'];
    if (keys is! Map) return;
    final declared = response['columns'];
    final db = widget.bootstrap.database;
    recordSync = RecordSyncStore(db)
      ..install(Map<String, dynamic>.from(keys),
          serverColumns:
              declared is Map ? Map<String, dynamic>.from(declared) : null);
    syncKeysFile.writeAsStringSync(jsonEncode(keys), flush: true);
    if (declared is Map) {
      syncColumnsFile.writeAsStringSync(
          jsonEncode({'schema': response['schema'], 'columns': declared}),
          flush: true);
    } else if (syncColumnsFile.existsSync()) {
      syncColumnsFile.deleteSync();
    }
  }

  Future<void> _startupIncremental(
      Database db, void Function(String stage) markStartup) async {
    var store = recordSync!;
    markStartup('local_prepare_done');
    var pages = 0;
    var changeCount = 0;
    var pullBytes = 0;
    var more = true;
    try {
      while (more && mounted) {
        final response = await widget.client.request('POST', '/v2/sync/pull',
            {'generation': store.generation, 'cursor': store.cursor});
        pullBytes += widget.client.lastResponseBytes ?? 0;
        pages++;
        if (!mounted) return;
        if (pages == 1) {
          db.execute('PRAGMA query_only=OFF');
          try {
            _applySyncDeclaration(response);
            store = recordSync!;
          } finally {
            db.execute('PRAGMA query_only=ON');
          }
        }
        final changed = <String>{};
        db.execute('PRAGMA query_only=OFF');
        try {
          store.atomic(() {
            for (final raw in response['changes'] as List) {
              final change = Map<String, dynamic>.from(raw as Map);
              store.accept({...change, 'generation': response['generation']},
                  pull: true);
              changeCount++;
              for (final row in change['records'] as List) {
                changed.add(row['table'] as String);
              }
            }
          });
        } finally {
          db.execute('PRAGMA query_only=ON');
        }
        if (changed.isNotEmpty) {
          WorkspaceChanges.forDatabase(db).applied(changed);
          store.materializeResource(widget.bootstrap.dataDir);
        }
        if (response['revision'] is int) revision = response['revision'] as int;
        more = response['hasMore'] == true;
      }
    } on CloudFailure catch (e) {
      if (e.status == 409) {
        throw _SyncBaselineRecovery(
            _baselineRecoveryReason(e.message),
            '云端同步基准已变化或游标无效，本机资料已保留。请先备份，再选择恢复方式。');
      }
      rethrow;
    }
    markStartup('incremental_pull');
    diagnostics.event('startup.incremental_pull',
        count: changeCount, pages: pages, bytes: pullBytes);

    // 本次不兼容升级在用户确认并用服务器资料替换本机之前，不上传旧队列。
    final replaceAccepted = LocalSnapshotReplace.accepted(
        Directory(widget.bootstrap.dataDir));
    final mayPush = replaceAccepted &&
        membership.entitled &&
        !membership.offline &&
        !membership.updateReadOnly;
    if (mayPush && store.conflicts.isEmpty) {
      var pushBytes = 0;
      var pushCount = 0;
      var relationRetries = 0;
      try {
        while (mounted && store.conflicts.isEmpty) {
          late final Map<String, dynamic>? operation;
          db.execute('PRAGMA query_only=OFF');
          try {
            operation = store.prepare();
            if (operation != null &&
                DataIntegrityCleaner.changed(pendingCleanup)) {
              operation['cleanup'] =
                  Map<String, dynamic>.from(pendingCleanup);
            }
          } finally {
            db.execute('PRAGMA query_only=ON');
          }
          if (operation == null) break;
          final Map<String, dynamic> receipt;
          try {
            receipt = await widget.client
                .request('POST', '/v2/sync/push', operation);
          } on CloudFailure catch (e) {
            if (e.status == 409 && _isLessonReject(e)) {
              status = e.message;
              break;
            }
            if (e.status == 409) {
              throw _SyncBaselineRecovery(
                  _baselineRecoveryReason(e.message),
                  '云端同步基准已变化或游标无效，本机资料已保留。请先备份，再选择恢复方式。');
            }
            if (e.status == 426) {
              // Keep the unsent queue. A later save can proceed once the
              // server accepts this version; do not freeze the workspace.
              status = '尚未保存到云端：${userErrorMessage(e)}';
              break;
            }
            if (e.status == 422 &&
                relationRetries < 3 &&
                _recoverRejectedPush(
                    store, operation['operationId'] as String)) {
              relationRetries++;
              continue;
            }
            rethrow;
          }
          pushBytes += widget.client.lastResponseBytes ?? 0;
          pushCount++;
          if (!mounted) return;
          db.execute('PRAGMA query_only=OFF');
          try {
            store.accept({...receipt, 'operationId': operation['operationId']});
          } finally {
            db.execute('PRAGMA query_only=ON');
          }
          if (receipt['conflicts'] == null) {
            if (receipt['revision'] is int) {
              revision = receipt['revision'] as int;
            }
            pendingCleanup = <String, dynamic>{};
          } else {
            break;
          }
        }
      } on _SyncBaselineRecovery {
        rethrow;
      }
      markStartup('incremental_push');
      diagnostics.event('startup.incremental_push',
          count: pushCount, bytes: pushBytes);
    } else {
      markStartup('incremental_push_skipped');
    }

    db.execute('PRAGMA query_only=OFF');
    try {
      final cleanup = DataIntegrityCleaner.clean(db);
      if (DataIntegrityCleaner.changed(cleanup)) {
        pendingCleanup = DataIntegrityCleaner.combine(pendingCleanup, cleanup);
      }
      savedDigest = digest(export());
      saveState();
    } finally {
      db.execute('PRAGMA query_only=ON');
    }
    markStartup('cleanup_digest');
  }

  String _baselineRecoveryReason(String message) {
    if (message.contains('游标')) return 'invalid_cursor';
    if (message.contains('基准')) return 'generation_mismatch';
    return 'baseline_recovery';
  }

  Future<void> _startupBootstrap(Database db, Map<String, dynamic> local,
      void Function(String stage) markStartup) async {
    final hadConflicts = recordSync?.conflicts.length ?? 0;
    // A reconnect records the digest before its queue is uploaded, so a
    // matching digest alone does not prove the queue reached the cloud.
    final hadPending = recordSync?.pendingCount ?? 0;
    final currentPack = export();
    final digestMatches = savedDigest != null &&
        ((local['digestFormat'] == 2)
                ? digest(currentPack)
                : legacyDigest(currentPack)) ==
            savedDigest;
    final clean = adoptRemote ||
        (digestMatches && hadConflicts == 0 && hadPending == 0);
    markStartup('local_digest');

    final remote = await widget.client.request('GET', '/v1/snapshot');
    diagnostics.event('startup.snapshot',
        bytes: widget.client.lastResponseBytes);
    markStartup('snapshot');
    final cloudRevision = remote['revision'] as int;
    final boot = await widget.client.request('POST', '/v2/sync/bootstrap',
        {'revision': cloudRevision, 'baseRevision': revision});
    diagnostics.event('startup.bootstrap_download',
        bytes: widget.client.lastResponseBytes,
        count: (boot['records'] as List?)?.length);
    markStartup('bootstrap_download');
    if (!mounted) return;

    db.execute('PRAGMA query_only=OFF');
    final declared = boot['columns'];
    recordSync = RecordSyncStore(db)
      ..install(Map<String, dynamic>.from(boot['keys'] as Map),
          serverColumns:
              declared is Map ? Map<String, dynamic>.from(declared) : null);
    _resetSyncState();
    recordSync!.seedResource(widget.bootstrap.dataDir);
    syncKeysFile.writeAsStringSync(jsonEncode(boot['keys']), flush: true);
    if (declared is Map) {
      syncColumnsFile.writeAsStringSync(
          jsonEncode({'schema': boot['schema'], 'columns': declared}),
          flush: true);
    } else if (syncColumnsFile.existsSync()) {
      syncColumnsFile.deleteSync();
    }
    final empty = !stateFile.existsSync() &&
        db
                .select(
                    'SELECT (SELECT count(*) FROM tutoring_classes)+(SELECT count(*) FROM semesters)+(SELECT count(*) FROM custom_tasks) n')
                .first['n'] ==
            0;
    markStartup('sync_install');
    // 云端旧快照可能带孤儿行。同步写入会在事务结束时检查外键，必须先关掉外键，
    // 再净化，最后恢复正式连接的外键。
    final foreignKeys =
        db.select('PRAGMA foreign_keys').first.values.first as int;
    db.execute('PRAGMA foreign_keys=OFF');
    late final Map<String, dynamic> cleanup;
    try {
      recordSync!.reconcileBootstrap(boot,
          localClean: clean || (empty && boot['pack'] != null));
      markStartup('reconcile');
      recordSync!.materializeResource(widget.bootstrap.dataDir);
      cleanup = DataIntegrityCleaner.clean(db);
    } finally {
      db.execute('PRAGMA foreign_keys=$foreignKeys');
    }
    if (DataIntegrityCleaner.changed(cleanup)) {
      pendingCleanup = DataIntegrityCleaner.combine(pendingCleanup, cleanup);
    }
    adoptRemote = false;
    revision = boot['revision'] as int;
    savedDigest = digest(export());
    saveState();
    WorkspaceChanges.forDatabase(db).applied(recordSync!.keys.keys);
    markStartup('cleanup_digest');
  }

  bool sameData(Map<String, dynamic> a, Map<String, dynamic> b) =>
      content(a) == content(b);

  String content(Map<String, dynamic> pack) {
    dynamic canonical(dynamic value) {
      if (value is Map) {
        final keys = value.keys.map((k) => k.toString()).toList()..sort();
        return {for (final key in keys) key: canonical(value[key])};
      }
      if (value is List) return value.map(canonical).toList();
      return value;
    }

    String encodeContent(Map<String, dynamic> pack) {
      final tables = Map<String, dynamic>.from(pack['tables'] as Map? ?? {});
      for (final key in tables.keys.toList()) {
        if (tables[key] is List) {
          tables[key] = (tables[key] as List)
              .map((r) => jsonEncode(canonical(r)))
              .toList()
            ..sort();
        }
      }
      return jsonEncode(
          canonical({'tables': tables, 'files': pack['files'] ?? {}}));
    }

    return encodeContent(pack);
  }

  void viewCache() {
    if (!hasCache || authRequired || starting || recovering) return;
    membership.syncReadOnly = true;
    widget.bootstrap.database.execute('PRAGMA query_only=ON');
    WorkspaceChanges.forDatabase(widget.bootstrap.database)
        .accessChanged(false);
    setState(() {
      ready = true;
      blocked = true;
    });
  }

  Future<String> backupCache({bool portableRequired = true}) async {
    final directory = Directory(p.join(widget.bootstrap.dataDir, 'recovery',
        DateTime.now().microsecondsSinceEpoch.toString()))
      ..createSync(recursive: true);
    final db = widget.bootstrap.database;
    final readOnly = db.select('PRAGMA query_only').first.values.first;
    db.execute('PRAGMA query_only=OFF');
    try {
      db.execute('VACUUM INTO ?', [p.join(directory.path, 'data.db')]);
      if (stateFile.existsSync()) {
        stateFile.copySync(p.join(directory.path, 'cloud-state.json'));
      }
      // Keep a portable backup as well as the untouched SQLite snapshot.
      try {
        packService.exportToPath(
            p.join(directory.path, '资料备份.ttmpack'),
            const DataPackExportOptions(
                includeNotifications: true, includeSkinFiles: false));
      } catch (e) {
        if (portableRequired) rethrow;
        File(p.join(directory.path, 'backup-note.txt')).writeAsStringSync(
            '完整 SQLite 数据库已备份；数据包导出失败：${userErrorMessage(e)}',
            flush: true);
      }
    } finally {
      db.execute('PRAGMA query_only=$readOnly');
    }
    return directory.path;
  }

  Future<void> saveRecoveryBackup() async {
    if (recovering || starting || busy) return;
    setState(() => recovering = true);
    try {
      final path = await backupCache();
      if (mounted) setState(() => status = '本机资料已备份：$path');
    } catch (e) {
      if (mounted) setState(() => status = '备份失败，原资料保留：${userErrorMessage(e)}');
    } finally {
      if (mounted) setState(() => recovering = false);
    }
  }

  void _setSyncCapture(Database db, bool enabled) {
    if (db
        .select(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_meta'")
        .isEmpty) {
      return;
    }
    db.execute('UPDATE sync_meta SET capture=? WHERE id=1', [enabled ? 1 : 0]);
  }

  bool _recoverRejectedPush(RecordSyncStore store, String operationId) {
    final db = widget.bootstrap.database;
    final queryOnly = db.select('PRAGMA query_only').first.values.first;
    db.execute('PRAGMA query_only=OFF');
    try {
      return store.recoverRejectedOperation(operationId);
    } finally {
      db.execute('PRAGMA query_only=$queryOnly');
    }
  }

  String? _institutionReadOnlyExplanation() {
    final db = widget.bootstrap.database;
    if (db.select('PRAGMA query_only').first.values.first != 1) return null;
    final now = membership.serverTime + membership.verifiedElapsedMilliseconds;
    final expired = membership.known &&
        membership.expiresAt != null &&
        now >= membership.expiresAt!;
    final missing = membership.known && membership.expiresAt == null;
    return institutionRulesReadOnlyMessage(
      updateDownload: membership.updateReadOnly,
      authRequired: authRequired,
      syncBlocked: blocked ||
          membership.syncReadOnly ||
          connectionOffline ||
          starting,
      syncDetail: status,
      suspended: membership.suspended,
      membershipKnown: membership.known,
      membershipDenied: membership.denied,
      membershipExpired: expired,
      membershipMissing: missing,
      offlineGraceExpired: membership.offlineWriteExpired,
    );
  }

  Future<void> useCloudCopy() async {
    if (recovering || starting || busy || authRequired) return;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('备份本机并使用云端资料'),
                content: const Text(
                    '先保留本机完整数据库和数据包，再用最新云端资料恢复当前工作台。本机未上传的修改不会合并到云端，可稍后从备份数据包导入。'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('备份并恢复'))
                ]));
    if (confirmed != true || !mounted) return;
    setState(() => recovering = true);
    final db = widget.bootstrap.database;
    String? backupPath;
    var imported = false;
    try {
      final before = await widget.client.request('GET', '/v1/snapshot');
      if (before['pack'] == null) throw CloudFailure('云端没有资料，已保留本机资料');
      final revisionBefore = before['revision'];
      backupPath = await backupCache();
      final remote = await widget.client.request('GET', '/v1/snapshot');
      if (remote['pack'] == null) throw CloudFailure('云端没有资料，已保留本机资料');
      if (remote['revision'] != revisionBefore) {
        throw CloudFailure('备份期间云端资料已变化，已保留本机资料。请重新选择恢复。');
      }
      db.execute('PRAGMA query_only=OFF');
      _setSyncCapture(db, false);
      restore(remote);
      imported = true;
      adoptRemote = true;
      saveState();
      (recordSync ?? RecordSyncStore(db)).discardUnsyncedLocalChanges();
      final boot = await widget.client.request('POST', '/v2/sync/bootstrap', {
        'revision': remote['revision'],
        'baseRevision': remote['revision'],
      });
      if (!mounted) return;
      db.execute('PRAGMA query_only=OFF');
      final declared = boot['columns'];
      recordSync = RecordSyncStore(db)
        ..install(Map<String, dynamic>.from(boot['keys'] as Map),
            serverColumns:
                declared is Map ? Map<String, dynamic>.from(declared) : null);
      recordSync!.seedResource(widget.bootstrap.dataDir);
      syncKeysFile.writeAsStringSync(jsonEncode(boot['keys']), flush: true);
      if (declared is Map) {
        syncColumnsFile.writeAsStringSync(
            jsonEncode({'schema': boot['schema'], 'columns': declared}),
            flush: true);
      } else if (syncColumnsFile.existsSync()) {
        syncColumnsFile.deleteSync();
      }
      recordSync!.reconcileBootstrap(boot, localClean: true);
      recordSync!.materializeResource(widget.bootstrap.dataDir);
      adoptRemote = false;
      revision = boot['revision'] as int;
      pendingCleanup = <String, dynamic>{};
      savedDigest = digest(export());
      saveState();
      migrationMessage = '恢复前的本机资料已备份：$backupPath';
      workspaceEpoch++;
      blocked = false;
      connectionOffline = false;
      authRequired = false;
      status = '';
    } catch (e) {
      final queryOnly = db.select('PRAGMA query_only').first.values.first;
      db.execute('PRAGMA query_only=OFF');
      try {
        _setSyncCapture(db, true);
        if (imported) {
          adoptRemote = true;
          try {
            saveState();
          } catch (_) {}
        }
      } finally {
        db.execute('PRAGMA query_only=$queryOnly');
      }
      if (mounted) {
        final backupNote = backupPath == null ? '' : '备份保留在 $backupPath。';
        final detail = userErrorMessage(e);
        setState(() {
          status = !imported
              ? (backupPath == null
                  ? '备份失败，原资料保留：$detail'
                  : '恢复未完成，本机资料未改动。$backupNote$detail')
              : '云端资料已写入本机，但同步基准尚未建立。$backupNote请重新连接。恢复前未上传的修改不会再提交。$detail';
          blocked = true;
        });
      }
    } finally {
      db.execute('PRAGMA query_only=ON');
      if (mounted) setState(() => recovering = false);
    }
    if (!blocked && mounted) await start();
  }

  Future<void> promptEmailBinding() async {
    if (diagnosticCopy != null) return;
    try {
      final profile = await widget.client.request('GET', '/v1/profile');
      if (!mounted ||
          diagnosticCopy != null ||
          !ready ||
          (profile['email'] as String? ?? '').isNotEmpty) {
        return;
      }
      await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                title: const Text('绑定邮箱'),
                content: SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                        child: CloudProfilePanel(
                      client: widget.client,
                      initial: profile,
                      emailOnly: true,
                      onSaved: (value) {
                        if ((value['email'] as String? ?? '').isNotEmpty) {
                          Navigator.pop(dialogContext);
                        }
                      },
                    ))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('稍后在设置中绑定'))
                ],
              ));
    } catch (_) {/* Binding is optional and never blocks a successful login. */}
  }

  String? migrationMessage;
  bool preferLegacySettings = false;
  Future<void> migrateLegacy() async {
    if (widget.legacyPaths == null) return;
    final migration = LegacyCloudMigration(
        widget.legacyPaths!,
        Directory(p.join(widget.bootstrap.dataDir,
            'legacy-migration-${DateTime.now().microsecondsSinceEpoch}')),
        widget.migrationSource ?? createDefaultMigrationSource());
    try {
      final original = await migration.prepare();
      if (original == null) {
        migrationMessage = migration.cleanupMessage;
        return;
      }
      if (!membership.entitled) {
        migrationMessage = '原单机资料已发现，请开通会员后重新登录完成上传';
        return;
      }
      // First merge in an isolated database. A failed upload never changes this account cache.
      final current = export();
      final candidate = File(p.join(migration.workDir.path, 'current.json'))
        ..writeAsStringSync(jsonEncode(current));
      final sourceDb = await DatabaseBootstrap(
              paths: AccountPaths(
                  Directory(p.join(migration.workDir.path, 'merged'))),
              migrationSource:
                  widget.migrationSource ?? createDefaultMigrationSource())
          .run();
      if (sourceDb is! Ok<BootstrapSuccess>) throw StateError('迁移合并失败');
      late Map<String, dynamic> pack;
      try {
        final service = DataPackService(sourceDb.value.database,
            dataDir: sourceDb.value.dataDir);
        candidate.writeAsStringSync(
            jsonEncode(preferLegacySettings ? original : current));
        final firstImport = service.importFromPath(candidate.path);
        candidate.writeAsStringSync(
            jsonEncode(preferLegacySettings ? current : original));
        final secondImport =
            service.importFromPath(candidate.path, mode: 'merge-keep');
        service.exportToPath(
            candidate.path,
            const DataPackExportOptions(
                includeNotifications: true, includeSkinFiles: false),
            cleanupReport: DataIntegrityCleaner.combine(
                firstImport.cleanup, secondImport.cleanup));
        pack = jsonDecode(candidate.readAsStringSync()) as Map<String, dynamic>;
      } finally {
        sourceDb.value.database.dispose();
      }
      late Map<String, dynamic> receipt;
      final uploadedOriginal = jsonEncode(serverSchema.trimPack(original));
      try {
        receipt = await widget.client.request('POST', '/v1/legacy-migration', {
          'source': migration.source,
          'revision': revision,
          'pack': serverSchema.trimPack(pack),
          'originalJson': uploadedOriginal
        });
      } on CloudFailure catch (error) {
        if (error.status == 409 && error.message.startsWith('此账号已完成首次单机迁移，')) {
          migrationMessage = '此账号已完成单机迁移，已进入云端工作台。本机旧资料已保留；如需补充资料，请在设置中导入数据包。';
        } else {
          migrationMessage = '旧资料迁移未完成：${userErrorMessage(error)}';
        }
        return;
      }
      final originalDigest =
          sha256.convert(utf8.encode(uploadedOriginal)).toString();
      if (receipt['source'] != migration.source ||
          (receipt['alreadyMigrated'] != true &&
              receipt['originalDigest'] != originalDigest)) {
        throw StateError('服务器迁移回执校验失败，已保留原资料');
      }
      restore(receipt);
      migrationMessage = migration.cleanup();
      final cleanup = Map<String, dynamic>.from(
          (receipt['pack'] as Map?)?['cleanup'] as Map? ?? {});
      if (DataIntegrityCleaner.changed(cleanup)) {
        migrationMessage =
            '$migrationMessage；${DataIntegrityCleaner.summary(cleanup)}';
      }
    } catch (e) {
      migrationMessage = '旧资料迁移未完成：${userErrorMessage(e)}';
    } finally {
      migration.dispose();
    }
  }

  void restore(Map<String, dynamic> remote) {
    final pack = remote['pack'];
    if (pack == null) throw CloudFailure('云端资料缺失，请联系管理员');
    staging.writeAsStringSync(jsonEncode(pack), flush: true);
    final queryOnly = widget.bootstrap.database
        .select('PRAGMA query_only')
        .first
        .values
        .first;
    widget.bootstrap.database.execute('PRAGMA query_only=OFF');
    late DataPackImportResult imported;
    try {
      imported = packService.importFromPath(staging.path);
    } finally {
      widget.bootstrap.database.execute('PRAGMA query_only=$queryOnly');
    }
    if (ready) workspaceEpoch++;
    pendingCleanup = imported.cleanup;
    revision = remote['revision'] as int;
    savedDigest =
        DataIntegrityCleaner.changed(pendingCleanup) ? null : digest(export());
    saveState();
  }

  Future<void> _offerSnapshotReplace() async {
    if (!mounted || widget.client.token == null || widget.client.userId == null) {
      return;
    }
    final dir = Directory(widget.bootstrap.dataDir);
    if (LocalSnapshotReplace.accepted(dir)) return;
    if (_replaceDialogOpen) return;
    _replaceDialogOpen = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => AlertDialog(
          title: const Text('改用云端资料'),
          content: const Text(
              '这次更新会用服务器上的资料替换本机。尚未上传的修改不会上传，也不会另存备份。请完全退出并重新打开后才会替换；下载或核对失败时，当前本机库保持原样。关闭此提示后仍只能查看，不能写入或上传。'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('改用云端资料'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final response = await widget.client.request('GET', '/v1/snapshot');
      await LocalSnapshotReplace.stageFromSnapshot(
        dataDir: dir,
        accountId: widget.client.userId!,
        response: response,
        scripts: await createDefaultMigrationSource().loadAll(),
      );
      snapshotReplacePending = true;
      if (!mounted) return;
      setState(() {
        blocked = true;
        status =
            '云端资料已核对。请完全退出并重新打开软件。重新打开后本机会改成服务器上的资料，尚未上传的修改不会保留。';
      });
    } catch (error) {
      snapshotReplacePending = false;
      if (mounted) {
        setState(() {
          status = '本机资料没有被替换：${userErrorMessage(error)}';
        });
      }
    } finally {
      _replaceDialogOpen = false;
    }
  }

  Future<void> upload({bool force = false, bool duringStartup = false}) async {
    if (connectionOffline) {
      if (force) await start();
      return;
    }
    if (recordSync?.generation != null) {
      // Force-save uses record sync directly. Re-entering start() here would
      // treat push gates (e.g. 426) as a full startup failure and block edits.
      await syncRecords(force: force);
    } else if (!starting && !busy) {
      await start();
    }
  }

  bool get editorActive {
    final focused = FocusManager.instance.primaryFocus?.context?.widget;
    return WorkspaceChanges.forDatabase(widget.bootstrap.database)
                .activeEditors >
            0 ||
        focused is EditableText ||
        ModalRoute.of(context)?.isCurrent == false;
  }

  Future<void> _refreshPayroll(Database db) async {
    final store = recordSync;
    if (store == null || widget.client.token == null) return;
    widget.client.deviceId = store.writerId;
    try {
      final status = await widget.client.request('POST', '/v2/payroll/device', {'deviceId': store.writerId});
      final primary = status['primary'] == true;
      final restore = db.select('PRAGMA query_only').first.values.first;
      db.execute('PRAGMA query_only=OFF');
      try {
        store.setPayrollPrimary(primary);
      } finally {
        db.execute('PRAGMA query_only=$restore');
      }
      if (primary) ClientPayroll.schedule(db);
      if (mounted) setState(() {});
    } on CloudFailure catch (error) {
      if (error.status != 404) return;
      final restore = db.select('PRAGMA query_only').first.values.first;
      db.execute('PRAGMA query_only=OFF');
      try {
        store.setPayrollPrimary(true);
      } finally {
        db.execute('PRAGMA query_only=$restore');
      }
      ClientPayroll.schedule(db);
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> switchPayrollDevice() async {
    final store = recordSync;
    if (store == null) return;
    try {
      await syncRecords(force: true, ignoreEditors: true, pullFirst: true);
      if (!mounted || recordSync == null) return;
      widget.client.deviceId = recordSync!.writerId;
      final status = await widget.client.request('POST', '/v2/payroll/device/switch', {
        'deviceId': recordSync!.writerId,
        'cursor': recordSync!.cursor,
      });
      recordSync!.setPayrollPrimary(status['primary'] == true);
      ClientPayroll.schedule(widget.bootstrap.database);
      if (mounted) {
        setState(() => statusText('已切换为计薪主设备'));
      }
    } catch (error) {
      if (mounted) setState(() => statusText(userErrorMessage(error)));
    }
  }

  void statusText(String value) => status = value;

  String _newOperationId() {
    final random = Random.secure();
    return List.generate(
            16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<void> syncRecords(
      {bool force = false,
      bool ignoreEditors = false,
      bool pullFirst = false,
      bool holdReadOnly = false}) async {
    final store = recordSync;
    if (store != null) widget.client.deviceId = store.writerId;
    if (store == null ||
        busy ||
        starting ||
        snapshotReplacePending ||
        !LocalSnapshotReplace.accepted(Directory(widget.bootstrap.dataDir)) ||
        importing ||
        resolvingConflicts ||
        !mounted ||
        authRequired ||
        blocked) return;
    if (!force && DateTime.now().isBefore(retryAt)) return;
    busy = true;
    var surfaceChanged = false;
    final db = widget.bootstrap.database;
    final beforeConflicts = store.conflicts.length;
    final restoreQueryOnly = holdReadOnly || !membership.canWrite ? 1 : 0;
    final mayPush = holdReadOnly
        ? (membership.entitled &&
            !membership.offline &&
            !membership.updateReadOnly)
        : membership.canWrite;
    Future<void> pullChanges() async {
      if (!(ignoreEditors || !editorActive)) return;
      if (!(force || DateTime.now().difference(lastPull).inSeconds >= 30)) {
        return;
      }
      var more = true;
      while (more && mounted && (ignoreEditors || !editorActive)) {
        final response = await widget.client.request('POST', '/v2/sync/pull',
            {'generation': store.generation, 'cursor': store.cursor});
        if (!mounted || (!ignoreEditors && editorActive)) break;
        final changed = <String>{};
        db.execute('PRAGMA query_only=OFF');
        try {
          store.atomic(() {
            for (final raw in response['changes'] as List) {
              final change = Map<String, dynamic>.from(raw as Map);
              store.accept({...change, 'generation': response['generation']},
                  pull: true);
              for (final row in change['records'] as List) {
                changed.add(row['table'] as String);
              }
            }
          });
        } finally {
          db.execute('PRAGMA query_only=$restoreQueryOnly');
        }
        WorkspaceChanges.forDatabase(db).applied(changed);
        if (changed.isNotEmpty) surfaceChanged = true;
        if (store.payrollPrimary &&
            (changed.contains('tutoring_sessions') || changed.contains('salary_institutions'))) {
          ClientPayroll.schedule(db);
        }
        store.materializeResource(widget.bootstrap.dataDir);
        diagnostics.event('sync.applied', count: changed.length);
        more = response['hasMore'] == true;
      }
      lastPull = DateTime.now();
    }

    try {
      if (pullFirst) await pullChanges();
      if (mayPush) {
        for (var attempt = 0; attempt < 3; attempt++) {
          var operation = store.prepare();
          if (operation == null &&
              DataIntegrityCleaner.changed(pendingCleanup)) {
            _cleanupOperationId ??= _newOperationId();
            operation = {
              'generation': store.generation,
              'operationId': _cleanupOperationId,
              'records': <Object?>[],
            };
          }
          if (operation == null) break;
          if (DataIntegrityCleaner.changed(pendingCleanup)) {
            operation['cleanup'] = Map<String, dynamic>.from(pendingCleanup);
          }
          diagnostics.event('sync.dispatch',
              operation: operation['operationId'] as String,
              count: (operation['records'] as List).length);
          final Map<String, dynamic> receipt;
          try {
            receipt = await widget.client
                .request('POST', '/v2/sync/push', operation);
          } on CloudFailure catch (e) {
            if (e.status == 409 && _isLessonReject(e)) {
              _recoverRejectedPush(
                  store, operation['operationId'] as String);
              if (mounted) {
                setState(() => status = e.message);
              } else {
                status = e.message;
              }
              break;
            }
            if (e.status == 422 &&
                attempt < 2 &&
                _recoverRejectedPush(
                    store, operation['operationId'] as String)) {
              continue;
            }
            rethrow;
          }
          if (!mounted) return;
          db.execute('PRAGMA query_only=OFF');
          try {
            store.accept({...receipt, 'operationId': operation['operationId']});
          } finally {
            db.execute('PRAGMA query_only=$restoreQueryOnly');
          }
          surfaceChanged = true;
          if (receipt['conflicts'] == null) {
            if (receipt['revision'] is int) {
              revision = receipt['revision'] as int;
            }
            pendingCleanup = <String, dynamic>{};
            _cleanupOperationId = null;
            if (store.pendingCount == 0) savedDigest = digest(export());
            saveState();
          }
          diagnostics.event(
              receipt['conflicts'] == null ? 'sync.ack' : 'sync.conflict',
              operation: operation['operationId'] as String);
          break;
        }
      }
      if (!pullFirst) await pullChanges();
      failures = 0;
      retryAt = DateTime.fromMillisecondsSinceEpoch(0);
      if (membership.offline) unawaited(membership.refresh());
      if (status.isNotEmpty && mounted) setState(() => status = '');
    } catch (e) {
      final transient = _isTransientCloudFailure(e);
      if (e is CloudFailure && e.status == 401) {
        authRequired = true;
        membership.rejectWrite();
      } else if (e is CloudFailure && e.status == 403) {
        membership.rejectWrite();
        unawaited(membership.refresh());
      }
      final keepEditing = transient && membership.canWrite;
      if (transient && !keepEditing) {
        connectionOffline = true;
        blocked = true;
        membership.syncReadOnly = true;
        db.execute('PRAGMA query_only=ON');
        WorkspaceChanges.forDatabase(db).accessChanged(false);
        scheduleReconnect();
      }
      failures = (failures + 1).clamp(1, 6);
      diagnostics.event('sync.failure',
          status: e is CloudFailure ? e.status : 0);
      retryAt =
          DateTime.now().add(Duration(seconds: (1 << failures).clamp(2, 60)));
      surfaceChanged = true;
      if (keepEditing) {
        if (status.isNotEmpty && mounted) setState(() => status = '');
      } else if (mounted && status != '尚未保存到云端：${userErrorMessage(e)}') {
        setState(() => status = '尚未保存到云端：${userErrorMessage(e)}');
      }
    } finally {
      busy = false;
      if (store.conflicts.length != beforeConflicts) surfaceChanged = true;
      if (mounted && surfaceChanged) {
        connectionChanged.value++;
        setState(() {});
      }
    }
  }

  // ------------------------------------------------------------ 规则框架迁移助手（任务 11）

  RuleMigrationNeed? migrationNeed;
  bool migrationAutoOpened = false;
  bool migrationOpen = false;
  late final migrationLocal = RuleMigrationLocalStore(widget.bootstrap.dataDir);

  Future<void> refreshFromServer() async {
    while (mounted && (busy || starting)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    failures = 0;
    retryAt = DateTime.fromMillisecondsSinceEpoch(0);
    await syncRecords(force: true, ignoreEditors: true, pullFirst: true);
  }

  Future<void> migrationSyncNow() async {
    while (mounted && (busy || starting)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    failures = 0;
    retryAt = DateTime.fromMillisecondsSinceEpoch(0);
    await syncRecords(force: true, ignoreEditors: true);
    final store = recordSync;
    if (store == null || store.generation == null) throw StateError('尚未建立云端同步');
    if (store.conflicts.isNotEmpty) throw StateError('本机与云端有同步冲突，请先处理冲突后再切换');
    if (store.pendingCount > 0 || failures > 0)
      throw StateError(status.isEmpty ? '本机修改尚未全部上传，请稍后重试' : status);
  }

  Future<void> applyMigrationReceipt(Map<String, dynamic> receipt) async {
    final db = widget.bootstrap.database;
    final store = recordSync ?? (throw StateError('尚未建立云端同步'));
    db.execute('PRAGMA query_only=OFF');
    try {
      store.accept({
        'generation': receipt['generation'],
        'operationId': receipt['operationId'],
        'records': receipt['records'],
      });
    } finally {
      db.execute('PRAGMA query_only=${membership.canWrite ? 0 : 1}');
    }
    WorkspaceChanges.forDatabase(db).applied({
      for (final r in receipt['records'] as List) (r as Map)['table'] as String,
    });
    if (mounted) setState(() => workspaceEpoch++);
  }

  Future<String> ensureOfficialRule(String id, String version) async {
    final cache = officialRuleCache is OfficialRulePackCache
        ? officialRuleCache as OfficialRulePackCache
        : OfficialRulePackCache(
            OfficialRulePackCache.under(widget.bootstrap.dataDir));
    final sync = OfficialRuleSync(
        widget.bootstrap.database, cache, OfficialCatalogClient(widget.client));
    return (await sync.ensure(id, version)).content;
  }

  /// 已发出、尚未应用回执的切换：按同一操作重试，服务器返回同一回执，不重复记账。
  Future<void> resumeMigrationCommit(RuleMigrationApi api) async {
    final body = migrationLocal.pendingCommit;
    if (body == null || recordSync?.generation == null) return;
    try {
      final receipt = await api.commit(body);
      await applyMigrationReceipt(receipt);
      migrationLocal.pendingCommit = null;
      migrationLocal.session = null;
      diagnostics.event('migration.resumed',
          operation: body['operationId'] as String?);
    } on CloudFailure catch (e) {
      // 操作已放弃、过期或资料已变化：本机真实资料没有改动，丢弃待续传内容，重新运行迁移助手即可。
      if (e.status == 404 || e.status == 409)
        migrationLocal.pendingCommit = null;
    }
  }

  Future<void> checkMigration({bool open = true}) async {
    if (diagnosticCopy != null) return;
    while (mounted && starting) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted ||
        !ready ||
        blocked ||
        authRequired ||
        recordSync?.generation == null ||
        migrationOpen) return;
    final api = RuleMigrationApi(widget.client);
    try {
      await migrationLocal.flushReports(api);
      await resumeMigrationCommit(api);
      final need = await RuleMigrationNeed.evaluate(
          db: widget.bootstrap.database,
          declaredColumns: syncColumnsFile,
          api: api);
      if (!mounted) return;
      // 兼容期结束后旧算法机构只能查看、不能记课（D24）；以服务器的迁移状态为准。
      final ended = need.compatibilityEnded;
      legacyCompatibilityEnded = () => ended;
      setState(() => migrationNeed = need);
      if (open &&
          diagnosticCopy == null &&
          need.needed &&
          !migrationAutoOpened) {
        migrationAutoOpened = true;
      }
    } catch (e) {
      diagnostics.event('migration.check_failed');
    }
  }

  Future<void> openMigration() async {
    final need = migrationNeed;
    if (need == null || !need.supported || migrationOpen || !mounted) return;
    migrationOpen = true;
    try {
      await showRuleMigrationWizard(context, _migrationHost(need));
    } finally {
      migrationOpen = false;
    }
    if (mounted) await checkMigration(open: false);
  }

  RuleMigrationHost _migrationHost(RuleMigrationNeed need) => RuleMigrationHost(
        db: widget.bootstrap.database,
        dataDir: widget.bootstrap.dataDir,
        api: RuleMigrationApi(widget.client),
        store: () => recordSync,
        need: need,
        canWrite: () => membership.canWrite,
        syncNow: migrationSyncNow,
        backupLocal: () => backupCache(portableRequired: false),
        applyReceipt: applyMigrationReceipt,
        ensureOfficial: ensureOfficialRule,
        device: Platform.localHostname,
      );

  /// 旧机构退出后不再提供回退到旧算法。
  Future<void> openRollback() async {
    throw StateError('旧机构已退出，不能回退到旧算法');
    final need = migrationNeed;
    if (need == null || !need.rollbackAvailable || migrationOpen || !mounted)
      return;
    migrationOpen = true;
    try {
      await showRuleRollbackWizard(context, _migrationHost(need));
    } finally {
      migrationOpen = false;
    }
    if (mounted) await checkMigration(open: false);
  }

  /// 旧算法兼容期结束前 30 天起的软件内提醒（D19）；只对仍有旧算法机构的账号显示。
  String? get compatibilityReminder {
    final need = migrationNeed;
    if (need == null || !need.compatibilityReminding) return null;
    final legacy = widget.bootstrap.database.select(
        "SELECT 1 FROM salary_institutions WHERE calc_mode = 'legacy' AND user_visible = 1 LIMIT 1");
    if (legacy.isEmpty) return null;
    final today = DateTime.now();
    final days = DateTime.tryParse(need.compatibilityEndsOn ?? '')
        ?.difference(DateTime(today.year, today.month, today.day))
        .inDays;
    return '仍有旧算法机构。请用「旧机构退出」先预览并选择目标规则机构；未确定奖励处理前不能删除来源机构。';
  }

  Widget? get migrationPanel {
    return Card(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(
          title: const Text('旧机构退出'),
          subtitle: const Text('把仍为旧算法的机构迁出：先预览和备份，再冻结历史金额、转移未记课程。未确定奖励会阻止删除。'),
          trailing: OutlinedButton(
              onPressed: migrationOpen || !ready || blocked
                  ? null
                  : () => showLegacyInstitutionExitWizard(
                        context,
                        db: widget.bootstrap.database,
                        dataDir: widget.bootstrap.dataDir,
                        writable: !(blocked),
                      ),
              child: const Text('打开退出助手')),
        ),
    ]));
  }

  Future<void> openConflicts() async {
    if (recordSync == null || busy || resolvingConflicts) return;
    resolvingConflicts = true;
    WorkspaceChanges.forDatabase(widget.bootstrap.database).openHome();
    try {
      await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => SyncConflictGuide(
              store: recordSync!, canWrite: () => membership.canWrite));
    } finally {
      resolvingConflicts = false;
      if (mounted) {
        setState(() {});
        WorkspaceChanges.forDatabase(widget.bootstrap.database)
            .applied(recordSync!.keys.keys);
        if (recordSync!.conflicts.isEmpty && blocked) {
          unawaited(start());
        } else {
          unawaited(upload(force: true));
        }
      }
    }
  }

  Future<DataPackImportResult> importDataPack(String path, String mode) async {
    if (recordSync?.generation != null) {
      if (busy ||
          importing ||
          !membership.canWrite ||
          recordSync!.conflicts.isNotEmpty) {
        throw CloudFailure('请先完成当前操作或处理冲突后再导入，原资料已保留');
      }
      setState(() => importing = true);
      try {
        await backupCache(portableRequired: false);
        final candidate =
            await CloudDataPackTransfer(packService, widget.client)
                .importFromPath(path,
                    revision: revision, mode: mode, prepareOnly: true);
        if (!mounted) throw CloudFailure('账号已切换，已取消导入');
        recordSync!.stageTables(
            Map<String, dynamic>.from(candidate.remote['pack'] as Map));
        WorkspaceChanges.forDatabase(widget.bootstrap.database)
            .applied(recordSync!.keys.keys);
        return candidate.result;
      } finally {
        importing = false;
        if (mounted) {
          setState(() {});
          // 覆盖导入框架之前的旧数据包后（D45），用迁移助手的同一套转换把它转成新框架资料。
          unawaited(upload(force: true).then((_) {
            migrationAutoOpened = false;
            return checkMigration();
          }));
        }
      }
    }
    if (busy || importing || blocked || !membership.canWrite) {
      throw CloudFailure('请先完成云端同步并确认账号可写，再导入资料');
    }
    await upload();
    if (blocked || busy || digest(export()) != savedDigest) {
      throw CloudFailure('当前资料尚未保存到云端，已取消导入并保留原资料');
    }
    setState(() => importing = true);
    try {
      final imported = await CloudDataPackTransfer(packService, widget.client,
              server: serverSchema)
          .importFromPath(path, revision: revision, mode: mode);
      final queryOnly = widget.bootstrap.database
          .select('PRAGMA query_only')
          .first
          .values
          .first;
      widget.bootstrap.database.execute('PRAGMA query_only = OFF');
      try {
        restore(imported.remote);
      } finally {
        widget.bootstrap.database.execute('PRAGMA query_only = $queryOnly');
      }
      if (mounted) {
        final cleanup = Map<String, dynamic>.from(
            (imported.remote['pack'] as Map?)?['cleanup'] as Map? ??
                imported.result.cleanup);
        final message =
            '资料已导入并保存至云端${DataIntegrityCleaner.changed(cleanup) ? '；${DataIntegrityCleaner.summary(cleanup)}' : ''}';
        setState(() {
          workspaceEpoch++;
          status = message;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ScaffoldMessenger.maybeOf(context)
                ?.showSnackBar(SnackBar(content: Text(message)));
          }
        });
      }
      return imported.result;
    } finally {
      if (mounted) setState(() => importing = false);
    }
  }

  Future<void> exportDataPack(String reason) async {
    if (importing) throw CloudFailure('正在导入资料，请稍后再导出');
    await ClientPayroll.ensureCurrentLedger(widget.bootstrap.database);
    final path = await FilePicker.saveFile(
        dialogTitle: '导出数据包',
        fileName: '时间工作台-数据包-${DateTime.now().millisecondsSinceEpoch}.ttmpack',
        type: FileType.custom,
        allowedExtensions: ['ttmpack', 'json']);
    if (path == null) throw CloudFailure('已取消导出');
    packService.exportToPath(
        path,
        const DataPackExportOptions(
            includeNotifications: true, includeSkinFiles: false));
  }

  Future<void> signOut() async {
    if (busy || importing || starting || recovering) return;
    timer?.cancel();
    if (ready) await upload();
    if (!mounted) return;
    var pending = true;
    try {
      pending = digest(export()) != savedDigest;
    } catch (_) {
      // A broken export must not make logout impossible.
    }
    if (pending) {
      final leave = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: const Text('本机还有未上传的资料'),
                content: const Text('资料保留在本机账号目录。退出后其他设备看不到这些修改，是否仍要退出？'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('继续使用')),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('仍要退出'))
                ],
              ));
      if (leave != true) {
        timer = Timer.periodic(const Duration(seconds: 15), (_) => upload());
        return;
      }
    }
    try {
      await widget.client
          .request('POST', '/v1/logout')
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
    if (mounted) widget.logout();
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    membership.onVerified = null;
    final copy = diagnosticCopy;
    if (copy != null) scheduleMicrotask(copy.close);
    widget.client.supportToken = null;
    reconnectTimer?.cancel();
    membership.removeListener(memberChanged);
    diagnostics.event('workspace.close');
    diagnostics.close();
    RulesInstitutionService.readOnlyExplanation = null;
    membership.dispose();
    updates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    RulesInstitutionService.readOnlyExplanation = _institutionReadOnlyExplanation;
    final copy = diagnosticCopy;
    if (copy != null)
      return SupportDiagnosticWorkspace(
          copy: copy,
          onExit: () => leaveDiagnostic(),
          onRefresh: () => leaveDiagnostic(refresh: true));
    return Stack(children: [
      Positioned.fill(
          child: Column(children: [
        if (ready && (connectionOffline || starting))
          Material(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(children: [
                    Expanded(
                        child: Text(starting
                            ? '正在连接并同步，当前仅可查看。'
                            : '当前离线只读，显示本机资料。后台会自动重新连接。')),
                    TextButton(
                        onPressed: reconnectWithProgress,
                        child: const Text('查看连接'))
                  ]))),
        if (ready && blocked && !connectionOffline)
          MaterialBanner(
              content: SelectableText('同步已暂停，当前仅可查看。$status'),
              actions: recoveryActions()),
        if (ready && migrationMessage != null)
          MaterialBanner(content: Text(migrationMessage!), actions: [
            TextButton(
                onPressed: () => setState(() => migrationMessage = null),
                child: const Text('知道了'))
          ]),
        if (ready &&
            !blocked &&
            !migrationOpen &&
            (migrationNeed?.needed ?? false))
          MaterialBanner(
              content: const Text('仍有旧算法机构。请先预览并选择目标规则机构，再冻结历史金额、转移未记课程。'),
              actions: [
                TextButton(
                    onPressed: () => showLegacyInstitutionExitWizard(
                          context,
                          db: widget.bootstrap.database,
                          dataDir: widget.bootstrap.dataDir,
                          writable: !(blocked),
                        ),
                    child: const Text('打开退出助手'))
              ])
        else if (ready &&
            !blocked &&
            !migrationOpen &&
            compatibilityReminder != null)
          MaterialBanner(content: Text(compatibilityReminder!), actions: [
            TextButton(
                onPressed: () => showLegacyInstitutionExitWizard(
                      context,
                      db: widget.bootstrap.database,
                      dataDir: widget.bootstrap.dataDir,
                      writable: !(blocked),
                    ),
                child: const Text('打开退出助手'))
          ]),
        if (ready && !starting && !blocked && membership.showNetworkNotice)
          Material(
              color: const Color(0xFFFFF4DB),
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(children: [
                    Expanded(child: Text(membership.networkNotice)),
                    TextButton(
                        onPressed: membership.refreshing
                            ? null
                            : membership.refreshManually,
                        child: Text(
                            membership.refreshing ? '正在刷新…' : '刷新会员')),
                  ]))),
        if (ready && !starting && !blocked && !membership.canWrite)
          Material(
              color: const Color(0xFFFFF4DB),
              child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    Expanded(
                        child: Text(membership.showCommercePrompt
                            ? '${membership.message}。当前仅可查看，可直接导出数据包；每个账号可激活一次1个月免费会员。'
                            : membership.refreshing
                                ? '正在刷新会员状态…'
                                : membership.message)),
                    TextButton(
                        onPressed: membership.refreshing
                            ? null
                            : membership.refreshManually,
                        child: Text(
                            membership.refreshing ? '正在刷新…' : '刷新会员')),
                    if (membership.showCommercePrompt &&
                        membership.trialEligible)
                      TextButton(
                          onPressed: membership.activateTrial,
                          child: const Text('激活1个月免费会员')),
                    if (membership.showCommercePrompt)
                      TextButton(
                          onPressed: redeem,
                          child: const Text('购买授权 / 兑换授权码')),
                  ]))),
        if (ready && membership.canWrite && membership.showExpiryReminder)
          Material(
              color: const Color(0xFFFFF4DB),
              child: Row(children: [
                const SizedBox(width: 16),
                Expanded(
                    child:
                        Text('会员将在 ${membership.remainingDays} 天内到期，请及时续费。')),
                TextButton(onPressed: redeem, child: const Text('续费会员')),
                IconButton(
                    tooltip: '关闭今日提醒',
                    onPressed: membership.dismissReminder,
                    icon: const Icon(Icons.close)),
              ])),
        Expanded(
            child: ready
                ? CloudAccountScope(
                    reconnect: reconnectWithProgress,
                    openDiagnostics:
                        supportAllowed ? () => openSupportDiagnostics() : null,
                    connectionOffline:
                        connectionOffline || starting || authRequired,
                    connectionBusy: starting || busy,
                    updatePanel: AppUpdatePanel(controller: updates),
                    migrationPanel: migrationPanel,
                    client: widget.client,
                    sync: recordSync,
                    profilePanel: CloudProfilePanel(client: widget.client),
                    requestExport: exportDataPack,
                    syncNow: refreshFromServer,
                    transfers: DataPackPanel(
                        service: packService,
                        canImport:
                            membership.canWrite && !blocked && !importing,
                        importData: importDataPack),
                    panel: Material(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(children: [
                              Expanded(
                                  child: !ready || status.startsWith('尚未保存')
                                      ? SelectableText(status)
                                      : Text(recordSync == null
                                          ? '正在建立同步连接'
                                          : '本地已保存 · ${recordSync!.pendingCount == 0 ? '云端已同步' : '${recordSync!.pendingCount} 项待同步'}')),
                              if ((recordSync?.conflicts.length ?? 0) > 0)
                                TextButton(
                                    onPressed: openConflicts,
                                    child: const Text('前往冲突')),
                              if (ready && recordSync != null)
                                Text(recordSync!.payrollPrimary ? '本机计薪' : '待主设备计薪'),
                              if (ready && recordSync != null && !recordSync!.payrollPrimary && membership.canWrite)
                                TextButton(
                                    onPressed: busy || importing ? null : switchPayrollDevice,
                                    child: const Text('设为计薪主设备')),
                              if (ready && !blocked && membership.canWrite)
                                TextButton(
                                    onPressed: busy || importing
                                        ? null
                                        : () => upload(force: true),
                                    child: const Text('立即保存')),
                              TextButton(
                                  onPressed: busy ||
                                          importing ||
                                          starting ||
                                          recovering
                                      ? null
                                      : signOut,
                                  child: const Text('切换账号')),
                              TextButton(
                                  onPressed: busy ||
                                          importing ||
                                          starting ||
                                          recovering
                                      ? null
                                      : signOut,
                                  child: const Text('退出账号')),
                            ]))),
                    child: PageStorage(
                        bucket: workspaceStorage,
                        child: KeyedSubtree(
                            key: ValueKey(workspaceEpoch),
                            child: widget.builder(membership))))
                : Material(
                    child: Center(
                        child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SelectableText(
                                      blocked ? status : '正在打开本地资料…'),
                                  if (blocked)
                                    Wrap(
                                        spacing: 8,
                                        children: recoveryActions()),
                                ]))))),
      ])),
      Positioned(
          top: 12,
          left: 16,
          right: 16,
          child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if ((recordSync?.conflicts.length ?? 0) > 0)
                      Card(
                          child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              child: Row(children: [
                                Expanded(
                                    child: Text(
                                        '云端冲突：有 ${recordSync!.conflicts.length} 条资料需要选择保留版本，其他资料可继续使用')),
                                TextButton(
                                    onPressed: openConflicts,
                                    child: const Text('前往冲突')),
                              ]))),
                    AppUpdatePanel(controller: updates, banner: true),
                  ])))),
      Positioned.fill(
          child: IgnorePointer(
              ignoring: !startupVisible,
              child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: startupVisible
                      ? ConnectionStartup(
                          key: const ValueKey('connection-startup'),
                          retryEnabled: !starting && !busy,
                          error: blocked || authRequired ? status : null,
                          onRetry: () {
                            if (!starting && !busy) start();
                          },
                          onOffline: hasCache && !authRequired
                              ? enterReadOnlyCache
                              : null)
                      : const SizedBox.expand(
                          key: ValueKey('connection-ready'))))),
      Positioned.fill(child: ForcedUpdateBarrier(controller: updates)),
    ]);
  }

  List<Widget> recoveryActions() {
    final disabled = busy || starting || recovering;
    return [
      TextButton(onPressed: disabled ? null : start, child: const Text('重新连接')),
      if (hasCache && !authRequired && !ready)
        TextButton(
            onPressed: disabled ? null : viewCache,
            child: const Text('只读查看本机资料')),
      TextButton(
          onPressed: disabled ? null : saveRecoveryBackup,
          child: const Text('备份本机资料')),
      if (!authRequired)
        TextButton(
            onPressed: disabled ? null : useCloudCopy,
            child: const Text('备份后使用云端资料')),
      TextButton(
          onPressed: disabled ? null : signOut, child: const Text('退出账号')),
    ];
  }
}

/// Incremental startup cannot safely continue; local business data is kept.
bool _isLessonReject(CloudFailure error) =>
    error.message.contains('本次记课没有保存') ||
    error.message.contains('记课金额暂时无法确认');

class _SyncBaselineRecovery implements Exception {
  _SyncBaselineRecovery(this.reason, this.message);
  final String reason;
  final String message;
  @override
  String toString() => message;
}

class CloudAccountScope extends InheritedWidget {
  const CloudAccountScope(
      {super.key,
      required this.panel,
      this.transfers,
      this.reconnect,
      this.openDiagnostics,
      this.connectionOffline = false,
      this.connectionBusy = false,
      this.requestExport,
      this.syncNow,
      this.profilePanel,
      this.client,
      this.sync,
      this.updatePanel,
      this.migrationPanel,
      required super.child});
  final Future<void> Function()? reconnect;
  final VoidCallback? openDiagnostics;
  final bool connectionOffline, connectionBusy;
  static CloudAccountScope? connectionOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CloudAccountScope>();
  final Widget? transfers;
  final Widget? profilePanel;
  final CloudClient? client;
  final RecordSyncStore? sync;
  static RecordSyncStore? syncOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<CloudAccountScope>()?.sync;
  final Widget? updatePanel;
  final Widget? migrationPanel;
  static Widget migrationOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<CloudAccountScope>()
          ?.migrationPanel ??
      const SizedBox.shrink();
  static Widget updatesOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<CloudAccountScope>()
          ?.updatePanel ??
      const SizedBox.shrink();
  static CloudClient? clientOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<CloudAccountScope>()?.client;
  static Widget profileOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<CloudAccountScope>()
          ?.profilePanel ??
      const SizedBox.shrink();
  final Future<void> Function(String)? requestExport;
  final Future<void> Function()? syncNow;
  static Future<void> Function()? syncNowOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<CloudAccountScope>()?.syncNow;
  static Future<void> requestDataExport(
      BuildContext context, String reason) async {
    final action = context
        .getInheritedWidgetOfExactType<CloudAccountScope>()
        ?.requestExport;
    String message;
    try {
      if (action == null) throw StateError('请登录云端账号');
      await action(reason);
      message = '数据包已导出';
    } catch (e) {
      message = userErrorMessage(e);
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  static Widget transfersOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<CloudAccountScope>()
          ?.transfers ??
      const Text('请登录云端账号后导入导出数据包');
  final Widget panel;
  static Widget panelOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CloudAccountScope>()?.panel ??
      const SizedBox.shrink();
  @override
  bool updateShouldNotify(CloudAccountScope oldWidget) => true;
}
