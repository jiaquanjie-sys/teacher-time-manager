import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/domain/salary_framework/custom_fields.dart';
import 'package:teacher_time_manager/domain/salary_framework/official_rule_cache.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_groups.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/custom_field_form.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rule_param_form.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/salary_diff_view.dart';

String _message(Object error) => userErrorMessage(error);

Widget _note(BuildContext context, String text, {bool error = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text,
          style: TextStyle(
              color: error ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.onSurfaceVariant)),
    );

/// 计薪组管理（方案第六节第五部分，D32）：新建计薪组、加入/移出机构条目、绑定组级规则、组级期间字段。
/// 服务器没有声明规则框架时只显示原因（D55）。
Future<void> showSalaryGroupsDialog(BuildContext context, Database db) =>
    showDialog<void>(context: context, builder: (_) => SalaryGroupsDialog(db: db));

class SalaryGroupsDialog extends StatefulWidget {
  const SalaryGroupsDialog({super.key, required this.db});
  final Database db;
  @override
  State<SalaryGroupsDialog> createState() => _SalaryGroupsState();
}

class _SalaryGroupsState extends State<SalaryGroupsDialog> {
  final _name = TextEditingController();
  String? _error;

  SalaryGroupService get _service => SalaryGroupService(widget.db);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    try {
      final id = _service.create(_name.text);
      _name.clear();
      setState(() => _error = null);
      _open(id);
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  Future<void> _open(String groupId) async {
    await showDialog<void>(
        context: context, builder: (_) => SalaryGroupDetailDialog(db: widget.db, groupId: groupId));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final supported = RulesInstitutionService.frameworkSupported;
    final groups = supported ? _service.groups() : const <SalaryGroupInfo>[];
    return AlertDialog(
      title: const Text('计薪组'),
      content: SizedBox(
        width: 560,
        child: !supported
            ? _note(context, rulesUnsupportedReason, error: true)
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _note(context,
                        '多个机构条目需要合并计薪时（例如「文小星 · 一对一」与「文小星 · 班课」），把它们加入同一个计薪组，'
                        '由组级规则读取组内全部课次计算组级明细；每条组级明细只由计薪组发放一次。'),
                    if (groups.isEmpty) const Text('还没有计薪组。'),
                    for (final g in groups)
                      Card.outlined(
                        child: ListTile(
                          title: Text(g.name),
                          subtitle: Text('${g.sourceLabel}\n成员：'
                              '${g.members.isEmpty ? '无' : g.members.values.join('、')}'),
                          isThreeLine: true,
                          trailing: TextButton(onPressed: () => _open(g.id), child: const Text('管理')),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('new-group-name'),
                          controller: _name,
                          decoration: const InputDecoration(
                              labelText: '新计薪组名称（例如 文小星主合同）', border: OutlineInputBorder(), isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: _create, child: const Text('新建计薪组')),
                    ]),
                    if (_error != null) _note(context, _error!, error: true),
                  ],
                ),
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭'))],
    );
  }
}

class SalaryGroupDetailDialog extends StatefulWidget {
  const SalaryGroupDetailDialog({super.key, required this.db, required this.groupId});
  final Database db;
  final String groupId;
  @override
  State<SalaryGroupDetailDialog> createState() => _GroupDetailState();
}

class _GroupDetailState extends State<SalaryGroupDetailDialog> {
  late final _name = TextEditingController(text: _service.group(widget.groupId)?.name ?? '');
  String? _joinId;
  var _choice = RuleEffectiveChoice.monthStart;
  String? _error;
  String? _info;

  SalaryGroupService get _service => SalaryGroupService(widget.db);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Map<String, String> get _institutionNames => {
        for (final r in widget.db.select('SELECT id, name FROM salary_institutions')) r['id'] as String: r['name'] as String
      };

