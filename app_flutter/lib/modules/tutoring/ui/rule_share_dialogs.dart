import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_sharing.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rule_param_form.dart';

/// 分享界面共用的入口：本机库与（已登录时的）分享接口。
class RuleShareUi {
  RuleShareUi(this.db, CloudClient? cloud) : client = cloud == null ? null : RuleShareClient(cloud);
  RuleShareUi.withClient(this.db, this.client);
  final Database db;
  final RuleShareClient? client;

  static RuleShareUi of(BuildContext context, Database db) =>
      RuleShareUi(db, CloudAccountScope.clientOf(context));

  RuleSharingService get service => RuleSharingService(db);

  /// 分享入口不可用的原因：云端不支持规则框架（D55，与规则机构入口相同）或未登录；可用时为 null。
  String? get blocked =>
      RuleSharingService.unsupportedReason ??
      (client?.client.token == null ? '请登录云端账号后使用规则包分享' : null);
}

String _message(Object error) => userErrorMessage(error);

Widget _note(BuildContext context, String text, {bool error = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text,
          style: TextStyle(
              color: error
                  ? Theme.of(context).colorScheme.error
                  : Theme.of(context).colorScheme.onSurfaceVariant)),
    );

Widget _heading(BuildContext context, String text) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    );

const _privacyNote = '只分享规则包本身，不包含你填写的参数（单价等）、课时和学生资料。'
    '分享码只有知道的人能使用，不会出现在任何公开列表中。';

Future<void> _copy(BuildContext context, String code) async {
  await Clipboard.setData(ClipboardData(text: code));
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('已复制分享码 $code')));
  }
}

// ===================================================================== 分享中心

/// 「规则包分享」：我的规则包（分享）、我的分享（有效期、新版本、撤销）、输入分享码导入、新版本提示。
Future<void> showRuleShareCenter(BuildContext context, Database db) => showDialog<void>(
      context: context,
      builder: (_) => _ShareCenter(ui: RuleShareUi.of(context, db)),
    );

class _ShareCenter extends StatefulWidget {
  const _ShareCenter({required this.ui});
  final RuleShareUi ui;
  @override
  State<_ShareCenter> createState() => _ShareCenterState();
}

class _ShareCenterState extends State<_ShareCenter> {
  List<RuleShareSummary>? _mine;
  List<RuleShareUpdate> _updates = const [];
  String? _problem;
  bool _loading = false;

  RuleShareUi get ui => widget.ui;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final client = ui.client;
    if (ui.blocked != null || client == null) return;
    setState(() => _loading = true);
    try {
      final mine = await client.mine();
      final updates = await ui.service.checkUpdates(client);
      if (!mounted) return;
      setState(() {
        _mine = mine;
        _updates = updates;
        _problem = null;
      });
    } catch (e) {
      if (mounted) setState(() => _problem = _message(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _problem = _message(e));
    }
  }

  Future<void> _share(UserRulePackage pkg) async {
    await showDialog<void>(
        context: context, builder: (_) => _ShareCreateDialog(ui: ui, package: pkg));
    await _load();
  }

  Future<void> _import([String? code]) async {
    await showRuleShareImportDialog(context, ui.db, code: code, ui: ui);
    await _load();
  }

  Future<void> _expiry(RuleShareSummary s) async {
    final expiry = await showDialog<RuleShareExpiry>(
        context: context, builder: (_) => _ExpiryDialog(title: '修改有效期：${s.name} ${s.version}'));
    if (expiry == null) return;
    await _run(() async => ui.client!.setExpiry(s.code, expiry));
  }

