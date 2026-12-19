import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_sharing.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_submissions.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';

/// 投稿界面共用的入口：本机库与（已登录时的）投稿接口。
class RuleSubmissionUi {
  RuleSubmissionUi(this.db, CloudClient? cloud) : client = cloud == null ? null : RuleSubmissionClient(cloud);
  RuleSubmissionUi.withClient(this.db, this.client);
  final Database db;
  final RuleSubmissionClient? client;

  static RuleSubmissionUi of(BuildContext context, Database db) =>
      RuleSubmissionUi(db, CloudAccountScope.clientOf(context));

  RuleSubmissionService get service => RuleSubmissionService(db);

  /// 投稿入口不可用的原因：云端不支持规则框架（D55，与规则机构入口相同）或未登录；可用时为 null。
  String? get blocked =>
      RuleSubmissionService.unsupportedReason ??
      (client?.client.token == null ? '请登录云端账号后使用规则包投稿' : null);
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

const _privacyNote = '投稿只上传规则包本身、你写的说明和对应机构，不包含你填写的参数（单价等）、课时和学生资料。'
    '管理员审核、试算后，会以新的官方 ID 重新发布为官方规则包；你自己的规则包不会改变。';

String _date(DateTime? at) {
  if (at == null) return '';
  final b = at.toUtc().add(const Duration(hours: 8));
  return '${b.year}-${b.month.toString().padLeft(2, '0')}-${b.day.toString().padLeft(2, '0')}';
}

// ===================================================================== 投稿中心

/// 「规则包投稿」：我的规则包（投稿）、我的投稿（状态与审核结果）。
Future<void> showRuleSubmissionCenter(BuildContext context, Database db, {RuleSubmissionUi? ui}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _SubmissionCenter(ui: ui ?? RuleSubmissionUi.of(context, db)),
    );

class _SubmissionCenter extends StatefulWidget {
  const _SubmissionCenter({required this.ui});
  final RuleSubmissionUi ui;
  @override
  State<_SubmissionCenter> createState() => _SubmissionCenterState();
}

class _SubmissionCenterState extends State<_SubmissionCenter> {
  RuleSubmissionList? _list;
  String? _problem;
  bool _loading = false;