  Future<void> _changeMembership(String institutionId, bool join) async {
    try {
      final preview = _service.previewMembership(
          groupId: widget.groupId, institutionId: institutionId, join: join, choice: _choice);
      if (!mounted) return;
      final name = _institutionNames[institutionId] ?? institutionId;
      final ok = await confirmSalaryDiff(context,
          title: join ? '确认把「$name」加入计薪组' : '确认把「$name」移出计薪组',
          diff: preview.diff,
          institutionNames: _institutionNames,
          header: [
            '${preview.effectiveFrom} 起${join ? '加入' : '移出'}，以前的课和期间仍按原归属计算。',
            if (preview.note != null) preview.note!,
          ],
          confirmLabel: join ? '确认加入' : '确认移出');
      if (!ok) return;
      _service.changeMembership(groupId: widget.groupId, institutionId: institutionId, join: join, choice: _choice);
      setState(() {
        _joinId = null;
        _error = null;
        _info = '已记录：$name ${preview.effectiveFrom} 起${join ? '加入' : '移出'}';
      });
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  Future<void> _bindRule(SalaryGroupInfo group) async {
    final bound = await showDialog<bool>(
        context: context,
        builder: (_) => _GroupRuleDialog(ui: RulesUi.of(context, widget.db), group: group));
    if (bound != true || !mounted) return;
    setState(() => _info = '已生成新的组级规则修订');
    await _migrateFields();
  }

  Future<void> _migrateFields() async {
    final scope = CustomFieldService(widget.db).groupScope(widget.groupId);
    if (scope == null) return;
    final n = await showCustomFieldMigrationDialog(context, widget.db, scope);
    if (n > 0 && mounted) setState(() => _info = '已确认 $n 项字段映射');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final group = _service.group(widget.groupId);
    if (group == null) {
      return AlertDialog(content: const Text('计薪组不存在'), actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ]);
    }
    final candidates = [for (final c in _service.candidates()) if (c.groupId == null && !group.members.containsKey(c.id)) c];
    final scope = CustomFieldService(widget.db).groupScope(widget.groupId);
    final pending = scope == null ? 0 : CustomFieldService(widget.db).pendingMigrations(scope).length;
    final periodKeys = group.text != null && customFieldDecls(group.text!).any((d) => d.owner == 'period')
        ? rulePeriodKeys(group.text!, _service.rules.today, _service.rules.accountTimezone)
        : const <String>[];
    final readOnly = RulesInstitutionService(widget.db).readOnly;
    return AlertDialog(
      title: Text('计薪组 · ${group.name}'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: TextField(
                      controller: _name,
                      decoration: const InputDecoration(labelText: '名称', border: OutlineInputBorder(), isDense: true)),
                ),
                TextButton(
                    onPressed: readOnly
                        ? null
                        : () {
                            try {
                              _service.rename(widget.groupId, _name.text);
                              setState(() => _info = '已改名');
                            } catch (e) {
                              setState(() => _error = _message(e));
                            }
                          },
                    child: const Text('改名')),
              ]),
              const Divider(height: 24),
              Text('组级规则：${group.sourceLabel}', style: theme.textTheme.titleSmall),
              _note(context, '组级规则只计算期间明细，读取组内全部机构的课次（period.groupLessons）；单节课仍按各机构自己的规则计价。'),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonal(
                    onPressed: readOnly ? null : () => _bindRule(group),
                    child: Text(group.bound ? '修改组级规则或参数' : '绑定组级规则')),
              ),
              if (pending > 0)
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: ListTile(
                    title: Text('$pending 项自定义字段需要迁移'),
                    trailing: TextButton(onPressed: readOnly ? null : _migrateFields, child: const Text('逐项映射')),
                  ),
                ),
              if (periodKeys.isNotEmpty)
                Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  const Text('组级期间字段：'),
                  for (final k in periodKeys)
                    OutlinedButton(
                        onPressed: readOnly
                            ? null
                            : () => showCustomFieldsDialog(context, widget.db,
                                ownerType: 'period',
                                ownerId: '${widget.groupId}|$k',
                                title: '${group.name} · $k 期间字段',
                                scope: scope),
                        child: Text(k)),
                ]),
              const Divider(height: 24),
              Text('成员', style: theme.textTheme.titleSmall),
              if (group.members.isEmpty) const Text('还没有成员。'),
              for (final m in group.members.entries)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(m.value),
                  trailing: TextButton(
                      onPressed: readOnly ? null : () => _changeMembership(m.key, false), child: const Text('移出')),
                ),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('group-join-${candidates.length}'),
                    initialValue: _joinId,
                    decoration: const InputDecoration(labelText: '加入机构条目', border: OutlineInputBorder(), isDense: true),
                    items: [for (final c in candidates) DropdownMenuItem(value: c.id, child: Text(c.name))],
                    onChanged: (v) => setState(() => _joinId = v),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                    onPressed: _joinId == null || readOnly ? null : () => _changeMembership(_joinId!, true),
                    child: const Text('预览并加入')),
              ]),
              _note(context, '只有按规则计薪的机构可以加入；旧算法机构的课不由规则计价。'),
              RadioGroup<RuleEffectiveChoice>(
                groupValue: _choice,
                onChanged: (v) => setState(() => _choice = v ?? _choice),
                child: const Column(children: [
                  RadioListTile(
                      contentPadding: EdgeInsets.zero,
                      value: RuleEffectiveChoice.monthStart,
                      title: Text('加入或移出从本月 1 日起（默认）')),
                  RadioListTile(
                      contentPadding: EdgeInsets.zero,
                      value: RuleEffectiveChoice.today,
                      title: Text('从今天起'),
                      subtitle: Text('组级规则按完整期间计算时，自动对齐到下一个期间开始；已锁定的期间不重新分组')),
                ]),
              ),
              const Divider(height: 24),
              Text('加入与移出历史', style: theme.textTheme.titleSmall),
              for (final h in _service.history(widget.groupId))
                Text('${h.effectiveFrom} 起 ${h.join ? '加入' : '移出'}：${h.institutionName}'
                    '${h.superseded ? '（已被后来的记录取代）' : ''}${h.reason.isEmpty ? '' : ' · ${h.reason}'}',
                    style: h.superseded ? TextStyle(color: theme.colorScheme.onSurfaceVariant) : null),
              if (_info != null) _note(context, _info!),
              if (_error != null) _note(context, _error!, error: true),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: readOnly || group.members.isNotEmpty
                ? null
                : () {
                    try {
                      _service.archive(widget.groupId);
                      Navigator.pop(context);
                    } catch (e) {
                      setState(() => _error = _message(e));
                    }
                  },
            child: const Text('停用计薪组')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }
}