  Future<void> _revoke(RuleShareSummary s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('撤销分享'),
        content: Text('撤销后分享码 ${s.code} 不能再导入，也不能恢复；已经导入的用户继续使用自己那份规则包，不受影响。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('撤销')),
        ],
      ),
    );
    if (ok == true) await _run(() async => ui.client!.revoke(s.code));
  }

  Future<void> _newVersion(RuleShareSummary s) async {
    await showDialog<void>(
        context: context, builder: (_) => _NewVersionDialog(ui: ui, share: s));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final blocked = ui.blocked;
    final packages = ui.service.userPackages();
    return AlertDialog(
      title: const Text('规则包分享'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (blocked != null) _note(context, blocked, error: true),
              _note(context, _privacyNote),
              Wrap(spacing: 8, children: [
                FilledButton.tonal(
                    key: const ValueKey('rule-share-import'),
                    onPressed: blocked == null ? () => _import() : null,
                    child: const Text('输入分享码导入')),
                if (blocked == null)
                  TextButton(onPressed: _loading ? null : _load, child: const Text('刷新')),
              ]),
              if (_problem != null) ...[const SizedBox(height: 8), _note(context, _problem!, error: true)],
              if (_loading) const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator()),
              if (_updates.isNotEmpty) ...[
                _heading(context, '分享的规则包有新版本'),
                for (final u in _updates)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${u.name}：${u.localVersion} → ${u.remoteVersion}'),
                    subtitle: Text('分享码 ${u.code}；是否更新由你决定，已在用的旧版本不受影响'),
                    trailing: TextButton(
                        onPressed: () => _import(u.code), child: const Text('查看并更新')),
                  ),
              ],
              _heading(context, '我的规则包'),
              if (packages.isEmpty)
                _note(context, '还没有自制或导入的规则包。可以在「新建规则机构」中粘贴规则包，或通过分享码导入。'),
              for (final p in packages)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${p.name} ${p.version}'),
                  subtitle: Text('${p.sourceLabel} · ${p.packageId}'
                      '${p.shareCode == null ? '' : ' · 来自分享码 ${p.shareCode}'}'),
                  trailing: TextButton(
                      key: ValueKey('rule-share-package-${p.packageId}@${p.version}'),
                      onPressed: blocked == null ? () => _share(p) : null,
                      child: const Text('分享')),
                ),
              _heading(context, '我的分享'),
              if (blocked == null && _mine != null && _mine!.isEmpty) _note(context, '还没有分享过规则包'),
              for (final s in _mine ?? const <RuleShareSummary>[])
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${s.name} ${s.version}'),
                  subtitle: Text([
                    '分享码 ${s.code}',
                    s.statusLabel,
                    if (!s.closed) ruleShareExpiryText(s.expiresAt),
                    '导入 ${s.importCount} 次',
                    if (s.versions > 1) '共 ${s.versions} 个版本',
                    if (s.takedownReason != null) '下架原因：${s.takedownReason}',
                  ].join(' · ')),
                  trailing: s.closed
                      ? null
                      : Wrap(children: [
                          IconButton(
                              tooltip: '复制分享码',
                              onPressed: () => _copy(context, s.code),
                              icon: const Icon(Icons.copy, size: 18)),
                          TextButton(onPressed: () => _expiry(s), child: const Text('有效期')),
                          TextButton(onPressed: () => _newVersion(s), child: const Text('新版本')),
                          TextButton(onPressed: () => _revoke(s), child: const Text('撤销')),
                        ]),
                ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭'))],
    );
  }
}

// ===================================================================== 有效期

class _ExpiryPicker extends StatelessWidget {
  const _ExpiryPicker({required this.kind, required this.date, required this.onChanged});
  final String kind;
  final DateTime? date;
  final void Function(String kind, DateTime? date) onChanged;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<String>(
            key: const ValueKey('rule-share-expiry'),
            segments: [
              for (final d in RuleShareExpiry.dayOptions)
                ButtonSegment(value: '$d', label: Text('$d 天')),
              const ButtonSegment(value: 'date', label: Text('指定日期')),
              const ButtonSegment(value: 'never', label: Text('长期有效')),
            ],
            selected: {kind},
            onSelectionChanged: (s) => onChanged(s.first, date),
          ),
          if (kind == 'date')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(
                onPressed: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                      context: context,
                      initialDate: date ?? now.add(const Duration(days: 30)),
                      firstDate: now.add(const Duration(days: 1)),
                      lastDate: now.add(const Duration(days: 3650)));
                  if (picked != null) onChanged('date', picked);
                },
                child: Text(date == null ? '选择到期日期' : '有效至 ${RuleShareExpiry.date(date!).toJson()['date']}（当天结束）'),
              ),
            ),
        ],
      );

  static RuleShareExpiry? value(String kind, DateTime? date) => switch (kind) {
        'never' => const RuleShareExpiry.never(),
        'date' => date == null ? null : RuleShareExpiry.date(date),
        _ => RuleShareExpiry.days(int.parse(kind)),
      };
}

