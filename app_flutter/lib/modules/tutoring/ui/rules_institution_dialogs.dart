import 'package:teacher_time_manager/official/salary/official_salary_write_policy.dart';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/official/cloud_workspace.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/salary_framework/custom_fields.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/custom_field_form.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rule_param_form.dart';

/// 规则界面共用的数据入口：本机库、官方规则缓存与（已登录时的）目录接口。
class RulesUi {
  RulesUi(this.db, this.client);
  final Database db;
  final CloudClient? client;

  static RulesUi of(BuildContext context, Database db) =>
      RulesUi(db, CloudAccountScope.clientOf(context));

  RulesInstitutionService get service => RulesInstitutionService(db);
  OfficialRulePackCache? get cache {
    final c = officialRuleCache;
    return c is OfficialRulePackCache ? c : null;
  }

  OfficialRuleSync? get sync {
    final c = cache;
    if (c == null) return null;
    return OfficialRuleSync(db, c, client == null ? null : OfficialCatalogClient(client!));
  }

  /// 联网读取目录；失败时退回本机上次的目录并给出原因。
  Future<({OfficialCatalog? catalog, String? problem})> loadCatalog() async {
    final s = sync;
    if (s == null) return (catalog: null, problem: '官方规则缓存未就绪');
    try {
      return (catalog: await s.refreshCatalog(), problem: null);
    } on OfficialCatalogUnavailable catch (e) {
      return (catalog: s.cache.readCatalog(), problem: e.message);
    }
  }

  Future<RuleTarget> officialTarget(OfficialPackageEntry entry) async {
    final s = sync;
    if (s == null) throw const AppException('官方规则缓存未就绪');
    try {
      final cached = await s.ensure(entry.id, entry.version);
      return RuleTarget(
          packageId: entry.id,
          version: entry.version,
          source: 'official',
          contentHash: cached.entry.contentHash,
          text: cached.content,
          params: const {});
    } on OfficialCatalogUnavailable catch (e) {
      throw AppException(e.message);
    } on FormatException catch (e) {
      throw AppException('官方规则包校验失败：${e.message}');
    }
  }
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

Widget _explainBox(BuildContext context, List<String> lines) => Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('计算说明（按当前参数）', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            for (final l in lines) Text(l),
          ],
        ),
      ),
    );

// ===================================================================== 新建 / 加入

/// 加入官方机构（[official] 为 true）或创建绑定规则包的自定义机构。返回新机构 ID。
Future<String?> showRulesInstitutionCreateDialog(BuildContext context, Database db,
        {required bool official}) =>
    showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CreateDialog(ui: RulesUi.of(context, db), official: official),
    );