/// 绑定或修改组级规则：官方目录或粘贴的规则包（必须是 scope: group），参数表单按声明生成，
/// 期间阶段从本月 1 日（或下一期间）起整期生效，保存前在副本上展示差异。
class _GroupRuleDialog extends StatefulWidget {
  const _GroupRuleDialog({required this.ui, required this.group});
  final RulesUi ui;
  final SalaryGroupInfo group;
  Database get db => ui.db;
  @override
  State<_GroupRuleDialog> createState() => _GroupRuleState();
}

class _GroupRuleState extends State<_GroupRuleDialog> {
  final _paste = TextEditingController();
  RuleTarget? _target;
  RuleParamFormController? _form;
  List<RuleGrade> _grades = const [];
  OfficialCatalog? _catalog;
  String? _catalogProblem;
  var _choice = RuleEffectiveChoice.monthStart;
  String? _error;
  bool _busy = false;

  SalaryGroupService get _service => SalaryGroupService(widget.db);

  @override
  void initState() {
    super.initState();
    _grades = _service.memberGrades(widget.group.id);
    final g = widget.group;
    if (g.revision != null && g.text != null) {
      try {
        _use(RuleTarget(
            packageId: g.revision!['package_id'] as String,
            version: g.revision!['version'] as String,
            source: g.revision!['package_source'] as String,
            contentHash: g.revision!['content_hash'] as String,
            text: g.text!,
            params: g.params));
      } catch (e) {
        _error = _message(e);
      }
    }
    widget.ui.loadCatalog().then((r) {
      if (!mounted) return;
      setState(() {
        _catalog = r.catalog;
        _catalogProblem = r.problem;
      });
    });
  }

