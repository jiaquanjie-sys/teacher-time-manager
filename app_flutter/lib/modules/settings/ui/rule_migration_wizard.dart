import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:sqlite3/sqlite3.dart' show Database;
import 'package:teacher_time_manager/domain/salary_framework/rule_migration.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_migration_api.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/record_sync_store.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/student_reclassification_page.dart';

/// 迁移助手需要的工作台能力（由云端工作台提供）。
class RuleMigrationHost {
  const RuleMigrationHost({
    required this.db,
    required this.dataDir,
    required this.api,
    required this.store,
    required this.need,
    required this.canWrite,
    required this.syncNow,
    required this.backupLocal,
    required this.applyReceipt,
    required this.ensureOfficial,
    this.device = '',
    this.now,
  });
  final Database db;
  final String dataDir;
  final RuleMigrationApi api;
  final RecordSyncStore? Function() store;
  final RuleMigrationNeed need;
  final bool Function() canWrite;

  /// 立即推送并拉取；本机仍有未同步修改或冲突时抛出原因。
  final Future<void> Function() syncNow;

  /// 完整备份本机数据库（沿用现有备份机制），返回备份目录。
  final Future<String> Function() backupLocal;

  /// 在一个本地事务中应用服务器回执。
  final Future<void> Function(Map<String, dynamic> receipt) applyReceipt;
  final Future<String> Function(String packageId, String version) ensureOfficial;
  final String device;
  final DateTime Function()? now;
}

Future<void> showRuleMigrationWizard(BuildContext context, RuleMigrationHost host) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog.fullscreen(child: RuleMigrationWizard(host: host)));

enum _Step { intro, backup, institutions, dates, attribution, markers, compute, confirm, done }

const _stepTitles = {
  _Step.intro: '开始',
  _Step.backup: '备份与副本',
  _Step.institutions: '机构去向',
  _Step.dates: '生效日期',
  _Step.attribution: '课次归属',
  _Step.markers: '业务标记',
  _Step.compute: '试算对比',
  _Step.confirm: '切换或回退',
  _Step.done: '完成',
};

class RuleMigrationWizard extends StatefulWidget {
  const RuleMigrationWizard({super.key, required this.host});
  final RuleMigrationHost host;
  @override
  State<RuleMigrationWizard> createState() => _RuleMigrationWizardState();
}

class _RuleMigrationWizardState extends State<RuleMigrationWizard> {
  RuleMigrationHost get host => widget.host;
  late final local = RuleMigrationLocalStore(host.dataDir);
  _Step step = _Step.intro;
  bool busy = false;
  String? error;
  final log = <String>[];

  String? backupPath;
  String? copyPath;
  Database? copyDb;
  Database? pristineDb;
  RuleMigrationService? service;
  String? operationId;
  String? keyId;
  String? keyB64;
  List<MigrationInstitutionPlan> plans = [];
  List<MigrationStudent> students = [];
  List<LegacyConversionMarker> markers = [];
  MigrationApplyResult? applied;
  MigrationComparison? comparison;
  final explains = <String, String>{};
  final note = TextEditingController();
  String? doneMessage;

  bool get readOnly => !host.canWrite();
  DateTime now() => host.now?.call() ?? DateTime.now();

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

  // ------------------------------------------------------------ 第 1 步：备份与副本