class _CreateDialog extends StatefulWidget {
  const _CreateDialog({required this.ui, required this.official});
  final RulesUi ui;
  final bool official;
  @override
  State<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<_CreateDialog> {
  final _name = TextEditingController();
  final _paste = TextEditingController();
  OfficialCatalog? _catalog;
  String? _catalogProblem;
  bool _loading = true;
  bool _busy = false;
  String? _institutionId;
  OfficialPackageEntry? _entry;
  String _custom = 'official';
  RuleTarget? _target;
  RuleParamFormController? _form;
  List<RuleGrade> _grades = [];
  List<String>? _explain;
  String? _error;
  final _codeRequestId = 'institution-${DateTime.now().microsecondsSinceEpoch}';

  RulesInstitutionService get _service => widget.ui.service;

  @override
  void initState() {
    super.initState();
    if (!RulesInstitutionService.frameworkSupported) {
      _loading = false;
      return;
    }
    widget.ui.loadCatalog().then((r) {
      if (!mounted) return;
      setState(() {
        _catalog = r.catalog;
        _catalogProblem = r.problem;
        _loading = false;
        if (r.catalog == null && !widget.official) _custom = 'paste';
      });
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _paste.dispose();
    _form?.dispose();
    super.dispose();
  }

  List<OfficialInstitutionEntry> get _institutions => [
        for (final i in _catalog?.institutions ?? const <OfficialInstitutionEntry>[])
          if (i.status != 'retired' && _catalog!.packagesOf(i.id).isNotEmpty) i
      ];

  void _useTarget(RuleTarget target) {
    final decls = ruleParamDecls(target.text);
    _form?.dispose();
    _grades = RulesInstitutionService.defaultGrades(decls);
    _form = RuleParamFormController(decls, ruleParamsWithDefaults(decls, const {}), _grades);
    _target = target;
    _explain = null;
  }

  Future<void> _pickPackage(OfficialPackageEntry entry) async {
    setState(() {
      _entry = entry;
      _busy = true;
      _error = null;
      _target = null;
    });
    try {
      final target = await widget.ui.officialTarget(entry);
      if (!mounted) return;
      setState(() => _useTarget(target));
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _checkPasted() {
    setState(() {
      _error = null;
      _target = null;
    });
    try {
      final target = _service.importUserPackage(_paste.text);
      setState(() => _useTarget(target));
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  Map<String, Object?>? _params() {
    try {
      return _form!.values();
    } on FormatException catch (e) {
      setState(() => _error = userErrorMessage(e));
      return null;
    }
  }

  void _showExplain() {
    final params = _params();
    if (params == null) return;
    try {
      setState(() {
        _explain = _service.explain(_target!.text, params, _grades);
        _error = null;
      });
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  Future<void> _create() async {
    final params = _params();
    final target = _target;
    if (params == null || target == null) return;
    final client = widget.ui.client;
    if (client == null || client.token == null) {
      setState(() => _error = '请登录并联网后再新建机构，机构编号由服务器分配');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final assigned = await client.request('POST', '/v1/institution-codes', {
        'requestId': _codeRequestId,
        'name': _name.text.trim(),
      });
      if (!mounted) return;
      final id = _service.createInstitution(
        id: assigned['instanceId'] as String,
        publicCode: assigned['code'] as String,
        name: _name.text,
        officialInstitutionId: widget.official ? _institutionId : null,
        target: RuleTarget(
            packageId: target.packageId,
            version: target.version,
            source: target.source,
            contentHash: target.contentHash,
            text: target.text,
            params: params),
        grades: _grades,
      );
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final readOnly = _service.readOnly;
    final supported = RulesInstitutionService.frameworkSupported;
    final target = _target;
    return AlertDialog(
      title: Text(widget.official ? '从官方目录加入机构' : '新建自定义机构'),
      content: SizedBox(
        width: 640,
        child: !supported
            ? _note(context, rulesUnsupportedReason, error: true)
            : _loading
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_service.readOnlyMessage case final blocked?)
                      _note(context, blocked, error: true),
                    if (_catalogProblem != null)
                      _note(context,
                          '$_catalogProblem${_catalog != null ? '（显示本机上次获取的目录）' : ''}',
                          error: _catalog == null),
                    if (widget.official) ..._officialPicker(context) else ..._customPicker(context),
                    if (_busy) const LinearProgressIndicator(),
                    if (target != null) ...[
                      const Divider(height: 24),
                      Text(
                          '规则来源：${target.source == 'official' ? '官方' : '非官方'} · '
                          '${rulePackageName(target.text)} ${target.version}',
                          style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 8),
                      Text('年级（由你在机构中增删，规则包只决定每个年级要填哪些价格）',
                          style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 4),
                      RuleGradeListEditor(
                          grades: _grades,
                          enabled: !readOnly,
                          onChanged: (g) => setState(() {
                                _grades = g;
                                _form!.setGrades(g);
                              })),
                      const SizedBox(height: 12),
                      Text('参数（已按目录默认值预填，可全部修改）',
                          style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 8),
                      RuleParamForm(controller: _form!, enabled: !readOnly),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                            onPressed: _showExplain,
                            icon: const Icon(Icons.article_outlined),
                            label: const Text('查看计算说明')),
                      ),
                      if (_explain != null) _explainBox(context, _explain!),
                      const SizedBox(height: 8),
                      _note(context, '创建后从本月 1 日起按此规则计薪。'),
                    ],
                    if (_error != null) _note(context, _error!, error: true),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: target == null || readOnly || _busy || !supported ? null : _create,
          child: Text(widget.official ? '加入' : '创建'),
        ),
      ],
    );
  }

  List<Widget> _officialPicker(BuildContext context) {
    final institutions = _institutions;
    if (_catalog == null) {
      return [_note(context, '官方规则目录暂不可用，暂时不能加入官方机构。可以改为新建自定义机构并粘贴规则包。')];
    }
    if (institutions.isEmpty) return [_note(context, '官方目录中暂时没有可加入的机构。')];
    final packages = _institutionId == null
        ? const <OfficialPackageEntry>[]
        : _catalog!.packagesOf(_institutionId!);
    return [
      DropdownButtonFormField<String>(
        key: const ValueKey('official-institution'),
        initialValue: _institutionId,
        decoration: const InputDecoration(labelText: '官方机构', border: OutlineInputBorder()),
        items: [
          for (final i in institutions) DropdownMenuItem(value: i.id, child: Text(i.name)),
        ],
        onChanged: (v) {
          final inst = institutions.firstWhere((i) => i.id == v);
          setState(() {
            _institutionId = v;
            _name.text = inst.name;
            _entry = null;
            _target = null;
          });
          final list = _catalog!.packagesOf(v!);
          if (list.length == 1) _pickPackage(list.first);
        },
      ),
      const SizedBox(height: 8),
      if (packages.length > 1)
        DropdownButtonFormField<String>(
          initialValue: _entry?.id,
          decoration: const InputDecoration(labelText: '规则包', border: OutlineInputBorder()),
          items: [
            for (final p in packages)
              DropdownMenuItem(value: p.id, child: Text('${p.name} ${p.version}')),
          ],
          onChanged: (v) => _pickPackage(packages.firstWhere((p) => p.id == v)),
        ),
      if (_institutionId != null) ...[
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: '在本软件中显示的名称', border: OutlineInputBorder()),
        ),
      ],
    ];
  }

  List<Widget> _customPicker(BuildContext context) {
    final generic = _catalog?.packages == null
        ? const <OfficialPackageEntry>[]
        : [
            for (final id in {for (final p in _catalog!.packages) p.id}) _catalog!.latest(id)!
          ];
    return [
      TextField(
        key: const ValueKey('custom-name'),
        controller: _name,
        decoration: const InputDecoration(labelText: '机构名称', border: OutlineInputBorder()),
      ),
      const SizedBox(height: 8),
      SegmentedButton<String>(
        segments: [
          ButtonSegment(
              value: 'official', label: const Text('使用官方规则包'), enabled: generic.isNotEmpty),
          const ButtonSegment(value: 'paste', label: Text('粘贴规则包')),
        ],
        selected: {_custom},
        onSelectionChanged: (s) => setState(() {
          _custom = s.first;
          _target = null;
          _entry = null;
        }),
      ),
      const SizedBox(height: 8),
      if (_custom == 'official')
        DropdownButtonFormField<String>(
          initialValue: _entry?.id,
          decoration: const InputDecoration(labelText: '规则包', border: OutlineInputBorder()),
          items: [
            for (final p in generic)
              DropdownMenuItem(value: p.id, child: Text('${p.name} ${p.version}')),
          ],
          onChanged: (v) => _pickPackage(generic.firstWhere((p) => p.id == v)),
        )
      else ...[
        TextField(
          key: const ValueKey('paste-package'),
          controller: _paste,
          minLines: 4,
          maxLines: 10,
          decoration: const InputDecoration(
              labelText: '规则包内容（.ttmrule 的 JSON 文本）',
              hintText: '粘贴后点「检查规则包」：通过格式、测试样例和中文回译检查才能使用',
              border: OutlineInputBorder()),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
              onPressed: _checkPasted,
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('检查规则包')),
        ),
      ],
    ];
  }
}

// ===================================================================== 变更预览

Future<bool> _confirmPreview(BuildContext context, RulesChangePreview preview,
    {required String title, required String confirmLabel}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('单节课与延迟权益：${preview.sessionFrom} 起按新规则计算'),
              if (preview.replacedLaterEvents > 0)
                const Text('本月起的新配置也会取代后续已有配置，停止计薪的边界保留。原修订与已确认账本保留。'),
              Text(preview.hasPeriod
                  ? '期间汇总：${preview.periodFrom} 起按新规则计算（当前期间仍按期初规则）'
                  : '期间汇总：本规则没有期间阶段'),
              const SizedBox(height: 8),
              Text(
                  preview.sessions.isEmpty && preview.periods.isEmpty
                      ? '已记课次的金额不变。'
                      : '已记课次在副本上重算后，合计变化 ${formatFen(preview.deltaFen)}：',
                  style: Theme.of(context).textTheme.titleSmall),
              for (final d in preview.sessions.take(60))
                Text('${d.date} ${d.student}：${formatFen(d.beforeFen)} → ${formatFen(d.afterFen)}'
                    '${d.settled ? '（已结算，不自动改变，将生成待确认调整）' : ''}'),
              if (preview.sessions.length > 60) Text('……另有 ${preview.sessions.length - 60} 节'),
              for (final d in preview.periods)
                Text('${d.periodKey} ${d.label}：${formatFen(d.beforeFen)} → ${formatFen(d.afterFen)}'
                    '${d.locked ? '（已锁定，不自动改变，将生成待确认调整）' : ''}'),
              if (preview.settledCount > 0)
                _note(context, '已结算、已锁定的金额不会被改写，服务器复算后会给出待确认的调整记录。'),
              _note(context, '金额为本机预览，联网同步后以服务器复算结果为准。'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('返回修改')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(confirmLabel)),
      ],
    ),
  );
  return ok == true;
}