  @override
  void dispose() {
    _paste.dispose();
    _form?.dispose();
    super.dispose();
  }

  void _use(RuleTarget target) {
    SalaryGroupService.requireGroupPackage(target.text);
    final decls = ruleParamDecls(target.text);
    _form?.dispose();
    _form = RuleParamFormController(decls, ruleParamsWithDefaults(decls, target.params), _grades);
    _target = target;
  }

  void _checkPasted() {
    try {
      final target = RulesInstitutionService(widget.db).importUserPackage(_paste.text);
      setState(() {
        _error = null;
        _use(target);
      });
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  Future<void> _pickOfficial(OfficialPackageEntry entry) async {
    setState(() => _busy = true);
    try {
      final target = await widget.ui.officialTarget(entry);
      if (!mounted) return;
      setState(() {
        _error = null;
        _use(target);
      });
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final target = _target;
    if (target == null) return;
    try {
      final params = _form!.values();
      final next = RuleTarget(
          packageId: target.packageId,
          version: target.version,
          source: target.source,
          contentHash: target.contentHash,
          text: target.text,
          params: params);
      RulesInstitutionService(widget.db).validateParams(next.text, params);
      final preview = _service.previewRule(groupId: widget.group.id, target: next, choice: _choice);
      if (!mounted) return;
      final ok = await confirmSalaryDiff(context,
          title: '确认组级规则',
          diff: preview.diff,
          header: ['组级期间明细：${preview.effectiveFrom} 起按新规则整期计算（当前期间仍按期初规则）。'],
          confirmLabel: '确认保存');
      if (!ok) return;
      _service.applyRule(groupId: widget.group.id, target: next, choice: _choice);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    final official = [
      for (final id in {for (final p in _catalog?.packages ?? const <OfficialPackageEntry>[]) p.id})
        _catalog!.latest(id)!
    ];
    return AlertDialog(
      title: Text('${widget.group.name} · 组级规则'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (official.isNotEmpty)
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: '官方规则包（只能用组级规则包）', border: OutlineInputBorder()),
                  items: [for (final p in official) DropdownMenuItem(value: p.id, child: Text('${p.name} ${p.version}'))],
                  onChanged: (v) => _pickOfficial(official.firstWhere((p) => p.id == v)),
                )
              else if (_catalogProblem != null)
                _note(context, _catalogProblem!),
              const SizedBox(height: 8),
              TextField(
                controller: _paste,
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(
                    labelText: '或粘贴组级规则包（scope 为 group 的 .ttmrule JSON）', border: OutlineInputBorder()),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: _checkPasted, icon: const Icon(Icons.fact_check_outlined), label: const Text('检查规则包')),
              ),
              if (_busy) const LinearProgressIndicator(),
              if (target != null) ...[
                const Divider(height: 24),
                Text('规则来源：${target.source == 'official' ? '官方' : '非官方'} · ${rulePackageName(target.text)} ${target.version}',
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                RuleParamForm(controller: _form!),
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
                        title: Text('从下一个期间起'),
                        subtitle: Text('组级规则只有期间阶段，期间规则必须整期生效')),
                  ]),
                ),
              ],
              if (_error != null) _note(context, _error!, error: true),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(onPressed: target == null ? null : _save, child: const Text('预览差异并保存')),
      ],
    );
  }
}