class _ExpiryDialog extends StatefulWidget {
  const _ExpiryDialog({required this.title});
  final String title;
  @override
  State<_ExpiryDialog> createState() => _ExpiryDialogState();
}

class _ExpiryDialogState extends State<_ExpiryDialog> {
  String _kind = '30';
  DateTime? _date;
  @override
  Widget build(BuildContext context) {
    final value = _ExpiryPicker.value(_kind, _date);
    return AlertDialog(
      title: Text(widget.title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _note(context, '新的有效期从现在起计算；到期后分享码不能再导入，已导入的用户不受影响。'),
        _ExpiryPicker(
            kind: _kind,
            date: _date,
            onChanged: (k, d) => setState(() {
                  _kind = k;
                  _date = d;
                })),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
            onPressed: value == null ? null : () => Navigator.pop(context, value),
            child: const Text('保存')),
      ],
    );
  }
}

// ===================================================================== 发布分享

/// 为一份自制或导入的规则包创建分享码（只上传规则包内容）。
Future<void> showRuleShareCreateDialog(BuildContext context, Database db, UserRulePackage package,
        {RuleShareUi? ui}) =>
    showDialog<void>(
        context: context,
        builder: (_) => _ShareCreateDialog(ui: ui ?? RuleShareUi.of(context, db), package: package));

class _ShareCreateDialog extends StatefulWidget {
  const _ShareCreateDialog({required this.ui, required this.package});
  final RuleShareUi ui;
  final UserRulePackage package;
  @override
  State<_ShareCreateDialog> createState() => _ShareCreateDialogState();
}

class _ShareCreateDialogState extends State<_ShareCreateDialog> {
  String _kind = '30';
  DateTime? _date;
  bool _busy = false;
  String? _error;
  RuleShareSummary? _created;

  Future<void> _submit() async {
    final expiry = _ExpiryPicker.value(_kind, _date);
    final client = widget.ui.client;
    if (expiry == null || client == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await client.create(widget.package.content, expiry);
      if (mounted) setState(() => _created = created);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.package;
    final created = _created;
    final blocked = widget.ui.blocked;
    return AlertDialog(
      title: Text('分享：${p.name} ${p.version}'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (blocked != null) _note(context, blocked, error: true),
          _note(context, _privacyNote),
          if (created == null) ...[
            const Text('有效期'),
            const SizedBox(height: 4),
            _ExpiryPicker(
                kind: _kind,
                date: _date,
                onChanged: (k, d) => setState(() {
                      _kind = k;
                      _date = d;
                    })),
          ] else ...[
            const Text('分享码（发给要使用这份规则的老师）：'),
            const SizedBox(height: 4),
            Row(children: [
              SelectableText(created.code,
                  key: const ValueKey('rule-share-code'),
                  style: Theme.of(context).textTheme.titleLarge),
              IconButton(
                  tooltip: '复制分享码',
                  onPressed: () => _copy(context, created.code),
                  icon: const Icon(Icons.copy)),
            ]),
            _note(context, '${ruleShareExpiryText(created.expiresAt)}；可在「我的分享」中修改有效期、发布新版本或撤销。'),
          ],
          if (_error != null) _note(context, _error!, error: true),
        ]),
      ),
      actions: created != null
          ? [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('完成'))]
          : [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              FilledButton(
                  key: const ValueKey('rule-share-submit'),
                  onPressed: _busy || blocked != null || _ExpiryPicker.value(_kind, _date) == null
                      ? null
                      : _submit,
                  child: Text(_busy ? '正在检查并分享…' : '生成分享码')),
            ],
    );
  }
}

