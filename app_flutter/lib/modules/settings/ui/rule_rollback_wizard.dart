import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:sqlite3/sqlite3.dart' show Database;
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration_api.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_rollback.dart';
import 'package:teacher_time_manager/modules/settings/ui/rule_migration_wizard.dart';

/// 设置中的「回退到旧算法」（方案 15.4）：兼容期内可用，与迁移助手使用同一套工作台能力。
Future<void> showRuleRollbackWizard(BuildContext context, RuleMigrationHost host) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog.fullscreen(child: RuleRollbackWizard(host: host)));

enum _Step { select, prepare, settled, check, confirm, done }

const _titles = {
  _Step.select: '选择机构',
  _Step.prepare: '备份与快照',
  _Step.settled: '已结算金额',
  _Step.check: '旧算法重算核对',
  _Step.confirm: '确认回退',
  _Step.done: '完成',
};

class RuleRollbackWizard extends StatefulWidget {
  const RuleRollbackWizard({super.key, required this.host});
  final RuleMigrationHost host;
  @override
  State<RuleRollbackWizard> createState() => _RuleRollbackWizardState();
}

class _RuleRollbackWizardState extends State<RuleRollbackWizard> {
  RuleMigrationHost get host => widget.host;
  late final local = RuleMigrationLocalStore(host.dataDir);
  late final RollbackScope scope = RuleRollbackService.scope(host.db);
  _Step step = _Step.select;
  bool busy = false;
  String? error;
  final log = <String>[];
  final selected = <String>{};
  Database? copyDb;
  Database? pristineDb;
  RuleRollbackService? service;
  RollbackResult? result;
  String? operationId;
  String? doneMessage;
  final note = TextEditingController();

  bool get readOnly => !host.canWrite();
  DateTime now() => host.now?.call() ?? DateTime.now();
  ({Set<String> institutions, Set<String> groups, String? blocked}) get closure => scope.closeOver(selected);

