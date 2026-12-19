import 'dart:io';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/app/shell.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/models/license.dart';
import 'package:teacher_time_manager/domain/services/license_service.dart';
import 'package:teacher_time_manager/domain/services/support_copies.dart';

class SupportDiagnosticsPage extends StatefulWidget {
  const SupportDiagnosticsPage(
      {super.key,
      required this.client,
      required this.store,
      this.initialQuery = ''});
  final CloudClient client;
  final SupportCopies store;
  final String initialQuery;
  @override
  State<SupportDiagnosticsPage> createState() => _SupportDiagnosticsPageState();
}

class _SupportDiagnosticsPageState extends State<SupportDiagnosticsPage> {
  final search = TextEditingController(), reason = TextEditingController();
  List<Map<String, dynamic>> rows = [];
  int page = 1, total = 0;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    search.text = widget.initialQuery;
    load();
  }

  @override
  void dispose() {
    search.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.client.request(
          'POST', '/v1/support/users', {'q': search.text, 'page': page});
      if (mounted)
        setState(() {
          rows = (result['rows'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          total = result['total'] as int;
        });
    } catch (e) {
      if (mounted) setState(() => error = userErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> select(Map<String, dynamic> row, {bool local = false}) async {
    if (busy) return;
    if (!local && reason.text.trim().isEmpty) {
      setState(() => error = '请先填写排查原因');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final copy = local
          ? await widget.store.open(row['copyId'] as String)
          : await widget.store
              .create(widget.client, row['id'] as String, reason.text.trim());
      if (mounted) {
        Navigator.pop(context, copy);
      } else {
        copy.close();
      }
    } catch (e) {
      if (mounted) setState(() => error = userErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('用户问题排查')),
      body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('获取用户已同步资料的独立副本。副本内的修改仅在本机保存，不会上传到任何账号。'),
            const SizedBox(height: 16),
            TextField(
                controller: search,
                decoration: const InputDecoration(labelText: '搜索姓名、手机号或邮箱'),
                onSubmitted: (_) {
                  page = 1;
                  load();
                }),
            const SizedBox(height: 12),
            TextField(
                controller: reason,
                maxLength: 200,
                decoration: const InputDecoration(labelText: '排查原因（创建副本时记录）')),
            Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                    onPressed: busy
                        ? null
                        : () {
                            page = 1;
                            load();
                          },
                    child: const Text('查询'))),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            for (final row in rows)
              ListTile(
                  title: Text(
                      '${row['name'] ?? ''}  ${row['phone'] ?? row['email'] ?? ''}'),
                  subtitle: Text(row['revision'] == null
                      ? '尚无云端资料'
                      : '已同步版本 ${row['revision']}'),
                  trailing: OutlinedButton(
                      onPressed: busy || row['revision'] == null
                          ? null
                          : () => select(row),
                      child: const Text('创建诊断副本'))),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              TextButton(
                  onPressed: busy || page == 1
                      ? null
                      : () {
                          page--;
                          load();
                        },
                  child: const Text('上一页')),
              Text('第 $page 页 · 共 $total 个账号'),
              TextButton(
                  onPressed: busy || page * 50 >= total
                      ? null
                      : () {
                          page++;
                          load();
                        },
                  child: const Text('下一页'))
            ]),
            const Divider(),
            const Text('本机诊断副本', style: TextStyle(fontWeight: FontWeight.w600)),
            for (final copy in widget.store.list())
              ListTile(
                  title: Text('${copy['name']}  ${copy['phone']}'),
                  subtitle: Text(
                      '版本 ${copy['revision']} · ${DateTime.fromMillisecondsSinceEpoch(copy['copiedAt'] as int).toLocal()}'),
                  trailing: Wrap(children: [
                    TextButton(
                        onPressed:
                            busy ? null : () => select(copy, local: true),
                        child: const Text('打开')),
                    IconButton(
                        tooltip: '删除副本',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: busy
                            ? null
                            : () async {
                                final confirm = await showDialog<bool>(
                                    context: context,
                                    builder: (context) => AlertDialog(
                                            title: const Text('删除这个本机诊断副本？'),
                                            content: const Text(
                                                '仅删除此副本及其中的排查修改。用户原始资料不受影响。'),
                                            actions: [
                                              TextButton(
                                                  onPressed: () =>
                                                      Navigator.pop(
                                                          context, false),
                                                  child: const Text('取消')),
                                              TextButton(
                                                  onPressed: () =>
                                                      Navigator.pop(
                                                          context, true),
                                                  child: const Text('删除'))
                                            ]));
                                if (confirm == true && mounted) {
                                  try {
                                    widget.store
                                        .delete(copy['copyId'] as String);
                                    setState(() {});
                                  } catch (e) {
                                    setState(() => error = userErrorMessage(e));
                                  }
                                }
                              })
                  ]))
          ])));
}

class SupportDiagnosticWorkspace extends StatelessWidget {
  const SupportDiagnosticWorkspace(
      {super.key,
      required this.copy,
      required this.onExit,
      required this.onRefresh});
  final SupportCopy copy;
  final VoidCallback onExit, onRefresh;
  @override
  Widget build(BuildContext context) => CloudAccountScope(
      panel: const Text('诊断副本：未连接云同步'),
      child: Scaffold(
          body: Column(children: [
        Material(
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                          '诊断副本 · ${copy.source['name']} ${copy.source['phone']} · 版本 ${copy.source['revision']}\n'
                          '复制于 ${DateTime.fromMillisecondsSinceEpoch(copy.source['copiedAt'] as int).toLocal()} · 修改仅在本机保存'),
                      OutlinedButton(
                          onPressed: onRefresh, child: const Text('重新获取副本')),
                      FilledButton(
                          onPressed: onExit, child: const Text('返回我的资料'))
                    ]))),
        Expanded(
            child: AppShell(
                key: ValueKey(copy.directory.path),
                bootstrap: copy.bootstrap,
                  curriculumSeedJson: copy.curriculumSeedJson,
                diagnostic: true,
                license: _DiagnosticLicense(
                    File('${copy.directory.path}/diagnostic-license'))))
      ])));
}

class _DiagnosticLicense extends LicenseService {
  _DiagnosticLicense(File file) : super(storeFile: file);
  @override
  bool get isCloud => true;
  @override
  LicenseStatus getStatus() => const LicenseStatus(
      state: LicenseState.valid,
      canEnterMain: true,
      canWriteSchedule: true,
      message: '诊断副本，仅在本机修改',
      license: null,
      daysRemaining: 0,
      graceDaysRemaining: 0,
      deviceId: '',
      deviceWarning: null,
      packageVersion: '',
      packageInstalledAt: '',
      versionCheckConfigured: false,
      contactHint: '');
}