  RuleSubmissionUi get ui => widget.ui;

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
      final list = await client.mine();
      if (!mounted) return;
      setState(() {
        _list = list;
        _problem = null;
      });
    } catch (e) {
      if (mounted) setState(() => _problem = _message(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit(UserRulePackage pkg) async {
    await showRuleSubmitDialog(context, ui.db, pkg, ui: ui, institutions: _list?.institutions);
    await _load();
  }

  Future<void> _seen(RuleSubmissionSummary s) async {
    try {
      await ui.client!.markSeen(s.id);
      await _load();
    } catch (e) {
      if (mounted) setState(() => _problem = _message(e));
    }
  }

  Future<void> _withdraw(RuleSubmissionSummary s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('撤回投稿'),
        content: Text('撤回「${s.name}」${s.version} 的投稿？撤回后管理员不再审核，也不能恢复；'
            '需要时可以重新投稿。你自己的规则包不受影响。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(
              key: const ValueKey('rule-submission-withdraw-confirm'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('撤回')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ui.client!.withdraw(s.id);
      await _load();
    } catch (e) {
      if (mounted) setState(() => _problem = _message(e));
    }
  }

  Future<void> _switch(RuleSubmissionSummary s) async {
    await showRuleSubmissionSwitchDialog(context, ui.db, s);
    if (mounted) setState(() {});
  }

  String _subtitle(RuleSubmissionSummary s, int candidates) => [
        s.statusLabel,
        '对应机构：${s.targetLabel}',
        if (s.created != null) '投稿于 ${_date(s.created)}',
        if (s.status == 'rejected' && s.rejectReason != null) '原因：${s.rejectReason}',
        if (s.status == 'accepted') '官方规则包 ${s.officialPackageId} ${s.officialVersion}',
        if (candidates > 0) '你有 $candidates 个机构仍在使用投稿的规则包，可以改用官方规则包（不会自动更改）',
      ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final blocked = ui.blocked;
    final packages = ui.service.packages();
    final rows = _list?.rows ?? const <RuleSubmissionSummary>[];
    return AlertDialog(
      title: const Text('规则包投稿'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (blocked != null) _note(context, blocked, error: true),
              _note(context, _privacyNote),
              if (blocked == null)
                Row(children: [
                  if (_list != null)
                    Expanded(child: _note(context, '同时最多有 ${_list!.pendingLimit} 份投稿等待审核。')),
                  TextButton(onPressed: _loading ? null : _load, child: const Text('刷新')),
                ]),
              if (_problem != null) _note(context, _problem!, error: true),
              if (_loading) const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator()),
              _heading(context, '我的规则包'),
              if (packages.isEmpty)
                _note(context, '还没有自制或导入的规则包。可以在「新建规则机构」中粘贴规则包，或通过分享码导入。'),
              for (final p in packages)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${p.name} ${p.version}'),
                  subtitle: Text([
                    '${p.sourceLabel} · ${p.packageId}',
                    for (final s in ui.service.submissionsOf(p, rows)) '已投稿：${s.statusLabel}',
                  ].join(' · ')),
                  trailing: TextButton(
                      key: ValueKey('rule-submission-package-${p.packageId}@${p.version}'),
                      onPressed: blocked == null ? () => _submit(p) : null,
                      child: const Text('投稿为官方')),
                ),
              _heading(context, '我的投稿'),
              if (blocked == null && _list != null && rows.isEmpty) _note(context, '还没有投稿'),
              for (final s in rows)
                Builder(builder: (context) {
                  final candidates = ui.service.switchCandidates(s).length;
                  return ListTile(
                    key: ValueKey('rule-submission-${s.id}'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: s.unseen ? const Icon(Icons.fiber_new_outlined) : null,
                    title: Text('${s.name} ${s.version}'),
                    subtitle: Text(_subtitle(s, candidates)),
                    trailing: Wrap(children: [
                      if (candidates > 0)
                        TextButton(
                            key: ValueKey('rule-submission-switch-${s.id}'),
                            onPressed: () => _switch(s),
                            child: const Text('改用官方规则包')),
                      if (s.open)
                        TextButton(
                            key: ValueKey('rule-submission-withdraw-${s.id}'),
                            onPressed: blocked == null ? () => _withdraw(s) : null,
                            child: const Text('撤回')),
                      if (s.unseen)
                        TextButton(
                            key: ValueKey('rule-submission-seen-${s.id}'),
                            onPressed: () => _seen(s),
                            child: const Text('知道了')),
                    ]),
                  );
                }),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭'))],
    );
  }
}

// ===================================================================== 投稿

/// 把一份自制或导入的规则包投稿为官方规则包：选择对应机构（或建议新机构）、填写说明；
/// 先在本机执行与服务器相同的投稿模式检查，通过后才能提交。
Future<void> showRuleSubmitDialog(BuildContext context, Database db, UserRulePackage package,
        {RuleSubmissionUi? ui, List<RuleSubmissionInstitution>? institutions}) =>
    showDialog<void>(
        context: context,
        builder: (_) => _SubmitDialog(
            ui: ui ?? RuleSubmissionUi.of(context, db), package: package, institutions: institutions));

class _SubmitDialog extends StatefulWidget {
  const _SubmitDialog({required this.ui, required this.package, this.institutions});
  final RuleSubmissionUi ui;
  final UserRulePackage package;
  final List<RuleSubmissionInstitution>? institutions;
  @override
  State<_SubmitDialog> createState() => _SubmitDialogState();
}

class _SubmitDialogState extends State<_SubmitDialog> {
  final _description = TextEditingController();
  final _proposal = TextEditingController();
  List<RuleSubmissionInstitution>? _institutions;
  String? _institutionId;
  bool _propose = false;
  RuleSubmissionCheck? _check;
  bool _busy = false;
  String? _error;
  RuleSubmissionSummary? _created;

  @override
  void initState() {
    super.initState();
    _institutions = widget.institutions;
    if (_institutions == null && widget.ui.blocked == null) _loadInstitutions();
    Future(() {
      final check = widget.ui.service.check(widget.package.content);
      if (mounted) setState(() => _check = check);
    });
  }

  @override
  void dispose() {
    _description.dispose();
    _proposal.dispose();
    super.dispose();
  }

  Future<void> _loadInstitutions() async {
    try {
      final list = await widget.ui.client!.mine();
      if (mounted) setState(() => _institutions = list.institutions);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  bool get _ready =>
      widget.ui.blocked == null &&
      _check?.accepted == true &&
      _description.text.trim().isNotEmpty &&
      (_propose ? _proposal.text.trim().isNotEmpty : _institutionId != null);

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await widget.ui.client!.submit(
          content: widget.package.content,
          description: _description.text.trim(),
          officialInstitutionId: _propose ? null : _institutionId,
          proposedInstitution: _propose ? _proposal.text.trim() : null);
      if (mounted) setState(() => _created = created);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _checkView(BuildContext context) {
    final check = _check;
    if (check == null) {
      return const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator());
    }
    if (check.accepted) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _note(context, '本机投稿检查已通过：格式与静态检查、测试与覆盖、中文回译、平台语义测试集。'),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('中文回译（管理员也会看到）'),
          children: [SelectableText(check.translation.join('\n'))],
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _note(context, '投稿检查未通过，不能投稿。投稿与官方规则包一样必须通过平台语义测试集，'
          '并在规则包顶层 semanticParams 中提供一套有代表性的参数。请把下面的说明交给 AI 修改后重新导入：',
          error: true),
      SelectableText(check.aiText, key: const ValueKey('rule-submission-ai-text')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.package;
    final blocked = widget.ui.blocked;
    final created = _created;
    final institutions = _institutions ?? const <RuleSubmissionInstitution>[];
    return AlertDialog(
      title: Text('投稿为官方规则包：${p.name} ${p.version}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (blocked != null) _note(context, blocked, error: true),
            _note(context, _privacyNote),
            if (created != null)
              _note(context, '已投稿，等待管理员审核。审核结果会显示在「规则包投稿」的「我的投稿」中。')
            else ...[
              _checkView(context),
              const SizedBox(height: 8),
              const Text('对应机构'),
              RadioGroup<bool>(
                groupValue: _propose,
                onChanged: (v) => setState(() => _propose = v ?? false),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const RadioListTile<bool>(
                      dense: true, contentPadding: EdgeInsets.zero, value: false, title: Text('已有官方机构')),
                  if (!_propose)
                    DropdownButton<String>(
                      key: const ValueKey('rule-submission-institution'),
                      isExpanded: true,
                      hint: const Text('选择官方机构'),
                      value: _institutionId,
                      items: [
                        for (final i in institutions) DropdownMenuItem(value: i.id, child: Text(i.name))
                      ],
                      onChanged: (v) => setState(() => _institutionId = v),
                    ),
                  const RadioListTile<bool>(
                      dense: true, contentPadding: EdgeInsets.zero, value: true, title: Text('目录中没有，建议新增机构')),
                  if (_propose)
                    TextField(
                      key: const ValueKey('rule-submission-proposal'),
                      controller: _proposal,
                      maxLength: 80,
                      decoration: const InputDecoration(labelText: '建议新增的机构名称'),
                      onChanged: (_) => setState(() {}),
                    ),
                ]),
              ),
              TextField(
                key: const ValueKey('rule-submission-description'),
                controller: _description,
                minLines: 3,
                maxLines: 8,
                maxLength: 2000,
                decoration: const InputDecoration(
                    labelText: '投稿说明',
                    helperText: '用中文说明这家机构的计薪规则、适用范围，以及你如何核对过（例如与机构实发工资对照）'),
                onChanged: (_) => setState(() {}),
              ),
            ],
            if (_error != null) _note(context, _error!, error: true),
          ]),
        ),
      ),
      actions: created != null
          ? [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('完成'))]
          : [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
              FilledButton(
                  key: const ValueKey('rule-submission-submit'),
                  onPressed: _busy || !_ready ? null : _submit,
                  child: Text(_busy ? '正在检查并投稿…' : '提交投稿')),
            ],
    );
  }
}