  Future<void> prepare() => run(() async {
        backupPath = await host.backupLocal();
        log.add('本机完整数据库已备份：$backupPath');
        final copy = RuleMigrationService.createCopy(host.db, host.dataDir);
        copyDb = copy.db;
        pristineDb = copy.pristine;
        copyPath = copy.path;
        service = RuleMigrationService(
            real: host.db, copy: copy.db, pristine: copy.pristine, ensureOfficial: host.ensureOfficial, now: host.now);
        log.add('已把资料复制到独立副本库（真实资料不动）');
        if (readOnly) {
          log.add('会员只读：可以试算对比，但不能完成切换；续费后再运行迁移助手');
        } else {
          final status = await host.api.status();
          if (status == null) throw StateError('云端服务器不支持规则框架迁移');
          final saved = local.session;
          final session = saved?['kind'] == 'rollback' ? <String, dynamic>{} : saved ?? {};
          final key = session['idempotencyKey'] as String? ?? randomMigrationToken();
          final begun = await host.api.begin(
              idempotencyKey: key,
              stateVersion: status['stateVersion'] as int,
              device: host.device,
              kind: host.need.forcedFrom != null
                  ? 'forced_switch'
                  : host.need.legacyImport
                      ? 'legacy_import'
                      : 'switch');
          operationId = (begun['operation'] as Map)['operationId'] as String;
          final secret = session['operationId'] == operationId && session['key'] is String
              ? base64Decode(session['key'] as String)
              : MigrationSnapshotCipher.newKey();
          keyB64 = base64Encode(secret);
          keyId = MigrationSnapshotCipher.keyId(secret);
          local.session = {
            'idempotencyKey': key,
            'operationId': operationId,
            'key': keyB64,
            'keyId': keyId,
            'backupPath': backupPath,
            'startedAt': now().toUtc().toIso8601String(),
          };
          final sealed = MigrationSnapshotCipher.seal(secret, service!.buildSnapshot(operationId: operationId!));
          await host.api.uploadBackup(operationId: operationId!, keyId: keyId!, sealed: sealed);
          log.add('迁移前快照已加密上传（${(sealed.length / 1024).toStringAsFixed(0)} KB），换电脑后仍可回退');
        }
        plans = service!.analyze(legacyImport: host.need.legacyImport, forcedFrom: host.need.forcedFrom);
        markers = legacyConversionMarkers(copy.db);
        go(_Step.institutions);
      });

  // ------------------------------------------------------------ 第 6 步：在副本上转换与计算

  Future<void> compute() => run(() async {
        final s = service!;
        if (applied == null) {
          applied = await s.applyToCopy(
            plans: plans,
            students: students,
            operationId: operationId ?? 'mig-local-${randomMigrationToken(8)}',
            extraDetails: {
              if (keyId != null) 'snapshot': {'keyId': keyId, 'key': keyB64},
              'attribution': {
                'students': students.length,
                'overridden': students.where((x) => x.overridden).length,
                'basis': 'student_current_institution',
              },
              if (host.need.legacyImport) 'convertedLegacyImport': true,
            },
          );
          final reclass = [
            for (final p in plans)
              if (p.switching && p.needsReclassification.isNotEmpty) p
          ];
          for (final p in reclass) {
            if (!mounted) return;
            await showStudentReclassification(context, copyDb!,
                studentIds: {for (final r in p.needsReclassification) r['studentId'] as String},
                lockSelection: true,
                title: '迁移助手：议价学生重新归类',
                reason: '以下议价学生所在机构「${p.name}」的规则（${p.packageName}）不支持自定义时薪（D49），'
                    '请把他们归到支持自定义时薪的机构（例如使用「年级时薪」规则的机构）。归类只写入迁移副本，确认切换后才生效。');
          }
        }
        comparison = s.compare(plans, applied!);
        go(_Step.compute);
      });

  String get _result {
    final c = comparison;
    if (c == null) return 'error';
    return c.consistent ? 'consistent' : 'different';
  }

  Map<String, Object?> _report({required String choice, String? error}) {
    final full = error != null || !(comparison?.consistent ?? false);
    return RuleMigrationService.buildReport(
      reportId: 'rep-${randomMigrationToken(12)}',
      operationId: operationId,
      result: error != null
          ? 'error'
          : choice != 'keep_legacy'
              ? (comparison!.consistent ? 'consistent' : 'switched')
              : _result,
      choice: choice,
      plans: plans,
      comparison: comparison,
      applied: applied,
      students: students,
      error: error,
      userNote: note.text,
      full: full,
    );
  }

  Future<String> _upload(Map<String, Object?> report) async {
    try {
      await host.api.report(report.cast<String, dynamic>());
      return '迁移报告已上传';
    } catch (_) {
      local.queueReport(report.cast<String, dynamic>());
      return '迁移报告暂存在本机，下次联网自动重试';
    }
  }