  @override
  void dispose() {
    note.dispose();
    copyDb?.dispose();
    pristineDb?.dispose();
    RuleMigrationService.discardCopies(host.dataDir);
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await task();
    } catch (e) {
      error = userErrorMessage(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void go(_Step next) => setState(() {
        step = next;
        error = null;
      });

  Future<void> prepare() => run(() async {
        final c = closure;
        if (c.blocked != null) throw StateError(c.blocked!);
        final backup = await host.backupLocal();
        log.add('本机完整数据库已备份：$backup');
        final status = await host.api.status();
        if (status == null || status['rollback'] != true) throw StateError('云端服务器尚未支持回退到旧算法');
        final session = local.session ?? {};
        final key = session['kind'] == 'rollback' ? session['idempotencyKey'] as String : randomMigrationToken();
        final begun = await host.api.begin(
            idempotencyKey: key, stateVersion: status['stateVersion'] as int, device: host.device, kind: 'rollback');
        operationId = (begun['operation'] as Map)['operationId'] as String;
        local.session = {'kind': 'rollback', 'idempotencyKey': key, 'operationId': operationId, 'startedAt': now().toUtc().toIso8601String()};
        log.add('服务器已登记回退操作（$operationId）');
        final ops = {for (final id in c.institutions) scope.byId(id)!.switchOperationId};
        final snapshots = await RuleRollbackService.fetchSnapshots(host.db, host.api, ops);
        log.add('已取回并解密 ${snapshots.length} 份迁移前快照（服务器保存，换电脑也能回退）');
        final copy = RuleMigrationService.createCopy(host.db, host.dataDir);
        copyDb = copy.db;
        pristineDb = copy.pristine;
        log.add('已把资料复制到独立副本库（真实资料不动）');
        service = RuleRollbackService(real: host.db, copy: copy.db, pristine: copy.pristine, snapshots: snapshots, now: host.now);
        final items = service!.frozenItems(c.institutions, c.groups);
        result = service!.applyToCopy(institutions: c.institutions, groups: c.groups, items: items, operationId: operationId!);
        log.add('已在副本上恢复课次机构、追加反向记录与停用事件，并用旧代码重算生效日起 ${result!.checks.length} 节课');
        go(items.isEmpty ? _Step.check : _Step.settled);
      });

  Map<String, Object?> _report({String? error}) => RuleRollbackService.buildReport(
      reportId: 'rep-${randomMigrationToken(12)}',
      operationId: operationId,
      result: result!,
      scope: scope,
      error: error,
      userNote: note.text);

  Future<String> _upload(Map<String, Object?> report) async {
    try {
      await host.api.report(report.cast<String, dynamic>());
      return '回退报告已上传';
    } catch (_) {
      local.queueReport(report.cast<String, dynamic>());
      return '回退报告暂存在本机，下次联网自动重试';
    }
  }

  Future<void> confirm() => run(() async {
        if (readOnly) throw StateError('会员只读账号不能回退，续费后再试');
        await host.syncNow();
        final store = host.store() ?? (throw StateError('尚未建立云端同步'));
        service!.finalize(result!, operationId!);
        final body = {
          'operationId': operationId,
          'generation': store.generation,
          'records': service!.commitRecords(store),
          'rollback': RuleRollbackService.rollbackSpec(result!),
        };
        local.pendingCommit = body;
        final receipt = await host.api.commit(body);
        await host.applyReceipt(receipt);
        local.pendingCommit = null;
        local.session = null;
        if (store.payrollPrimary) ClientPayroll.run(host.db);
        try {
          await host.syncNow();
        } catch (_) {/* 主设备账本稍后随正常同步上传。 */}
        final uploaded = await _upload(_report());
        final r = result!;
        doneMessage = r.partial
            ? '已部分回退：${r.institutions.length} 个机构回到旧算法，${r.kept.length} 项已结算或已锁定金额按你的选择保持新框架原账不变（列在报告中）。'
                '这不是完全回退。$uploaded。'
            : '已回退到旧算法：${r.institutions.length} 个机构从生效日起按旧代码计算；'
                '${r.items.isEmpty ? '' : '${r.items.length} 项已结算金额已追加等额冲销与旧算法调整记录（原账不变）；'}'
                '以后可以在设置中随时重新运行迁移助手再次切换（沿用原生效日）。$uploaded。';
        go(_Step.done);
      });

  Future<void> cancel() async {
    if (operationId != null && step != _Step.done) {
      try {
        await host.api.abandon(operationId!);
      } catch (_) {}
      local.session = null;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('回退到旧算法'),
        automaticallyImplyLeading: false,
        actions: [
          TextButton(
              onPressed: busy ? null : (step == _Step.done ? () => Navigator.pop(context) : cancel),
              child: Text(step == _Step.done ? '关闭' : '取消（真实资料不变）')),
        ],
      ),
      body: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 180,
          child: ListView(children: [
            for (final s in _Step.values)
              ListTile(
                dense: true,
                selected: s == step,
                leading: Icon(s.index < step.index ? Icons.check_circle : Icons.circle_outlined, size: 18),
                title: Text(_titles[s]!),
              ),
          ]),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Material(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(padding: const EdgeInsets.all(12), child: SelectableText(error!))),
            Expanded(child: ListView(padding: const EdgeInsets.all(20), children: _content())),
          ]),
        ),
      ]),
    );
  }

  Widget _title(String text) =>
      Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(text, style: Theme.of(context).textTheme.titleLarge));
  Widget _buttons(List<Widget> children) =>
      Padding(padding: const EdgeInsets.only(top: 20), child: Wrap(spacing: 12, runSpacing: 8, children: children));
  String _name(String id) =>
      scope.byId(id)?.name ?? scope.rulesOnly.where((r) => r.id == id).firstOrNull?.name ?? scope.groups[id]?.name ?? id;

  List<Widget> _content() => switch (step) {
        _Step.select => _select(),
        _Step.prepare => [
            _title('备份与快照'),
            for (final line in log) Padding(padding: const EdgeInsets.only(bottom: 6), child: SelectableText('· $line')),
            if (!busy && error != null) _buttons([FilledButton(onPressed: prepare, child: const Text('重试'))]),
          ],
        _Step.settled => _settled(),
        _Step.check => _check(),
        _Step.confirm => _confirm(),
        _Step.done => [
            _title('完成'),
            SelectableText(doneMessage ?? ''),
            _buttons([FilledButton(onPressed: () => Navigator.pop(context), child: const Text('关闭'))]),
          ],
      };

  List<Widget> _select() {
    final c = closure;
    return [
      _title('选择要回退到旧算法的机构'),
      const Text('回退会消除新框架的可逆影响：生效日起的课按旧代码重新计算，课次所属机构按迁移前快照恢复，切换后的学生归类追加反向记录，'
          '规则修订追加停用事件（历史保留），未结算的新框架金额随之冲销。已结算、已锁定的新框架账本永不删除，下一步逐项选择改回或保留。'
          '自定义字段的值和自制规则包保留，但不再参与计算。真实资料只在服务器确认后一次性写入。'),
      const SizedBox(height: 12),
      if (scope.institutions.isEmpty) const Text('没有可以回退的机构。'),
      for (final MapEntry(key: groupId, value: group) in scope.groups.entries)
        if (group.members.any((m) => scope.byId(m) != null))
          CheckboxListTile(
            value: group.members.where((m) => scope.byId(m) != null).every(c.institutions.contains),
            onChanged: busy
                ? null
                : (v) => setState(() {
                      for (final m in group.members.where((m) => scope.byId(m) != null)) {
                        v == true ? selected.add(m) : selected.remove(m);
                      }
                    }),
            title: Text('计薪组「${_name(groupId)}」'),
            subtitle: Text('整组回退：${group.members.map(_name).join('、')}'),
          ),
      for (final i in scope.institutions)
        CheckboxListTile(
          value: c.institutions.contains(i.id),
          onChanged: busy || (c.institutions.contains(i.id) && !selected.contains(i.id))
              ? null
              : (v) => setState(() => v == true ? selected.add(i.id) : selected.remove(i.id)),
          title: Text(i.name),
          subtitle: Text([
            i.status == 'partial_rollback' ? '部分回退：把保留项也改回旧算法' : '规则包框架（${i.effectiveFrom} 起）',
            if (i.groupId != null && scope.groups[i.groupId] != null) '计薪组「${scope.groups[i.groupId]!.name}」：整组回退',
            if (c.institutions.contains(i.id) && !selected.contains(i.id)) '因同组机构回退而一并回退',
          ].join(' · ')),
        ),
      if (scope.rulesOnly.isNotEmpty) ...[
        const SizedBox(height: 12),
        const Text('以下机构是切换后新建、只绑定规则包的机构，没有旧算法配置，回退后继续按规则包计算：', style: TextStyle(fontWeight: FontWeight.w600)),
        for (final r in scope.rulesOnly) Text('· ${r.name}'),
      ],
      if (c.blocked != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(c.blocked!, style: const TextStyle(color: Colors.deepOrange))),
      if (readOnly) const Text('会员已到期、资料只读：不能回退。', style: TextStyle(color: Colors.deepOrange)),
      _buttons([
        FilledButton(
            onPressed: busy || readOnly || selected.isEmpty || c.blocked != null
                ? null
                : () {
                    go(_Step.prepare);
                    unawaited(prepare());
                  },
            child: const Text('下一步：备份并在副本上回退')),
      ]),
    ];
  }

  List<Widget> _settled() {
    final r = result!;
    String what(RollbackItem i) => switch (i.kind) {
          'session' => '课次 ${i.date ?? ''}（${_name(i.scopeId)}）',
          'obligation' => '奖励兑现 ${i.date ?? ''}（${_name(i.scopeId)}）',
          _ => '期间 ${i.periodKey}（${_name(i.scopeId)}）',
        };
    return [
      _title('切换后已结算、已锁定的新框架金额（D18）'),
      const Text('这些记录永不删除。选择「改回旧算法」时追加等额冲销与旧算法调整记录（原因「回退到旧算法」，原账不改）；'
          '选择「保持原账不变」时这部分继续是新框架金额，只回退其余部分，状态为「部分回退」。'),
      _buttons([
        OutlinedButton(
            onPressed: () => setState(() {
                  for (final i in r.items) {
                    i.choice = RollbackChoice.revert;
                  }
                }),
            child: const Text('全部改回旧算法')),
        OutlinedButton(
            onPressed: () => setState(() {
                  for (final i in r.items) {
                    i.choice = RollbackChoice.keep;
                  }
                }),
            child: const Text('全部保持原账')),
      ]),
      for (final i in r.items)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${what(i)}：新框架 ¥${migrationYuan(i.newFen)}'
                  '${i.kind == 'obligation' ? ' → 旧算法另记奖励课 ¥${migrationYuan(i.legacyFen)}（改回时标为已结算；保留原账时不另记）' : ' → 旧算法 ¥${migrationYuan(i.legacyFen)}，差额 ¥${migrationYuan(i.diffFen)}'}'),
              RadioGroup<RollbackChoice>(
                groupValue: i.choice,
                onChanged: (v) {
                  if (v != null) setState(() => i.choice = v);
                },
                child: Row(children: [
                  for (final c in RollbackChoice.values)
                    Expanded(child: RadioListTile<RollbackChoice>(dense: true, value: c, title: Text(c.label))),
                ]),
              ),
            ]),
          ),
        ),
      _buttons([FilledButton(onPressed: () => go(_Step.check), child: const Text('下一步：核对旧算法重算结果'))]),
    ];
  }

  List<Widget> _check() {
    final r = result!;
    return [
      _title('旧代码重算与迁移备份核对'),
      Text('生效日起 ${r.checks.length} 节课用旧代码重新计算，合计 ¥${migrationYuan(r.legacyFen)}；'
          '其中切换后新记的课 ${r.addedAfterSwitch} 节（迁移备份中没有）。'),
      Text(r.mismatches.isEmpty
          ? '切换前已有的课，旧代码重算结果与迁移备份全部一致。'
          : '${r.mismatches.length} 节课与迁移备份的旧金额不同（列入回退报告，便于排查）：'),
      for (final m in r.mismatches)
        ListTile(
            dense: true,
            title: Text('课次 ${m.date}：备份 ¥${migrationYuan(m.backupFen ?? 0)} → 重算 ¥${migrationYuan(m.legacyFen)}'),
            subtitle: Text(m.toJson()['reason'] as String)),
      const SizedBox(height: 8),
      Text('恢复课次所属机构 ${r.restoredSessions} 节；学生归类反向记录 ${r.reversedEvents} 条；规则停用事件 ${r.stopEvents} 条'
          '${r.groupStopEvents > 0 ? '（计薪组 ${r.groupStopEvents} 条）' : ''}；生效日前的 legacy-v0 标记失效 ${r.legacyV0Invalidated} 节；'
          '补回旧备注转化标记 ${r.markersRestored} 条'
          '${r.rewardLessons > 0 ? '；已兑现的转化奖励按旧算法另记奖励课 ${r.rewardLessons} 节（选择保留原账的除外）' : ''}。'),
      Text('保留但不再参与计算：自定义字段值 ${r.retainedFieldValues} 条、自制规则包 ${r.retainedUserPackages} 个、'
          '新框架延迟权益 ${r.obligationsRetired} 条（旧算法按备注标记处理转化奖励）。'),
      for (final w in r.warnings) Text('· $w', style: const TextStyle(color: Colors.deepOrange)),
      _buttons([
        if (r.items.isNotEmpty) OutlinedButton(onPressed: () => go(_Step.settled), child: const Text('上一步')),
        FilledButton(onPressed: () => go(_Step.confirm), child: const Text('下一步：确认')),
      ]),
    ];
  }

  List<Widget> _confirm() {
    final r = result!;
    final preview = _report();
    return [
      _title(r.partial ? '确认部分回退' : '确认回退到旧算法'),
      if (r.partial)
        Text('这是部分回退，不是完全回退：以下 ${r.kept.length} 项继续保留新框架的已结算或已锁定金额，其余回到旧算法。',
            style: const TextStyle(color: Colors.deepOrange, fontWeight: FontWeight.w600)),
      for (final k in r.kept) Text('· ${k.kind == 'session' ? '课次 ${k.date ?? k.sourceId}' : k.kind == 'period' ? '期间 ${k.periodKey}' : '奖励兑现 ${k.date ?? ''}'}'
          '（${_name(k.scopeId)}）¥${migrationYuan(k.newFen)}'),
      const SizedBox(height: 12),
      const Text('将上传的回退报告摘要（只含内部编号与金额，不含学生姓名、手机号）：', style: TextStyle(fontWeight: FontWeight.w600)),
      SelectableText(const JsonEncoder.withIndent('  ').convert(preview['summary'])),
      TextField(controller: note, maxLength: 500, decoration: const InputDecoration(labelText: '可选：给开发者的说明（随报告上传）')),
      _buttons([
        OutlinedButton(onPressed: () => go(_Step.check), child: const Text('上一步')),
        FilledButton(
            onPressed: busy || readOnly ? null : confirm, child: Text(r.partial ? '确认部分回退' : '确认回退到旧算法')),
      ]),
    ];
  }
}