// ===================================================================== 新版本

class _NewVersionDialog extends StatefulWidget {
  const _NewVersionDialog({required this.ui, required this.share});
  final RuleShareUi ui;
  final RuleShareSummary share;
  @override
  State<_NewVersionDialog> createState() => _NewVersionDialogState();
}

class _NewVersionDialogState extends State<_NewVersionDialog> {
  final _paste = TextEditingController();
  UserRulePackage? _picked;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _paste.dispose();
    super.dispose();
  }

  /// 粘贴的新版本先按自制规则包检查并存入本机（同一 ID、更高版本号才会作为新版本保存）。
  void _savePasted() {
    setState(() => _error = null);
    try {
      final target = widget.ui.service.institutions.importUserPackage(_paste.text);
      final saved = widget.ui.service.userPackage(target.packageId, target.version);
      if (target.packageId != widget.share.packageId || saved == null) {
        throw AppException('新版本必须沿用同一规则包 ID（${widget.share.packageId}）并提高版本号；'
            '这份内容已作为另一份规则包（${target.packageId}）保存');
      }
      setState(() => _picked = saved);
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  Future<void> _publish() async {
    final picked = _picked;
    if (picked == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.ui.client!.newVersion(widget.share.code, picked.content);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.share;
    final newer = widget.ui.service.newerVersions(s.packageId, s.version);
    return AlertDialog(
      title: Text('发布新版本：${s.name}（当前 ${s.version}）'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _note(context, '同一分享码会指向新版本；已经导入的用户会收到「有新版本」提示，由他们自己决定是否更新。'),
            if (newer.isEmpty)
              _note(context, '本机还没有该规则包的更高版本。可以把修改后的规则包（同一 ID、更高版本号）粘贴到下面。'),
            for (final p in newer)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                selected: _picked?.version == p.version,
                leading: Icon(_picked?.version == p.version ? Icons.check_circle : Icons.circle_outlined),
                title: Text('${p.name} ${p.version}'),
                onTap: () => setState(() => _picked = p),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _paste,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(
                  labelText: '粘贴新版本规则包 JSON（可选）', border: OutlineInputBorder()),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: _savePasted, child: const Text('检查并保存到我的规则包')),
            ),
            if (_error != null) SelectableText(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
            onPressed: _busy || _picked == null ? null : _publish,
            child: Text(_busy ? '正在检查并发布…' : '发布 ${_picked?.version ?? '新版本'}')),
      ],
    );
  }
}

// ===================================================================== 导入分享码

/// 输入分享码 → 名称、说明、版本、有效期与中文回译 → 四道把关与试算 → 加入我的规则包；
/// 之后可以用它新建机构，或把使用旧版本的机构切换到新版本。
Future<void> showRuleShareImportDialog(BuildContext context, Database db,
        {String? code, RuleShareUi? ui}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ShareImportDialog(ui: ui ?? RuleShareUi.of(context, db), initialCode: code),
    );

class _ShareImportDialog extends StatefulWidget {
  const _ShareImportDialog({required this.ui, this.initialCode});
  final RuleShareUi ui;
  final String? initialCode;
  @override
  State<_ShareImportDialog> createState() => _ShareImportDialogState();
}

class _ShareImportDialogState extends State<_ShareImportDialog> {
  late final TextEditingController _code = TextEditingController(text: widget.initialCode ?? '');
  final _name = TextEditingController();
  final _minutes = TextEditingController(text: '60');
  SharedRulePackage? _share;
  RuleShareCheck? _check;
  RuleParamFormController? _form;
  List<RuleGrade> _grades = [];
  String _lessonType = 'regular';
  String? _gradeKey;
  Map<String, Object?>? _trial;
  String? _trialError;
  RuleShareImportResult? _imported;
  String? _error;
  String? _done;
  bool _busy = false;

  RuleSharingService get _service => widget.ui.service;