// ===================================================================== 结果通知

/// 投稿有了审核结果、投稿者还没看过时显示一行通知（软件内通知，没有邮件）。
/// 不支持、未登录或请求失败时不显示。
class RuleSubmissionNotice extends StatefulWidget {
  const RuleSubmissionNotice({super.key, required this.db, this.ui, this.onChanged});
  final Database db;
  final RuleSubmissionUi? ui;

  /// 用户在通知中把机构改用官方规则包之后调用（例如刷新机构列表）。
  final VoidCallback? onChanged;
  @override
  State<RuleSubmissionNotice> createState() => _RuleSubmissionNoticeState();
}

class _RuleSubmissionNoticeState extends State<RuleSubmissionNotice> {
  List<RuleSubmissionSummary> _unseen = const [];
  RuleSubmissionUi? _ui;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    _ui = widget.ui ?? RuleSubmissionUi.of(context, widget.db);
    _load();
  }

  Future<void> _load() async {
    final ui = _ui!;
    if (ui.blocked != null) return;
    try {
      final list = await ui.client!.mine();
      if (mounted) setState(() => _unseen = list.unseen);
    } catch (_) {}
  }

  Future<void> _seen(RuleSubmissionSummary s) async {
    try {
      await _ui!.client!.markSeen(s.id);
    } catch (_) {}
    if (mounted) setState(() => _unseen = [for (final r in _unseen) if (r.id != s.id) r]);
  }

  Future<void> _switch(RuleSubmissionSummary s) async {
    final changed = await showRuleSubmissionSwitchDialog(context, widget.db, s);
    if (changed) widget.onChanged?.call();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_unseen.isEmpty) return const SizedBox.shrink();
    final service = RuleSubmissionService(widget.db);
    return Column(children: [
      for (final s in _unseen)
        Builder(builder: (context) {
          final candidates = service.switchCandidates(s);
          return ListTile(
            dense: true,
            leading: Icon(s.status == 'accepted' ? Icons.verified_outlined : Icons.info_outline),
            title: Text(candidates.isEmpty
                ? s.resultText
                : '${s.resultText}。你的机构${candidates.map((b) => '「${b.institutionName}」').join('')}'
                    '仍在使用投稿的规则包，可以改用官方规则包（不会自动更改）'),
            trailing: Wrap(children: [
              if (candidates.isNotEmpty)
                TextButton(
                    key: ValueKey('rule-submission-notice-switch-${s.id}'),
                    onPressed: () => _switch(s),
                    child: const Text('改用官方规则包')),
              TextButton(
                  key: ValueKey('rule-submission-notice-seen-${s.id}'),
                  onPressed: () => _seen(s),
                  child: const Text('知道了')),
            ]),
          );
        }),
    ]);
  }
}