  Future<void> switchNow() => run(() async {
        if (readOnly) throw StateError('会员只读账号不能完成切换，续费后再运行迁移助手');
        await host.syncNow();
        final store = host.store();
        if (store == null) throw StateError('尚未建立云端同步');
        final records = service!.commitRecords(store);
        final body = {'operationId': operationId, 'generation': store.generation, 'records': records};
        local.pendingCommit = body;
        final receipt = await host.api.commit(body);
        await host.applyReceipt(receipt);
        local.pendingCommit = null;
        local.session = null;
        try {
          await host.syncNow();
        } catch (_) {/* 账本稍后随正常同步拉取。 */}
        var carried = 0;
        for (final id in comparison?.settledCarry ?? const <String>[]) {
          try {
            await host.api.settleSession(id);
            carried++;
          } catch (_) {/* 没能标记的课在本月汇总中显示为已确认，可以手动结算。 */}
        }
        if (carried > 0) {
          try {
            await host.syncNow();
          } catch (_) {}
        }
        final uploaded = await _upload(_report(choice: host.need.forcedFrom != null ? 'forced_switch' : 'switch'));
        doneMessage = '已切换到规则包框架。切换的机构从生效日起按规则包计算，生效日以前的课按旧算法冻结（legacy-v0）。'
            '${carried > 0 ? '$carried 节旧代码已结算的课在新账本上同样标记为已结算。' : ''}$uploaded。';
        go(_Step.done);
      });

  Future<void> keepLegacy() => run(() async {
        if (host.need.forcedFrom != null) throw StateError('旧算法兼容期已结束，不能继续保留旧算法；没有可用规则包的机构只能查看、不能记课');
        final uploaded = await _upload(_report(choice: 'keep_legacy'));
        if (operationId != null) {
          try {
            await host.api.abandon(operationId!);
          } catch (_) {}
        }
        local.session = null;
        doneMessage = '已回退：真实资料保持原样，继续使用旧算法。以后可以在设置中随时重新运行迁移助手。$uploaded。';
        go(_Step.done);
      });