  @override
  void initState() {
    super.initState();
    if (widget.initialCode != null && widget.ui.blocked == null) _read();
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _minutes.dispose();
    _form?.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final client = widget.ui.client;
    if (client == null) return;
    if (normalizeRuleShareCode(_code.text) == null) {
      setState(() => _error = '分享码应为 20 位字母和数字（可带连字符）');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _done = null;
      _share = null;
      _check = null;
      _trial = null;
      _imported = null;
    });
    try {
      final share = await client.read(_code.text);
      final check = _service.check(share.content);
      final decls = check.accepted ? ruleParamDecls(share.content) : const <RuleParamDecl>[];
      final grades = RulesInstitutionService.defaultGrades(decls);
      _form?.dispose();
      if (!mounted) return;
      setState(() {
        _share = share;
        _check = check;
        _grades = grades;
        _gradeKey = grades.isEmpty ? null : grades.first.key;
        _form = check.accepted
            ? RuleParamFormController(decls, ruleParamsWithDefaults(decls, const {}), grades)
            : null;
        if (_name.text.isEmpty) _name.text = share.name;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _runTrial() {
    final share = _share, form = _form;
    if (share == null || form == null) return;
    setState(() {
      _trial = null;
      _trialError = null;
    });
    try {
      final minutes = int.tryParse(_minutes.text.trim());
      if (minutes == null || minutes <= 0) throw const AppException('课时分钟数应为正整数');
      final result = _service.trialSession(share.content,
          params: form.values(), lessonType: _lessonType, minutes: minutes, gradeKey: _gradeKey);
      setState(() => _trial = result);
    } catch (e) {
      setState(() => _trialError = _message(e));
    }
  }

  Future<void> _import() async {
    final share = _share;
    final client = widget.ui.client;
    if (share == null || client == null) return;
    setState(() {
      _error = null;
      _done = null;
    });
    try {
      final result = _service.importShared(share);
      setState(() {
        _imported = result;
        _done = result.message;
      });
      if (result.action != 'duplicate') {
        try {
          await client.confirmImport(share.code, share.version);
        } on RuleShareFailure {
          // 导入次数只是统计；本机已经保存，不因统计失败回滚。
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  RuleTarget? _targetWithParams() {
    final imported = _imported, form = _form;
    if (imported == null || form == null) return null;
    final t = imported.target;
    return RuleTarget(
        packageId: t.packageId,
        version: t.version,
        source: t.source,
        contentHash: t.contentHash,
        text: t.text,
        params: form.values());
  }

  Future<void> _createInstitution() async {
    setState(() => _error = null);
    final target = _targetWithParams();
    if (target == null) return;
    final shareClient = widget.ui.client;
    if (shareClient == null || shareClient.client.token == null) {
      setState(() => _error = '请登录并联网后再新建机构，机构编号由服务器分配');
      return;
    }
    try {
      final assigned = await shareClient.assignInstitutionCode(
        requestId: 'share-${_share?.code ?? _name.text}-${_name.text.hashCode}',
        name: _name.text.trim(),
      );
      if (!mounted) return;
      _service.createInstitution(
          id: assigned['instanceId'] as String,
          publicCode: assigned['code'] as String,
          name: _name.text,
          target: target,
          grades: _grades);
      setState(() => _done = '已新建机构「${_name.text.trim()}」${assigned['code']}，从本月 1 日起按「${_share!.name} ${target.version}」计薪');
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  Future<void> _switch(RuleBindingInfo binding) async {
    final imported = _imported;
    if (imported == null) return;
    setState(() => _error = null);
    try {
      _service.requireRecording();
      final preview = _service.previewSwitch(binding, imported.target);
      if (!mounted) return;
      final yuan = (preview.deltaFen / 100).toStringAsFixed(2);
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${binding.institutionName}：切换到 ${imported.target.version}'),
          content: Text([
            '单节课与延迟权益：${preview.sessionFrom} 起按新版本计算',
            preview.hasPeriod ? '期间汇总：${preview.periodFrom} 起按新版本计算' : '本规则没有期间阶段',
            preview.sessions.isEmpty && preview.periods.isEmpty
                ? '已记课次的金额不变'
                : '已记课次在副本上重算后，${preview.sessions.length} 节课、${preview.periods.length} 条期间明细金额变化，合计 ¥$yuan',
            if (preview.settledCount > 0) '其中 ${preview.settledCount} 项已结算或已锁定，不自动改变，将生成待确认调整',
            '参数沿用当前设置；金额为本机预览，联网同步后以服务器复算结果为准。',
          ].join('\n')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('返回')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('确认切换')),
          ],
        ),
      );
      if (ok != true) return;
      _service.applySwitch(binding, imported.target);
      if (mounted) setState(() => _done = '「${binding.institutionName}」已切换到 ${imported.target.version}');
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  Widget _trialResult(BuildContext context) {
    final trial = _trial;
    if (trial == null) return const SizedBox.shrink();
    final lines = (trial['lines'] as List? ?? const []).cast<Map>();
    return Card.outlined(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('试算结果：合计 ¥${trial['total']}', style: Theme.of(context).textTheme.titleSmall),
          if (lines.isEmpty) const Text('这节课没有薪资明细'),
          for (final l in lines) Text('${l['line'] ?? l['lineId']}：¥${l['amount']}'),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final blocked = widget.ui.blocked;
    final share = _share, check = _check, form = _form, imported = _imported;
    final readOnly = _service.readOnly;
    final older = imported == null
        ? const <RuleBindingInfo>[]
        : _service.institutionsOnOlder(imported.target.packageId, imported.target.version);
    return AlertDialog(
      title: const Text('通过分享码导入规则包'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (blocked != null) _note(context, blocked, error: true),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('rule-share-code-input'),
                  controller: _code,
                  enabled: blocked == null && !_busy,
                  decoration: const InputDecoration(
                      labelText: '分享码', hintText: 'XXXXX-XXXXX-XXXXX-XXXXX', border: OutlineInputBorder()),
                  onSubmitted: (_) => _read(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                  key: const ValueKey('rule-share-read'),
                  onPressed: blocked == null && !_busy ? _read : null,
                  child: Text(_busy ? '读取中…' : '读取')),
            ]),
            const SizedBox(height: 8),
            if (share != null) ...[
              Text('${share.name} ${share.version}', style: Theme.of(context).textTheme.titleMedium),
              _note(context, '来源：分享 · 非官方 · 规则包 ${share.packageId} · ${ruleShareExpiryText(share.expiresAt)}'
                  '${share.own ? ' · 这是你自己分享的规则包' : ''}'),
              if (share.description.isNotEmpty) Text('说明（作者填写，不参与计算）：${share.description}'),
              const SizedBox(height: 8),
              if (check != null && check.accepted)
                _note(context, '四道把关：格式与静态检查、测试样例与覆盖、中文回译均已通过；请核对下面的中文回译，并用试算核对金额。')
              else if (check != null) ...[
                _note(context, '这份规则包没有通过检查，不能加入：', error: true),
                SelectableText(check.aiText),
              ],
              if (check != null && check.translation.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('中文回译（请核对）'),
                  children: [
                    Align(
                        alignment: Alignment.centerLeft,
                        child: SelectableText(check.translation.join('\n'))),
                  ],
                ),
              if (form != null) ...[
                _heading(context, '试算一节课（使用下面的参数，不保存）'),
                RuleParamForm(controller: form),
                Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'regular', label: Text('正式课')),
                      ButtonSegment(value: 'trial', label: Text('试听课')),
                    ],
                    selected: {_lessonType},
                    onSelectionChanged: (s) => setState(() => _lessonType = s.first),
                  ),
                  SizedBox(
                    width: 120,
                    child: TextField(
                        controller: _minutes,
                        decoration: const InputDecoration(labelText: '分钟', border: OutlineInputBorder())),
                  ),
                  if (_grades.isNotEmpty)
                    SizedBox(
                      width: 160,
                      child: DropdownButtonFormField<String>(
                        initialValue: _gradeKey,
                        decoration: const InputDecoration(labelText: '年级', border: OutlineInputBorder()),
                        items: [
                          for (final g in _grades) DropdownMenuItem(value: g.key, child: Text(g.label))
                        ],
                        onChanged: (v) => setState(() => _gradeKey = v),
                      ),
                    ),
                  OutlinedButton(
                      key: const ValueKey('rule-share-trial'), onPressed: _runTrial, child: const Text('试算')),
                ]),
                if (_trialError != null) _note(context, _trialError!, error: true),
                _trialResult(context),
              ],
              const SizedBox(height: 8),
              if (readOnly && share.canRecord)
                _note(context, readOnlyDataMessage, error: true)
              else if (readOnly || !share.canRecord)
                _note(context, '会员未开通或已到期：可以加入我的规则包并试算，$ruleShareMemberRecordingMessage。', error: true),
              if (imported != null) ...[
                if (older.isNotEmpty) ...[
                  _heading(context, '正在使用旧版本的机构'),
                  for (final b in older)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${b.institutionName}（当前 ${b.version}）'),
                      trailing: TextButton(
                          onPressed: readOnly ? null : () => _switch(b),
                          child: Text(readOnly
                              ? ruleShareMemberRecordingMessage
                              : '切换到 ${imported.target.version}')),
                    ),
                ],
                _heading(context, '用这份规则包新建机构'),
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: '机构名称', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                RuleGradeListEditor(
                  grades: _grades,
                  enabled: !readOnly,
                  onChanged: (next) => setState(() {
                    _grades = next;
                    form?.setGrades(next);
                    if (!next.any((g) => g.key == _gradeKey)) _gradeKey = next.isEmpty ? null : next.first.key;
                  }),
                ),
                _note(context, '年级价格等参数取上面试算用的填写；创建后从本月 1 日起按此规则计薪。'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                      key: const ValueKey('rule-share-create-institution'),
                      onPressed: readOnly ? null : _createInstitution,
                      child: Text(readOnly ? '新建机构（$ruleShareMemberRecordingMessage）' : '新建机构')),
                ),
              ],
            ],
            if (_done != null) _note(context, _done!),
            if (_error != null) SelectableText(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
        if (share != null && imported == null)
          FilledButton(
              key: const ValueKey('rule-share-add'),
              onPressed: check?.accepted == true && _service.canSaveShare(share) && blocked == null
                  ? _import
                  : null,
              child: const Text('加入我的规则包')),
      ],
    );
  }
}

// ===================================================================== 新版本提示

/// 已导入的分享有新版本时显示一行提示（D55 不支持或未登录时不显示、不发请求）。
class RuleShareUpdateNotice extends StatefulWidget {
  const RuleShareUpdateNotice({super.key, required this.db});
  final Database db;
  @override
  State<RuleShareUpdateNotice> createState() => _RuleShareUpdateNoticeState();
}

class _RuleShareUpdateNoticeState extends State<RuleShareUpdateNotice> {
  List<RuleShareUpdate> _updates = const [];
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final ui = RuleShareUi.of(context, widget.db);
    final client = ui.client;
    if (ui.blocked != null || client == null || ui.service.importedShares().isEmpty) return;
    ui.service.checkUpdates(client).then((u) {
      if (mounted) setState(() => _updates = u);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (_updates.isEmpty) return const SizedBox.shrink();
    final u = _updates.first;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Icon(Icons.new_releases_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(_updates.length == 1
              ? '分享的规则包「${u.name}」有新版本 ${u.remoteVersion}（本机 ${u.localVersion}）'
              : '${_updates.length} 份分享的规则包有新版本'),
        ),
        TextButton(
          onPressed: () async {
            await showRuleShareImportDialog(context, widget.db, code: _updates.length == 1 ? u.code : null);
            if (!context.mounted) return;
            setState(() => _updates = const []);
          },
          child: const Text('查看'),
        ),
      ]),
    );
  }
}