// ===================================================================== 改用官方规则包

/// 投稿被采纳后：列出仍在使用投稿规则包的机构，逐个改用新的官方规则包。
/// 每个机构走官方更新的同一流程（[RuleUpdateDialog]：回译差异、沿用参数、选择生效日、预览后确认），
/// 不自动更改。返回是否有机构完成了改用。[catalog] 仅供测试注入，平时联网读取官方目录。
Future<bool> showRuleSubmissionSwitchDialog(BuildContext context, Database db, RuleSubmissionSummary submission,
        {RulesUi? rules, OfficialCatalog? catalog}) async =>
    await showDialog<bool>(
        context: context,
        builder: (_) => _SwitchDialog(
            rules: rules ?? RulesUi.of(context, db), submission: submission, catalog: catalog)) ==
    true;

class _SwitchDialog extends StatefulWidget {
  const _SwitchDialog({required this.rules, required this.submission, this.catalog});
  final RulesUi rules;
  final RuleSubmissionSummary submission;
  final OfficialCatalog? catalog;
  @override
  State<_SwitchDialog> createState() => _SwitchDialogState();
}

class _SwitchDialogState extends State<_SwitchDialog> {
  OfficialCatalog? _catalog;
  String? _problem;
  bool _loading = true;
  bool _changed = false;
  final _done = <String>[];

  RuleSubmissionService get _service => RuleSubmissionService(widget.rules.db);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final injected = widget.catalog;
    final loaded = injected != null ? (catalog: injected, problem: null) : await widget.rules.loadCatalog();
    if (!mounted) return;
    setState(() {
      _catalog = loaded.catalog;
      _problem = loaded.problem;
      _loading = false;
    });
  }

  Future<void> _switch(RuleBindingInfo binding) async {
    final offer = _service.switchOffer(binding, widget.submission, _catalog!);
    if (offer == null) return;
    final applied = await showDialog<bool>(
      context: context,
      builder: (_) => RuleUpdateDialog(
          ui: widget.rules,
          offer: offer,
          grades: widget.rules.service.grades(binding.institutionId)),
    );
    if (applied == true && mounted) {
      setState(() {
        _changed = true;
        _done.add(binding.institutionName);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.submission;
    final candidates = _service.switchCandidates(s);
    final catalog = _catalog;
    final entry = catalog == null || s.officialPackageId == null ? null : catalog.latest(s.officialPackageId!);
    return AlertDialog(
      title: const Text('改用官方规则包'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _note(context,
                '你的投稿「${s.name}」${s.version} 已被采纳为官方规则包 ${s.officialPackageId}。改用后这些机构按官方规则包计算、'
                '接收官方更新；参数沿用现有设置，生效日期和金额变化会先预览，确认后才写入。不改用也可以，原来的规则照常使用。'),
            if (_loading) const LinearProgressIndicator(),
            if (!_loading && entry == null)
              _note(
                  context,
                  '暂时取不到官方规则包 ${s.officialPackageId}${_problem == null ? '' : '（$_problem）'}。'
                  '请联网后重试，或稍后在机构的「规则设置」中查看官方更新。',
                  error: true),
            for (final name in _done) _note(context, '机构「$name」已改用官方规则包'),
            if (candidates.isEmpty) _note(context, '没有仍在使用投稿规则包的机构。'),
            for (final b in candidates)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(b.institutionName),
                subtitle: Text('当前：${b.sourceLabel}'
                    '${entry == null ? '' : ' → 官方 · ${entry.name} ${entry.version}'}'),
                trailing: TextButton(
                    key: ValueKey('rule-submission-switch-institution-${b.institutionId}'),
                    onPressed: entry == null ? null : () => _switch(b),
                    child: const Text('改用')),
              ),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context, _changed), child: const Text('关闭'))],
    );
  }
}