  // ------------------------------------------------------------ 界面

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('计薪规则框架 · 迁移助手'),
        automaticallyImplyLeading: false,
        actions: [
          if (step != _Step.done)
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('稍后再说（真实资料不变）')),
          if (step == _Step.done)
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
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
                title: Text(_stepTitles[s]!),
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
            Expanded(child: ListView(padding: const EdgeInsets.all(20), children: _content(context))),
          ]),
        ),
      ]),
    );
  }

  Widget _title(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text, style: Theme.of(context).textTheme.titleLarge));

  Widget _buttons(List<Widget> children) =>
      Padding(padding: const EdgeInsets.only(top: 20), child: Wrap(spacing: 12, runSpacing: 8, children: children));

  List<Widget> _content(BuildContext context) => switch (step) {
        _Step.intro => _intro(),
        _Step.backup => _backup(),
        _Step.institutions => _institutions(),
        _Step.dates => _dates(),
        _Step.attribution => _attribution(),
        _Step.markers => _markers(),
        _Step.compute => _compute(),
        _Step.confirm => _confirm(),
        _Step.done => [
            _title('完成'),
            SelectableText(doneMessage ?? ''),
            _buttons([FilledButton(onPressed: () => Navigator.pop(context), child: const Text('关闭'))]),
          ],
      };

  List<Widget> _intro() => [
        _title('把计薪切换到规则包框架'),
        Text(host.need.reason),
        const SizedBox(height: 8),
        const Text('迁移助手会：\n'
            '1. 完整备份本机数据库，并把回退所需的迁移前快照加密上传；\n'
            '2. 逐个机构选择去向：文小星、睿学对应官方规则包，自建机构推荐通用规则包，也可以暂时保留旧算法；\n'
            '3. 首次切换的机构从 2026-11-01 起按规则包计算，之前的课仍按旧算法、金额不变；\n'
            '4. 把资料复制到独立副本，在副本上补齐课次所属机构、转换试听转化标记，用新框架计算并与旧结果逐笔对比；\n'
            '5. 由你决定切换或回退。真实资料只在确认切换、服务器确认之后一次性写入；中途关闭不影响真实资料，下次可以重新运行。'),
        if (readOnly)
          const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('当前账号会员已到期、资料只读：可以试算对比，但不能完成切换；续费后再运行迁移助手。',
                  style: TextStyle(color: Colors.deepOrange))),
        _buttons([
          FilledButton(
              onPressed: busy
                  ? null
                  : () {
                      go(_Step.backup);
                      unawaited(prepare());
                    },
              child: const Text('开始迁移')),
        ]),
      ];

  List<Widget> _backup() => [
        _title('备份与副本'),
        for (final line in log) Padding(padding: const EdgeInsets.only(bottom: 6), child: SelectableText('· $line')),
        if (!busy && error != null) _buttons([FilledButton(onPressed: prepare, child: const Text('重试'))]),
      ];

  Future<String> _explain(MigrationInstitutionPlan p) async {
    final key = '${p.id}|${p.packageId}|${p.linkOfficial}';
    if (explains[key] != null) return explains[key]!;
    final text = await host.ensureOfficial(p.packageId!, p.packageVersion!);
    final response = localSalaryEngine({
      'op': 'explain',
      'package': text,
      'params': p.params,
      'input': {
        'grades': [
          for (final g in (p.conversion['grades'] as List? ?? const []).cast<Map>())
            {'key': g['key'], 'label': g['label']}
        ]
      },
    });
    final out = response['ok'] == true
        ? ((response['result'] as Map)['text'] as String? ?? '')
        : '参数说明生成失败：${(response['error'] as Map?)?['message']}';
    return explains[key] = out;
  }

  List<Widget> _institutions() => [
        _title('逐个机构选择去向'),
        if (plans.isEmpty) const Text('没有需要迁移的旧算法机构。'),
        for (final p in plans)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${p.name}（${p.studentCount} 名学生，${p.sessionCount} 节已完成课，其中生效日起 ${p.inRangeCount} 节）',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                if (p.convertible) ...[
                  RadioGroup<MigrationAction>(
                    groupValue: p.action,
                    onChanged: (v) {
                      if (!busy && v != null) setState(() => p.action = v);
                    },
                    child: Column(children: [
                      RadioListTile<MigrationAction>(
                        value: MigrationAction.switchRules,
                        title: Text(p.packageSource == 'user'
                            ? '绑定规则包「${p.packageName} ${p.packageVersion}」（自制或导入，参数按规则包默认值）'
                            : '切换到官方规则包「${p.packageName} ${p.packageVersion}」（参数由现有配置自动转换）'),
                      ),
                      // 兼容期结束后不能再保留旧算法（D24）。
                      if (host.need.forcedFrom == null)
                        RadioListTile<MigrationAction>(
                          value: MigrationAction.keepLegacy,
                          title: Text(p.reswitch ? '暂不再次切换（保持回退状态）' : '暂时保留旧算法（以后可以制作或导入规则包再绑定，D17）'),
                        ),
                    ]),
                  ),
                ] else if (p.packageSource != 'user') ...[
                  Text(p.conversion['status'] == 'no_official_package'
                      ? (host.need.forcedFrom != null
                          ? '没有对应的官方规则包：旧算法兼容期已结束，请制作或导入规则包后绑定；绑定前这个机构只能查看、不能记课（D24）。'
                          : '没有对应的官方规则包：可以暂时保留旧算法，或之后制作自制规则包再绑定（D50）。本次保留旧算法。')
                      : '旧配置转换失败，本次保留旧算法。'),
                ],
                if (p.reswitch)
                  Text(p.previousStatus == 'partial_rollback'
                      ? '这个机构之前部分回退：再次切换沿用原生效日 ${p.effectiveFrom}，保留的已结算金额原账不变'
                      : '这个机构之前回退到旧算法：再次切换沿用原生效日 ${p.effectiveFrom}，回退期间按旧算法记的课会按规则包重新计算'),
                if (p.userPackages.isNotEmpty && (!p.convertible || p.packageSource == 'user'))
                  DropdownButton<String>(
                    value: p.packageSource == 'user' ? '${p.packageId}@${p.packageVersion}' : '',
                    items: [
                      const DropdownMenuItem(value: '', child: Text('不绑定自制或导入的规则包')),
                      for (final u in p.userPackages)
                        DropdownMenuItem(value: '${u.id}@${u.version}', child: Text('绑定「${u.name} ${u.version}」（自制或导入）')),
                    ],
                    onChanged: busy
                        ? null
                        : (v) => setState(() => service!.bindUserPackage(
                            p, p.userPackages.where((u) => '${u.id}@${u.version}' == v).firstOrNull)),
                  ),
                for (final w in p.warnings)
                  Text('· ${w['message']}', style: Theme.of(context).textTheme.bodySmall),
                if (p.possibleOfficialMatch != null)
                  CheckboxListTile(
                    value: p.linkOfficial,
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                              service!.setLinkOfficial(p, v == true);
                              explains.clear();
                            }),
                    title: Text('关联到官方机构「${p.possibleOfficialMatch!['name']}」（D52）'),
                    subtitle: const Text('关联后按官方机构的规则包与评价身份；不关联则按通用规则包，仍是你自己的机构'),
                  ),
                if (p.switching && p.needsReclassification.isNotEmpty)
                  Text(
                      '${p.needsReclassification.length} 名议价学生（有自定义时薪）：「${p.packageName}」不支持自定义时薪，试算前会请你把他们归到支持的机构（D49）。',
                      style: const TextStyle(color: Colors.deepOrange)),
                if (p.switching)
                  FutureBuilder<String>(
                    future: _explain(p),
                    builder: (context, snap) => ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('查看自动转换的参数与计算说明'),
                      children: [
                        SelectableText(snap.data ?? (snap.hasError ? '${snap.error}' : '正在生成…')),
                      ],
                    ),
                  ),
              ]),
            ),
          ),
        _buttons([
          FilledButton(onPressed: busy ? null : () => go(_Step.dates), child: const Text('下一步：生效日期')),
        ]),
      ];

  List<Widget> _dates() => [
        _title('每个机构的生效日（D26）'),
        for (final p in plans)
          ListTile(
            title: Text(p.name),
            subtitle: Text(p.switching
                ? switch (p.effectivePath) {
                    'initial' => '${p.reswitch ? '回退后再次切换，沿用首次迁移的生效日' : '首次迁移'}：${p.effectiveFrom} 起按规则包计算；'
                        '之前的课按旧算法冻结（legacy-v0），金额不变',
                    'forced' => '旧算法兼容期结束后强制切换：${p.effectiveFrom}（强制切换当月 1 日）起按规则包计算，不追溯到 2026-11-01（D24）',
                    _ => '保留旧算法后绑定规则包：${p.effectiveFrom}（${p.reswitch ? '沿用原绑定月份' : '绑定当月 1 日'}）起按规则包计算',
                  }
                : p.reswitch
                    ? '保持回退状态，不进入这次转换'
                    : host.need.forcedFrom != null
                        ? '兼容期已结束：没有可用规则包，只能查看、不能记课，直到绑定规则包'
                        : '暂时保留旧算法，不进入这次转换'),
          ),
        _buttons([
          OutlinedButton(onPressed: () => go(_Step.institutions), child: const Text('上一步')),
          FilledButton(
              onPressed: busy
                  ? null
                  : () {
                      students = service!.attributionCandidates(plans);
                      go(_Step.attribution);
                    },
              child: const Text('下一步：课次归属')),
        ]),
      ];

  List<Widget> _attribution() {
    final switching = [for (final p in plans) if (p.switching) p];
    final names = {for (final p in plans) p.id: p.name};
    final unconfirmed = students.where((s) => !s.confirmed).length;
    return [
      _title('补齐历史课次的所属机构（D39）'),
      const Text('现有资料没有学生换机构的历史，默认按学生当前机构推断。请以学生为单位确认；确认结果和依据写入迁移报告（只用内部编号）。'),
      const SizedBox(height: 8),
      Wrap(spacing: 12, children: [
        FilledButton.tonal(
            onPressed: students.isEmpty
                ? null
                : () => setState(() {
                      for (final s in students) {
                        s.targetInstitutionId = s.currentInstitutionId;
                        s.confirmed = true;
                      }
                    }),
            child: const Text('全部按当前机构')),
        Text(students.isEmpty ? '没有需要补记机构的课次' : '共 ${students.length} 名学生，未确认 $unconfirmed 名'),
      ]),
      for (final s in students)
        CheckboxListTile(
          value: s.confirmed,
          onChanged: (v) => setState(() => s.confirmed = v == true),
          title: Text('${s.name}：${s.sessionIds.length} 节已完成课（生效日起 ${s.inRange} 节）'),
          subtitle: Row(children: [
            const Text('归到：'),
            DropdownButton<String>(
              value: s.targetInstitutionId,
              items: [
                for (final p in switching) DropdownMenuItem(value: p.id, child: Text(names[p.id] ?? p.id)),
              ],
              onChanged: (v) => setState(() {
                s.targetInstitutionId = v!;
                s.confirmed = true;
              }),
            ),
            if (s.overridden) const Text('（与当前机构不同）', style: TextStyle(color: Colors.deepOrange)),
          ]),
        ),
      _buttons([
        OutlinedButton(onPressed: () => go(_Step.dates), child: const Text('上一步')),
        FilledButton(
            onPressed: unconfirmed > 0 || busy ? null : () => go(_Step.markers), child: const Text('下一步：业务标记')),
      ]),
    ];
  }

  List<Widget> _markers() {
    final switchingIds = {for (final p in plans) if (p.switching) p.id};
    final targets = {
      for (final r in copyDb!.select("SELECT id, COALESCE(NULLIF(institution_id, ''), 'inst-default') AS inst FROM tutoring_classes"))
        r['id'] as String: r['inst'] as String
    };
    final relevant = [for (final m in markers) if (switchingIds.contains(targets[m.toClassId])) m];
    String label(LegacyConversionMarker m) => switch (m.kind) {
          'pending' => '奖励待发 ${m.pendingHours} 小时 → 转为延迟权益，按 2026-11-01 的规则与学生资料计价（D38、D42）',
          'granted' => '奖励已发 → 记录转化，不再重复发放',
          'disabled' => '奖励禁用 → 记录转化，不发奖励',
          _ => '已转化（无奖励）→ 记录转化',
        };
    return [
      _title('转换试听转化标记'),
      const Text('试听课备注中的「转化→」「奖励待:」「奖励已发」「奖励禁用」转换为结构化的转化与延迟权益记录，原备注保留不删。未标记试听类型的课按新签处理。'),
      const SizedBox(height: 8),
      if (relevant.isEmpty) const Text('切换的机构中没有试听转化标记。'),
      for (final m in relevant)
        ListTile(
          dense: true,
          title: Text('${m.at?.substring(0, 10) ?? '时间无效'} 试听课（${m.status == 'completed' ? '已完成' : m.status}）'),
          subtitle: Text(m.status == 'completed' ? label(m) : '试听课未完成，不转换（列入报告）'),
        ),
      _buttons([
        OutlinedButton(onPressed: () => go(_Step.attribution), child: const Text('上一步')),
        FilledButton(onPressed: busy ? null : compute, child: const Text('在副本上试算并对比')),
      ]),
    ];
  }

  List<Widget> _compute() {
    final c = comparison!;
    final names = {for (final p in plans) p.id: p.name};
    return [
      _title('试算结果（新框架 vs 旧代码）'),
      for (final t in c.totals.values)
        ListTile(
          title: Text(names[t.institutionId] ?? t.institutionId),
          subtitle: Text('从 ${t.effectiveFrom} 起 ${t.lessons} 节课：旧合计 ¥${migrationYuan(t.oldFen + t.periodOldFen)}，'
              '新合计 ¥${migrationYuan(t.newFen + t.periodNewFen)}（其中期间明细 旧 ¥${migrationYuan(t.periodOldFen)} / 新 ¥${migrationYuan(t.periodNewFen)}）'
              '${t.pendingRewards > 0 ? '；${t.pendingRewards} 笔待兑现奖励已转为延迟权益' : ''}'),
        ),
      if (c.consistent)
        Text('新旧结果一致：从生效日起 ${c.lessonCount} 节课、合计 ¥${migrationYuan(c.newTotalFen)}。',
            style: const TextStyle(fontWeight: FontWeight.w600))
      else ...[
        Text('差异：应一致 ${c.count(MigrationDiffCategory.must)} 条，方案有意改变 ${c.count(MigrationDiffCategory.intended)} 条，'
            '旧代码缺陷 ${c.count(MigrationDiffCategory.defect)} 条；其中落在已结算课上的 ${c.settledItems.length} 条。'),
        for (final category in MigrationDiffCategory.values)
          if (c.items.any((i) => i.category == category))
            ExpansionTile(
              initiallyExpanded: category == MigrationDiffCategory.must,
              title: Text('${category.label}（${c.count(category)} 条）'),
              children: [
                for (final i in c.items.where((i) => i.category == category))
                  ListTile(
                    dense: true,
                    title: Text(
                        '${i.kind == 'session' ? '课次 ${i.date}' : i.kind == 'period' ? '期间 ${i.periodKey} ${i.lineId}' : '权益'}：'
                        '旧 ${i.oldFen == null ? '—' : '¥${migrationYuan(i.oldFen!)}'} → 新 ${i.newFen == null ? '—' : '¥${migrationYuan(i.newFen!)}'}'
                        '${i.settled ? '（已结算：原账不变，差额由你决定是否追加调整）' : ''}'),
                    subtitle: Text('${i.code}：${i.reason}'),
                  ),
              ],
            ),
      ],
      for (final n in c.notes) Text('· $n'),
      _buttons([
        FilledButton(onPressed: () => go(_Step.confirm), child: const Text('下一步：切换或回退')),
      ]),
    ];
  }

  List<Widget> _confirm() {
    final preview = _report(choice: 'switch');
    final summary = preview['summary'] as Map;
    final details = preview['details'] as Map?;
    final c = comparison!;
    return [
      _title(c.consistent ? '确认切换' : '有差异：切换或回退（D14）'),
      Text(c.consistent
          ? '新旧结果一致。确认后切换到规则包框架，并上传成功摘要（不含明细）。'
          : '你可以切换到新框架（已结算的课原账不变，差额由你决定是否追加调整），也可以回退、继续使用旧算法；无论哪种选择都上传完整报告。'),
      const SizedBox(height: 12),
      const Text('将上传的报告摘要（只含内部编号与金额，不含学生姓名、手机号）：', style: TextStyle(fontWeight: FontWeight.w600)),
      SelectableText(const JsonEncoder.withIndent('  ').convert(summary)),
      if (details != null) Text('完整报告另含 ${(details['items'] as List).length} 条差异明细、${(details['attribution'] as List).length} 条课次归属依据。'),
      if (!c.consistent)
        TextField(controller: note, maxLength: 500, decoration: const InputDecoration(labelText: '可选：给开发者的说明（随完整报告上传）')),
      if (readOnly)
        const Text('会员只读账号不能完成切换：续费后再运行迁移助手。', style: TextStyle(color: Colors.deepOrange)),
      _buttons([
        FilledButton(
            onPressed: busy || readOnly || operationId == null ? null : switchNow,
            child: const Text('切换到新框架')),
        if (host.need.forcedFrom == null)
          OutlinedButton(onPressed: busy ? null : keepLegacy, child: Text(c.consistent ? '暂不切换' : '回退（保留旧算法）')),
      ]),
      if (Platform.isWindows && copyPath != null)
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('副本库：$copyPath（关闭迁移助手后自动删除）', style: Theme.of(context).textTheme.bodySmall)),
    ];
  }
}