// ===================================================================== 机构规则设置

Future<void> showRulesInstitutionSettings(
        BuildContext context, Database db, String institutionId) =>
    showDialog<void>(
      context: context,
      builder: (_) => RulesInstitutionSettingsDialog(
          ui: RulesUi.of(context, db), institutionId: institutionId),
    );

class RulesInstitutionSettingsDialog extends StatefulWidget {
  const RulesInstitutionSettingsDialog(
      {super.key, required this.ui, required this.institutionId});
  final RulesUi ui;
  final String institutionId;
  @override
  State<RulesInstitutionSettingsDialog> createState() => _SettingsState();
}

class _SettingsState extends State<RulesInstitutionSettingsDialog> {
  RuleBindingInfo? _binding;
  RuleParamFormController? _form;
  CustomFieldOwnerEditor? _institutionFields;
  int _pendingFields = 0;
  List<String> _periodKeys = const [];
  Map<String, Object?>? _initialValues;
  List<RuleGrade> _grades = [];
  var _choice = RuleEffectiveChoice.monthStart;
  bool _onlyPeriod = false;
  List<String>? _explain;
  RuleUpdateOffer? _offer;
  String? _error;
  String? _info;
  bool _busy = false;

  RulesInstitutionService get _service => widget.ui.service;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _form?.dispose();
    _institutionFields?.dispose();
    super.dispose();
  }

  void _loadFields(RuleBindingInfo? b) {
    _institutionFields?.dispose();
    _institutionFields = null;
    _pendingFields = 0;
    _periodKeys = const [];
    if (b?.text == null || !CustomFieldService(widget.ui.db).supported) return;
    _institutionFields = CustomFieldOwnerEditor.forInstitution(
        widget.ui.db, widget.institutionId, 'institution', widget.institutionId);
    final scope = CustomFieldService(widget.ui.db).institutionScope(widget.institutionId);
    _pendingFields = scope == null ? 0 : CustomFieldService(widget.ui.db).pendingMigrations(scope).length;
    if (customFieldDecls(b!.text!).any((d) => d.owner == 'period')) {
      _periodKeys = rulePeriodKeys(b.text!, _service.rules.today, _service.rules.accountTimezone);
    }
  }

  Future<void> _migrateFields() async {
    final scope = CustomFieldService(widget.ui.db).institutionScope(widget.institutionId);
    if (scope == null) return;
    final n = await showCustomFieldMigrationDialog(context, widget.ui.db, scope);
    if (!mounted) return;
    setState(() {
      if (n > 0) _info = '已确认 $n 项字段映射';
      _loadFields(_binding);
    });
  }

  void _saveInstitutionFields() {
    try {
      _institutionFields!.save(widget.institutionId);
      setState(() {
        _info = '已保存机构字段';
        _error = null;
      });
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  Future<void> _editPeriodFields(String key) async {
    final saved = await showCustomFieldsDialog(context, widget.ui.db,
        ownerType: 'period',
        ownerId: '${widget.institutionId}|$key',
        title: '${_binding!.institutionName} · $key 期间字段',
        institutionId: widget.institutionId);
    if (saved && mounted) setState(() => _info = '已保存 $key 期间字段');
  }

  List<Widget> _fieldsSection(BuildContext context, bool readOnly) {
    final fields = _institutionFields;
    if (fields == null && _pendingFields == 0 && _periodKeys.isEmpty) return const [];
    return [
      const Divider(height: 24),
      Text('规则字段（由规则包声明）', style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      if (_pendingFields > 0)
        Card(
          color: Theme.of(context).colorScheme.errorContainer,
          child: ListTile(
            title: Text('$_pendingFields 项自定义字段需要迁移'),
            subtitle: const Text('字段改了类型、版本或换了规则包：逐项映射前，相关的课暂停计算，旧值保留。'),
            trailing: TextButton(onPressed: readOnly ? null : _migrateFields, child: const Text('逐项映射')),
          ),
        ),
      if (fields != null) ...[
        CustomFieldForm(controller: fields.controller, enabled: !readOnly, title: '机构字段'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(onPressed: readOnly ? null : _saveInstitutionFields, child: const Text('保存机构字段')),
        ),
      ],
      if (_periodKeys.isNotEmpty)
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Text('期间字段：'),
          for (final k in _periodKeys)
            OutlinedButton(onPressed: readOnly ? null : () => _editPeriodFields(k), child: Text(k)),
        ]),
    ];
  }

  void _load() {
    final b = _service.binding(widget.institutionId);
    _form?.removeListener(_formChanged);
    _form?.dispose();
    _form = null;
    _initialValues = null;
    _binding = b;
    _loadFields(b);
    _grades = _service.grades(widget.institutionId);
    if (b != null && b.text != null) {
      final decls = ruleParamDecls(b.text!);
      _form = RuleParamFormController(decls, ruleParamsWithDefaults(decls, b.params), _grades)
        ..addListener(_formChanged);
      try {
        _explain = _service.explain(b.text!, b.params, _grades);
      } catch (e) {
        _explain = ['（计算说明生成失败：${_message(e)}）'];
      }
    }
    final cache = widget.ui.cache;
    final offers = _service.updateOffers(
        cache?.readCatalog(), cache?.readAssignments() ?? const []);
    _offer = offers.where((o) => o.binding.institutionId == widget.institutionId).firstOrNull;
    _formChanged();
  }

  void _formChanged() {
    final b = _binding;
    var only = false;
    if (b?.text != null && _form != null) {
      try {
        // 与打开时的表单比较：只看用户这次改了什么。
        _initialValues ??= _form!.values();
        only = ruleChangeOnlyAffectsPeriod(b!.text!, _initialValues!, _form!.values());
      } catch (_) {}
    }
    if (only != _onlyPeriod || (only && _choice == RuleEffectiveChoice.today)) {
      setState(() {
        _onlyPeriod = only;
        if (only) _choice = RuleEffectiveChoice.monthStart;
      });
    }
  }

  Future<void> _refreshRules() async {
    final s = widget.ui.sync;
    if (s == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final report = await s.syncReferenced();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _info = [
        if (report.catalogProblem != null) report.catalogProblem!,
        if (report.downloaded.isNotEmpty) '已下载 ${report.downloaded.join('、')}',
        for (final e in report.failed.entries) '${e.key}：${e.value}',
        if (report.catalogProblem == null && report.downloaded.isEmpty && report.failed.isEmpty)
          '规则缓存已是最新',
      ].join('；');
      _load();
    });
  }

  RuleTarget _targetWith(Map<String, Object?> params) {
    final b = _binding!;
    return RuleTarget(
        packageId: b.packageId,
        version: b.version,
        source: b.official ? 'official' : 'user',
        contentHash: b.revision!['content_hash'] as String,
        text: b.text!,
        params: params);
  }

  Future<void> _save() async {
    final Map<String, Object?> params;
    try {
      params = _form!.values();
      _service.validateParams(_binding!.text!, params);
    } catch (e) {
      setState(() => _error = _message(e));
      return;
    }
    final target = _targetWith(params);
    await _previewAndApply(target, _choice, reason: '修改参数');
  }

  Future<void> _previewAndApply(RuleTarget target, RuleEffectiveChoice choice,
      {String? requiredMonth, required String reason, String title = '确认规则修改'}) async {
    try {
      final grades = _grades;
      _service.validateGradeCoverage(target.text, target.params, grades);
      final preview = _service.preview(
          institutionId: widget.institutionId,
          target: target,
          choice: choice,
          requiredMonth: requiredMonth);
      if (!mounted) return;
      if (!await _confirmPreview(context, preview, title: title, confirmLabel: '确认保存')) return;
      _service.apply(
          grades: grades,
          institutionId: widget.institutionId,
          target: target,
          choice: choice,
          requiredMonth: requiredMonth,
          reason: reason);
      setState(() {
        _info = '已生成新的规则修订：单节课 ${preview.sessionFrom} 起'
            '${preview.hasPeriod ? '，期间 ${preview.periodFrom} 起' : ''}';
        _error = null;
        _load();
      });
      if (_pendingFields > 0) await _migrateFields();
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  Future<void> _copyAsUser() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('另存为自制规则包'),
        content: const Text('将当前规则和参数另存为独立的自制规则包。当前机构继续使用官方规则，'
            '官方身份与更新不变；副本可在规则包管理中单独使用。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('另存')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final params = _form!.values();
      _service.copyAsUserPackage(_binding!.text!, params);
      if(mounted) { setState((){
        _info='已另存为独立的自制规则包，可在“我的规则包”中使用。当前机构仍使用官方规则。';
        _error=null;
      }); }
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  Future<void> _openUpdate() async {
    final offer = _offer;
    if (offer == null) return;
    final applied = await showDialog<bool>(
      context: context,
      builder: (_) => RuleUpdateDialog(ui: widget.ui, offer: offer, grades: _grades),
    );
    if (applied == true && mounted) {
      setState(_load);
      if (_pendingFields > 0) await _migrateFields();
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = _binding;
    final theme = Theme.of(context);
    final readOnly = _service.readOnly;
    if (b == null) {
      return AlertDialog(content: const Text('机构不存在'), actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ]);
    }
    String? dates;
    if (b.text != null) {
      try {
        final d = _service.rules.effectiveDates(b.text!, _choice, DateTime.now());
        dates = '单节课与延迟权益：${d.sessionFrom} 起；'
            '${d.hasPeriod ? '期间汇总：${d.periodFrom} 起' : '本规则没有期间阶段'}';
      } catch (_) {}
    }
    return AlertDialog(
      title: Text(
          '${b.institutionName}${b.publicCode.isEmpty ? '' : ' ${b.publicCode}'} · 计薪规则'),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('规则来源：${b.sourceLabel}', style: theme.textTheme.titleSmall),
              if (!b.official) _note(context, '非官方规则：由你自己维护，不接收官方更新。'),
              if (b.scheduled.isNotEmpty)
                _note(context,
                    '已安排的新规则：${[for (final e in b.scheduled.entries) '${_stageName(e.key)} ${e.value} 起'].join('；')}'),
              if (_service.readOnlyMessage case final blocked?)
                _note(context, blocked, error: true),
              if (!b.available) ...[
                _note(context,
                    '规则未就绪：${b.problem}。在补齐前，这家机构的课次不能新增、修改或删除，只显示已确认金额。',
                    error: true),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    onPressed: _busy ? null : _refreshRules,
                    icon: const Icon(Icons.cloud_download_outlined),
                    label: const Text('联网补齐规则'),
                  ),
                ),
              ],
              if (_offer != null)
                Card(
                  color: _offer!.required
                      ? theme.colorScheme.errorContainer
                      : theme.colorScheme.secondaryContainer,
                  child: ListTile(
                    title: Text('官方规则有新版本 ${_offer!.entry.version}'
                        '（${_offer!.required ? '必须更新' : '可选更新'}）'),
                    subtitle: Text(_offer!.required
                        ? '确认更新前，这家机构暂停记课。${_offer!.effectiveMonth == null ? '' : '生效月份：${_offer!.effectiveMonth}（服务器分配）'}'
                        : '可以查看更新说明和规则差异后决定是否更新。'),
                    trailing: TextButton(onPressed: _openUpdate, child: const Text('查看更新')),
                  ),
                ),
              if (_busy) const LinearProgressIndicator(),
              if (_explain != null) ...[
                const SizedBox(height: 8),
                _explainBox(context, _explain!),
              ],
              if (_form != null) ...[
                const Divider(height: 24),
                Text('年级', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                RuleGradeListEditor(
                    grades: _grades,
                    enabled: !readOnly,
                    onChanged: (g) => setState(() {
                          _grades = g;
                          _form!.setGrades(g);
                        })),
                const SizedBox(height: 12),
                Text('参数（官方规则的全部数字、开关、档位都可修改）', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                RuleParamForm(controller: _form!, enabled: !readOnly),
                const SizedBox(height: 8),
                Text('修改从何时生效', style: theme.textTheme.titleSmall),
                RadioGroup<RuleEffectiveChoice>(
                  groupValue: _choice,
                  onChanged: (v) => setState(() => _choice = v ?? _choice),
                  child: Column(children: [
                    const RadioListTile(
                      contentPadding: EdgeInsets.zero,
                      value: RuleEffectiveChoice.monthStart,
                      title: Text('从本月 1 日起（默认）'),
                    ),
                    RadioListTile(
                      contentPadding: EdgeInsets.zero,
                      value: RuleEffectiveChoice.today,
                      enabled: !_onlyPeriod,
                      title: const Text('从今天起'),
                      subtitle: _onlyPeriod
                          ? const Text('这次只改了期间汇总的参数，期间规则必须整期生效，不能从今天起')
                          : null,
                    ),
                  ]),
                ),
                if (dates != null) _note(context, dates),
              ],
              ..._fieldsSection(context, readOnly),
              if (_info != null) _note(context, _info!),
              if (_error != null) _note(context, _error!, error: true),
            ],
          ),
        ),
      ),
      actions: [
        if (b.official && b.available)
          TextButton(
              onPressed: readOnly ? null : _copyAsUser, child: const Text('另存为自制规则包')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
        if (_form != null)
          FilledButton(
              onPressed: readOnly ? null : _save, child: const Text('预览差异并保存')),
      ],
    );
  }
}

