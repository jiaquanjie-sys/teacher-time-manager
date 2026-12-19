import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../core/paths/account_paths.dart';
import '../core/paths/app_paths.dart';
import '../core/result/user_error.dart';
import '../data/remote/cloud_client.dart';
import '../data/remote/remembered_login.dart';
import 'account_offline_access.dart';
import '../domain/services/update_version.dart';
import '../modules/settings/ui/cloud_profile_panel.dart';
import 'account_session.dart';
import 'connection_startup.dart';
import 'service_terms.dart';
typedef CloudBuilder = Widget Function(
    AppPaths paths, CloudClient client, VoidCallback logout);

bool _isConnectionFailure(Object error) =>
    error is CloudFailure && (error.status == 0 || error.status >= 500);

class CloudGate extends StatefulWidget {
  const CloudGate(
      {super.key,
      required this.address,
      required this.paths,
      this.rememberedLogin,
      this.localAccounts,
      this.offlineAccess,
      this.clientFactory,
      required this.builder});
  final String address;
  final AppPaths paths;
  final CloudBuilder builder;
  final RememberedLogin? rememberedLogin;
  final VerifiedAccountStore? localAccounts;
  final AccountOfflineAccess? offlineAccess;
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
    if (widget.localAccounts != null) {
      await restoreLocalLogin(auto: auto);
      return;
    }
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

  Future<void> restoreLocalLogin({required bool auto}) async {
    try {
      final saved = auto ? await widget.localAccounts!.restore() : null;
      if (saved != null) {
        final api = (widget.clientFactory?.call(widget.address) ?? CloudClient(widget.address))
          ..appVersion = updateVersion
          ..userId = saved.accountId
          ..token = saved.token;
        final origin = sha256.convert(utf8.encode(api.base.origin)).toString();
        final root = await widget.paths.dataDir();
        if (!mounted) return;
        setState(() {
          client = api;
          account = AccountPaths(Directory(p.join(root.path, 'accounts', origin, saved.accountId)));
          profile = saved.profile;
        });
        unawaited(refreshLocalProfile(api));
      }
    } catch (_) {
      if (mounted) setState(() => error = '无法读取本机账号状态，请联网登录');
    } finally {
      if (mounted) setState(() => loadingLogin = false);
    }
  }

  Future<void> refreshLocalProfile(CloudClient api) async {
    try {
      final value = await api.request('GET', '/v1/profile');
      if (!mounted || !identical(client, api)) return;
      // Membership and generic HTTP failures are not account revocation.
      if (value['needsProfile'] != true) {
        // A background request must never recreate proof after logout.
        setState(() => profile = value);
      }
    } catch (_) { /* Verified local access survives offline and token expiry. */ }
  }

  Future<void> completeProfile(Map<String, dynamic> value) async {
    if (widget.localAccounts != null) {
      try { await widget.localAccounts!.recordLogin(client!, profile: value); }
      catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('无法保存本机账号状态，请重试')));
        return;
      }
    }
    if (mounted) setState(() => profile = value);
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
      if (widget.localAccounts != null) {
        final responseProfile = response['profile'];
        if (responseProfile is! Map || responseProfile['needsProfile'] != true) {
          await widget.localAccounts!.recordLogin(api,
            profile: responseProfile is Map
                ? Map<String, dynamic>.from(responseProfile) : null);
        }
      } else {      try {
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
          unawaited(widget.offlineAccess
              ?.refresh(api, id,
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
        final saved = await widget.offlineAccess?.read(id);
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
                              onSaved: completeProfile,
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
      return widget.builder(account!, client!, () async {
        final id = client!.userId;
        if (widget.localAccounts != null && id != null) {
          try { await widget.localAccounts!.forget(id); }
          catch (e) {
            if (mounted) ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('退出未完成，无法清除本机登录资格，请重试')));
            return;
          }
          if (!mounted) return;
        }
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
                        if (widget.localAccounts == null) CheckboxListTile(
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
                        Text(widget.localAccounts == null
                            ? '账号资料自动保存至云端。旧版本单机资料将在登录后自动迁移至当前账号。'
                            : '首次需联网登录。学生、课程与工资保存在本机，不自动上传。'),
                      ]),
                    )))));
  }
}