String _stageName(String stage) => switch (stage) {
      'session' => '单节课',
      'obligation' => '延迟权益',
      _ => '期间汇总',
    };

// ===================================================================== 官方更新

class RuleUpdateDialog extends StatefulWidget {
  const RuleUpdateDialog(
      {super.key, required this.ui, required this.offer, required this.grades});
  final RulesUi ui;
  final RuleUpdateOffer offer;
  final List<RuleGrade> grades;
  @override
  State<RuleUpdateDialog> createState() => _UpdateState();
}

class _UpdateState extends State<RuleUpdateDialog> {
  RuleTarget? _target;
  RuleParamFormController? _form;
  List<String> _added = [], _removed = [], _newParams = [];
  String _notes = '';
  var _choice = RuleEffectiveChoice.monthStart;
  String? _error;
  bool _loading = true;

  RulesInstitutionService get _service => widget.ui.service;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void dispose() {
    _form?.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    try {
      final target = await widget.ui.officialTarget(widget.offer.entry);
      final old = widget.offer.binding;
      final before = old.text == null ? <String>[] : _service.translate(old.text!);
      final after = _service.translate(target.text);
      final decls = ruleParamDecls(target.text);
      final oldKeys = old.text == null
          ? <String>{}
          : {for (final d in ruleParamDecls(old.text!)) d.key};
      final value = parseJson(target.text) as Map;
      if (!mounted) return;
      setState(() {
        _target = target;
        _notes = value['description'] as String? ?? '';
        _removed = [for (final l in before) if (!after.contains(l)) l];
        _added = [for (final l in after) if (!before.contains(l)) l];
        _newParams = [for (final d in decls) if (!oldKeys.contains(d.key)) d.label];
        _form = RuleParamFormController(
            decls,
            ruleParamsForDecls(decls, ruleParamsWithDefaults(decls, old.params)),
            widget.grades);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _message(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _apply() async {
    final offer = widget.offer;
    try {
      final params = _form!.values();
      final t = _target!;
      final target = RuleTarget(
          packageId: t.packageId,
          version: t.version,
          source: 'official',
          contentHash: t.contentHash,
          text: t.text,
          params: params);
      _service.validateParams(t.text, params);
      final choice = offer.required ? RuleEffectiveChoice.requiredMonth : _choice;
      final preview = _service.preview(
          institutionId: offer.binding.institutionId,
          target: target,
          choice: choice,
          requiredMonth: offer.effectiveMonth);
      if (!mounted) return;
      if (!await _confirmPreview(context, preview,
          title: '确认更新到 ${t.version}', confirmLabel: '确认更新')) {
        return;
      }
      _service.apply(
          institutionId: offer.binding.institutionId,
          target: target,
          choice: choice,
          requiredMonth: offer.effectiveMonth,
          reason: offer.required ? '必须更新' : '可选更新');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final offer = widget.offer;
    final readOnly = _service.readOnly;
    final waitingMonth = offer.required && offer.effectiveMonth == null;
    return AlertDialog(
      title: Text('${offer.binding.institutionName}：更新到 ${offer.entry.version}'
          '（${offer.required ? '必须更新' : '可选更新'}）'),
      content: SizedBox(
        width: 640,
        child: _loading
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_service.readOnlyMessage case final blocked?)
                      _note(context, blocked, error: true),
                    Text('当前：${offer.binding.sourceLabel}'),
                    if (_notes.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text('更新说明', style: Theme.of(context).textTheme.titleSmall),
                      Text(_notes),
                    ],
                    if (_target != null) ...[
                      const SizedBox(height: 8),
                      Text('规则差异（中文回译）', style: Theme.of(context).textTheme.titleSmall),
                      if (_removed.isEmpty && _added.isEmpty) const Text('回译文字没有变化。'),
                      for (final l in _removed) Text('－ $l'),
                      for (final l in _added) Text('＋ $l'),
                      if (_newParams.isNotEmpty)
                        _note(context, '新版本新增参数（已用目录默认值预填，请确认）：${_newParams.join('、')}'),
                      const SizedBox(height: 8),
                      RuleParamForm(controller: _form!, enabled: !readOnly),
                      const SizedBox(height: 8),
                      if (offer.required)
                        _note(
                            context,
                            waitingMonth
                                ? '必须更新的生效月份由服务器分配，请联网后再确认。'
                                : '生效月份：${offer.effectiveMonth}（服务器分配，单节课从该月 1 日起，期间汇总从其后第一个完整期间起）。')
                      else
                        RadioGroup<RuleEffectiveChoice>(
                          groupValue: _choice,
                          onChanged: (v) => setState(() => _choice = v ?? _choice),
                          child: const Column(children: [
                            RadioListTile(
                                contentPadding: EdgeInsets.zero,
                                value: RuleEffectiveChoice.monthStart,
                                title: Text('从本月 1 日起（默认）')),
                            RadioListTile(
                                contentPadding: EdgeInsets.zero,
                                value: RuleEffectiveChoice.today,
                                title: Text('从今天起')),
                          ]),
                        ),
                    ],
                    if (_error != null) _note(context, _error!, error: true),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(offer.required ? '稍后确认（暂停记课）' : '暂不更新')),
        FilledButton(
          onPressed: _target == null || readOnly || waitingMonth ? null : _apply,
          child: Text(offer.required ? '预览并确认' : '预览并更新'),
        ),
      ],
    );
  }
}

// ===================================================================== 新账号引导

/// 首次录入学生或课次前：没有任何可见机构时，要求先加入官方机构或创建绑定规则包的自定义机构。
/// 已有机构的账号（含全部旧算法机构）直接返回 true，不出现任何提示。
Future<bool> ensureRulesOnboarding(BuildContext context, Database db) async {
  if (!RulesInstitutionService.needsOnboarding(db)) return true;
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('先选择机构与计薪规则'),
      content: const SizedBox(
        width: 420,
        child: Text('录入第一位学生或第一节课之前，请先从官方目录加入你任教的机构，'
            '或新建自定义机构并绑定一份通过检查的规则包。之后课时费都按机构的规则计算。'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        TextButton(
            onPressed: () => Navigator.pop(context, 'custom'), child: const Text('新建自定义机构')),
        FilledButton(
            onPressed: () => Navigator.pop(context, 'official'), child: const Text('加入官方机构')),
      ],
    ),
  );
  if (choice == null || !context.mounted) return false;
  await showRulesInstitutionCreateDialog(context, db, official: choice == 'official');
  return !RulesInstitutionService.needsOnboarding(db);
}

/// 新增学生前：必须已有可见、有效且已绑定计薪规则的规则机构。
/// 没有可用机构时引导创建或加入；服务器无法确认规则框架时只提示，不回退旧机构。
Future<bool> ensureCanAddStudent(BuildContext context, Database db) async {
  bool ready() => RulesInstitutionService.usableForNewStudents(AgendaRepository(db, salaryWritePolicy: OfficialSalaryWritePolicy(db))).isNotEmpty;
  if (ready()) return true;
  if (!RulesInstitutionService.frameworkSupported) {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('暂时不能添加学生'),
        content: const Text(rulesInstitutionUnconfirmedMessage),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('知道了')),
        ],
      ),
    );
    return false;
  }
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('先绑定计薪规则'),
      content: const SizedBox(
        width: 420,
        child: Text(newStudentNeedsRulesInstitutionMessage),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        TextButton(
            onPressed: () => Navigator.pop(context, 'custom'), child: const Text('新建自定义机构')),
        FilledButton(
            onPressed: () => Navigator.pop(context, 'official'), child: const Text('加入官方机构')),
      ],
    ),
  );
  if (choice == null || !context.mounted) return false;
  await showRulesInstitutionCreateDialog(context, db, official: choice == 'official');
  return ready();
}

// ===================================================================== 薪资明细中的来源与说明

/// 薪资明细中显示各规则模式机构的规则来源（名称、版本、官方 / 非官方）与按当前参数的中文说明。
/// 没有规则模式机构时不显示任何内容。
class RulesSourcesSection extends StatelessWidget {
  const RulesSourcesSection({super.key, required this.db});
  final Database db;

  @override
  Widget build(BuildContext context) {
    final service = RulesInstitutionService(db);
    final bindings = service.bindings();
    if (bindings.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        Text('计薪规则来源', style: Theme.of(context).textTheme.titleSmall),
        for (final b in bindings)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('${b.institutionName}：${b.sourceLabel}'),
            subtitle: b.available ? null : Text('规则未就绪：${b.problem}'),
            children: [
              if (b.available)
                for (final l in _safeExplain(service, b)) Align(
                    alignment: Alignment.centerLeft, child: Text(l)),
            ],
          ),
      ],
    );
  }

  static List<String> _safeExplain(RulesInstitutionService service, RuleBindingInfo b) {
    try {
      return service.explain(b.text!, b.params, service.grades(b.institutionId));
    } catch (e) {
      return ['（计算说明生成失败：${_message(e)}）'];
    }
  }
}

