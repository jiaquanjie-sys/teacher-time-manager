import 'dart:convert';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/salary_framework/ai_rule_authoring.dart';
import 'package:teacher_time_manager/domain/salary_framework/rule_params.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_framework.dart';
import 'package:teacher_time_manager/domain/salary_framework/rules_institutions.dart';
import 'package:teacher_time_manager/domain/services/openai_compatible_client.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rule_param_form.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';

/// 「用 AI 制作规则」：复制官方文档给任意 AI → 粘贴或导入规则包 → 四道把关 → 试算 →
/// 保存为自制规则包并新建机构或绑定到已有规则机构；也可导出规则文件。
/// 返回新建或绑定的机构 ID；取消时为 null。
Future<String?> showAiRuleAuthoringDialog(BuildContext context, Database db,
        {OpenAiCompatibleClient? llmClient}) =>
    showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AiRuleAuthoringDialog(db: db, llmClient: llmClient),
    );

class AiRuleAuthoringDialog extends StatefulWidget {
  const AiRuleAuthoringDialog({super.key, required this.db, this.llmClient});
  final Database db;
  final OpenAiCompatibleClient? llmClient;

  @override
  State<AiRuleAuthoringDialog> createState() => _AiRuleAuthoringDialogState();
}

const _lessonTypes = {'regular': '正式课', 'trial': '试听课', 'conversion_reward': '转化奖励课'};
const _trialStages = {
  'month': '按期间试算（课次先按单节计价，再算期间明细）',
  'session': '单节课',
  'sessions': '一批课次（累计课时）',
  'period': '期间（只算期间明细）',
  'obligations': '延迟权益',
};

class _AiRuleAuthoringDialogState extends State<AiRuleAuthoringDialog> {
  final _description = TextEditingController();
  final _paste = TextEditingController();
  final _name = TextEditingController();
  final _trialMinutes = TextEditingController(text: '60');
  final _trialGrade = TextEditingController();
  final _trialRate = TextEditingController();
  final _trialPrior = TextEditingController();
  final _advancedInput = TextEditingController();

  RuleDocsBundle? _bundle;
  String? _bundleError;
  bool _includeExamples = false;
  bool _includeSchema = false;
  String? _machine;
  ({int lite, int examples, int schema})? _sizes;
  String? _copyNote;

  String _channel = 'authored';
  String? _importedText;
  RuleCheckResult? _check;
  bool _busy = false;
  String? _error;
  String? _notice;

  late final LlmSettings _llm;
  String? _llmReply;
  String? _llmPrompt;

  String _trialType = 'regular';
  bool _trialNoShow = false;
  List<String>? _trialLines;
  String? _trialError;
  String _advancedStage = 'month';

  String _bindTo = '';
  RuleParamFormController? _form;
  List<RuleGrade> _grades = [];
  RuleTarget? _saved;
  String? _savedFor;

  RulesInstitutionService get _service => RulesInstitutionService(widget.db);

  @override
  void initState() {
    super.initState();
    _llm = LlmSettings.fromJsonString(
        UserSettingsRepository(widget.db).getPreferences().llmSettingsJson);
    _paste.addListener(() {
      setState(() {
        if (_check != null && extractRulePackageJson(_paste.text) != _check!.text) {
          _check = null;
          _trialLines = null;
        }
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_bundle != null || _bundleError != null) return;
    RuleDocsBundle.load(DefaultAssetBundle.of(context).loadString).then((b) {
      if (!mounted) return;
      final machine = machineDataText(widget.db);
      setState(() {
        _bundle = b;
        _machine = machine;
        _sizes = b.promptSizes(machine);
      });
    }, onError: (Object e) {
      if (mounted) setState(() => _bundleError = '官方规则文档读取失败：${userErrorMessage(e)}');
    });
  }

  @override
  void dispose() {
    for (final c in [
      _description, _paste, _name, _trialMinutes, _trialGrade, _trialRate, _trialPrior, //
      _advancedInput,
    ]) {
      c.dispose();
    }
    _form?.dispose();
    super.dispose();
  }

  String _message(Object e) => userErrorMessage(e);

  // ------------------------------------------------------------ 第一步：复制给 AI

  String _prompt({String rules = ''}) => _bundle!.buildPrompt(
      machine: _machine ?? machineDataText(widget.db),
      rules: rules,
      includeExamples: _includeExamples,
      includeSchema: _includeSchema);

  Future<void> _copyDocs() async {
    final text = _prompt();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      setState(() => _copyNote = '已复制（${approxChars(text.length)}）。粘贴到任意 AI 对话中，在末尾用中文写清你们机构的规则；'
          'AI 提问时照实回答，最后把它输出的 JSON 粘贴到下面。');
    }
  }

  // ------------------------------------------------------------ 软件内 AI 生成（可选）

  Future<void> _generate({bool fix = false}) async {
    final check = _check;
    final prompt = fix && _llmPrompt != null ? _llmPrompt! : _prompt(rules: _description.text);
    if (!fix && _description.text.trim().isEmpty) {
      setState(() => _error = '请先用中文写下机构的计薪规则');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = fix ? '正在请 AI 按检查错误修改…' : '正在生成，规则较长时可能需要一两分钟…';
    });
    try {
      final reply = await generateRulePackageWithLlm(
        client: widget.llmClient ?? OpenAiCompatibleClient(timeout: const Duration(minutes: 5)),
        settings: _llm,
        prompt: prompt,
        history: fix && _llmReply != null && check != null
            ? [
                (role: 'assistant', content: _llmReply!),
                (role: 'user', content: _bundle!.buildFixPrompt(check.aiText)),
              ]
            : const [],
      );
      if (!mounted) return;
      _llmPrompt = prompt;
      _llmReply = reply;
      final json = extractRulePackageJson(reply);
      if (!json.startsWith('{')) {
        setState(() => _notice = null);
        return;
      }
      _paste.text = json;
      _channel = 'authored';
      _importedText = null;
      setState(() => _notice = null);
      _runCheck();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = _message(e);
          _notice = null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ 第二步：粘贴 / 导入并检查

  Future<void> _importFile() async {
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: '导入规则文件',
        type: FileType.custom,
        allowedExtensions: const ['ttmrule', 'json'],
        withData: true,
      );
      final file = picked?.files.single;
      if (file == null) return;
      final bytes = file.bytes ?? (file.path == null ? null : await File(file.path!).readAsBytes());
      if (bytes == null) throw const AppException('无法读取所选文件');
      final text = utf8.decode(bytes);
      _paste.text = text;
      _channel = 'file';
      _importedText = text;
      _runCheck();
    } on FormatException {
      setState(() => _error = '文件不是 UTF-8 编码的文本，无法作为规则包导入');
    } catch (e) {
      setState(() => _error = _message(e));
    }
  }

  void _runCheck() {
    final channel = _importedText != null && _paste.text == _importedText ? 'file' : 'authored';
    final result = checkRulePackage(_paste.text, channel: channel);
    _channel = channel;
    _form?.dispose();
    _form = null;
    _saved = null;
    _savedFor = null;
    _trialLines = null;
    _trialError = null;
    _error = null;
    if (result.accepted) {
      final decls = ruleParamDecls(result.text);
      _grades = RulesInstitutionService.defaultGrades(decls);
      _bindTo = '';
      _form = RuleParamFormController(decls, ruleParamsWithDefaults(decls, const {}), _grades);
      if (_name.text.trim().isEmpty) _name.text = result.name ?? '';
      final keys = ruleGradeKeys(result.text);
      if (_trialGrade.text.isEmpty && keys.isNotEmpty) _trialGrade.text = keys.first;
    }
    setState(() => _check = result);
  }

  Future<void> _copyProblems() async {
    final check = _check;
    if (check == null || _bundle == null) return;
    await Clipboard.setData(ClipboardData(text: _bundle!.buildFixPrompt(check.aiText)));
    if (mounted) setState(() => _notice = '已复制问题清单，粘贴给 AI 让它修改后输出完整 JSON。');
  }

  // ------------------------------------------------------------ 第四道：试算

  Map<String, Object?> _trialParams() {
    try {
      return _form?.values() ?? const {};
    } on FormatException {
      return const {};
    }
  }

  Rational? _decimal(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty) return null;
    final v = Rational.tryParseDecimal(t);
    if (v == null) throw FormatException('「$t」不是有效的数字');
    return v;
  }

  void _trialSession() {
    final check = _check;
    if (check == null) return;
    try {
      final minutes = int.tryParse(_trialMinutes.text.trim());
      if (_trialType != 'conversion_reward' && (minutes == null || minutes < 0)) {
        throw const FormatException('时长请填整数分钟');
      }
      final input = sessionTrialInput(
        type: _trialType,
        minutes: minutes ?? 0,
        gradeKey: _trialGrade.text.trim(),
        noShow: _trialNoShow,
        customHourlyRate: _decimal(_trialRate),
        rewardHours: _trialType == 'conversion_reward'
            ? (_decimal(_trialMinutes) ?? Rational.one)
            : null,
        priorRegularHours: _decimal(_trialPrior),
      );
      setState(() {
        _trialLines = runRuleTrial(check.text, _trialParams(), 'session', input);
        _trialError = null;
      });
    } catch (e) {
      setState(() {
        _trialLines = null;
        _trialError = _message(e);
      });
    }
  }

  void _trialAdvanced() {
    final check = _check;
    if (check == null) return;
    try {
      final input = parseJson(_advancedInput.text.trim().isEmpty ? '{}' : _advancedInput.text);
      setState(() {
        _trialLines = runRuleTrial(check.text, _trialParams(), _advancedStage, input);
        _trialError = null;
      });
    } on RuleError catch (e) {
      setState(() {
        _trialLines = null;
        _trialError = userErrorMessage(e);
      });
    } catch (e) {
      setState(() {
        _trialLines = null;
        _trialError = _message(e);
      });
    }
  }

  // ------------------------------------------------------------ 保存、绑定、导出

  RuleTarget _ensureImported(RuleCheckResult check) {
    if (_saved != null && _savedFor == check.text) return _saved!;
    final target = _service.importUserPackage(check.text, channel: _channel);
    _saved = target;
    _savedFor = check.text;
    return target;
  }

  void _selectBinding(String value) {
    final decls = ruleParamDecls(_check!.text);
    _form?.dispose();
    _grades = value.isEmpty
        ? RulesInstitutionService.defaultGrades(decls)
        : [for (final g in _service.grades(value)) (key: g.key, label: g.label)];
    _form = RuleParamFormController(decls, ruleParamsWithDefaults(decls, const {}), _grades);
    setState(() => _bindTo = value);
  }

  Future<void> _save() async {
    final check = _check;
    final form = _form;
    if (check == null || form == null) return;
    Map<String, Object?> params;
    try {
      params = form.values();
    } on FormatException catch (e) {
      setState(() => _error = userErrorMessage(e));
      return;
    }
    setState(() => _error = null);
    try {
      if (_bindTo.isEmpty) {
        final client = RulesUi.of(context, widget.db).client;
        if (client == null || client.token == null) {
          setState(() => _error = '请登录并联网后再新建机构，机构编号由服务器分配');
          return;
        }
        final assigned = await client.request('POST', '/v1/institution-codes', {
          'requestId': 'ai-rule-${check.text.hashCode}-${_name.text.hashCode}',
          'name': _name.text.trim(),
        });
        if (!mounted) return;
        final base = _ensureImported(check);
        final id = _service.createInstitution(
          id: assigned['instanceId'] as String,
          publicCode: assigned['code'] as String,
          name: _name.text,
          target: _withParams(base, params),
          grades: _grades,
        );
        if (mounted) Navigator.pop(context, id);
        return;
      }
      final base = _ensureImported(check);
      final target = _withParams(base, params);
      final preview = _service.preview(
          institutionId: _bindTo, target: target, choice: RuleEffectiveChoice.monthStart);
      final ok = await _confirmBinding(preview);
      if (!ok || !mounted) return;
      _service.apply(
          institutionId: _bindTo,
          target: target,
          choice: RuleEffectiveChoice.monthStart,
          reason: '用 AI 制作规则');
      if (mounted) Navigator.pop(context, _bindTo);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  RuleTarget _withParams(RuleTarget t, Map<String, Object?> params) => RuleTarget(
      packageId: t.packageId,
      version: t.version,
      source: t.source,
      contentHash: t.contentHash,
      text: t.text,
      params: params);

  Future<bool> _confirmBinding(RulesChangePreview preview) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认改用这份规则包'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('单节课与延迟权益：${preview.sessionFrom} 起按新规则计算'),
                Text(preview.hasPeriod
                    ? '期间汇总：${preview.periodFrom} 起按新规则计算（当前期间仍按期初规则）'
                    : '本规则没有期间阶段'),
                const SizedBox(height: 8),
                if (preview.sessions.isEmpty && preview.periods.isEmpty)
                  const Text('已记课次的金额不变。')
                else ...[
                  Text('已记课次在副本上重算后，合计变化 ${formatFen(preview.deltaFen)}：'),
                  for (final d in preview.sessions.take(40))
                    Text('${d.date} ${d.student}：${formatFen(d.beforeFen)} → ${formatFen(d.afterFen)}'
                        '${d.settled ? '（已结算，不自动改变，将生成待确认调整）' : ''}'),
                  for (final d in preview.periods.take(20))
                    Text('${d.periodKey} ${d.label}：${formatFen(d.beforeFen)} → ${formatFen(d.afterFen)}'
                        '${d.locked ? '（已锁定，不自动改变）' : ''}'),
                ],
                const SizedBox(height: 8),
                const Text('金额为本机预览，联网同步后以服务器复算结果为准。'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('返回修改')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('确认保存')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _export() async {
    final text = _saved?.text ?? _check?.text ?? extractRulePackageJson(_paste.text);
    if (text.trim().isEmpty) {
      setState(() => _error = '没有可以导出的规则包');
      return;
    }
    try {
      final path = await FilePicker.saveFile(
        dialogTitle: '导出规则文件',
        fileName: ruleFileName(text),
        type: FileType.custom,
        allowedExtensions: const ['ttmrule'],
      );
      if (path == null || path.trim().isEmpty) return;
      final target = path.toLowerCase().endsWith('.ttmrule') ? path : '$path.ttmrule';
      await File(target).writeAsString(text);
      if (mounted) setState(() => _notice = '已导出到 $target');
    } catch (e) {
      if (mounted) setState(() => _error = '导出失败：${_message(e)}');
    }
  }

  // ------------------------------------------------------------ 界面

  Widget _note(String text, {bool error = false, bool ok = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: TextStyle(
                color: error
                    ? Theme.of(context).colorScheme.error
                    : ok
                        ? Colors.green.shade700
                        : Theme.of(context).colorScheme.onSurfaceVariant)),
      );

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );

  List<Widget> _copySection() {
    final sizes = _sizes;
    final total = sizes == null
        ? null
        : sizes.lite + (_includeExamples ? sizes.examples : 0) + (_includeSchema ? sizes.schema : 0);
    return [
        _title('第一步：把官方文档复制给 AI'),
        _note('复制的内容包括：官方规则文档、本机可用数据（各机构的年级代号，不含学生资料）和提示词。'
            '粘贴到任意 AI（豆包、Kimi、DeepSeek 等）后，用中文写清你们机构的计薪规则。'
            '默认复制精简版${sizes == null ? '' : '（${approxChars(sizes.lite)}）'}，不含三份官方规则包全文；'
            'AI 写得不对或想让它参照官方写法时，再勾选「包含完整范例」。'),
        if (_bundleError != null) _note(_bundleError!, error: true),
        Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          FilterChip(
              key: const ValueKey('ai-rule-include-examples'),
              label: Text('包含完整范例${sizes == null ? '' : '（+${approxChars(sizes.examples)}）'}'),
              selected: _includeExamples,
              onSelected: (v) => setState(() => _includeExamples = v)),
          FilterChip(
              key: const ValueKey('ai-rule-include-schema'),
              label: Text('附 JSON Schema${sizes == null ? '' : '（+${approxChars(sizes.schema)}）'}'),
              selected: _includeSchema,
              onSelected: (v) => setState(() => _includeSchema = v)),
          if (total != null)
            Text('本次复制${approxChars(total)}', key: const ValueKey('ai-rule-copy-size')),
          FilledButton.tonalIcon(
            key: const ValueKey('ai-rule-copy-docs'),
            onPressed: _bundle == null ? null : _copyDocs,
            icon: const Icon(Icons.copy_all_outlined),
            label: const Text('复制文档与提示词'),
          ),
        ]),
        if (_copyNote != null) Padding(padding: const EdgeInsets.only(top: 6), child: _note(_copyNote!)),
      ];
  }

  List<Widget> _llmSection() {
    final configured = _llm.isConfigured;
    return [
      _title('可选：用软件已配置的 AI 模型直接生成'),
      if (!configured)
        _note('还没有配置 AI 模型（设置里的 AI 接口）。这一步可以跳过，用上面的「复制给 AI」即可。')
      else ...[
        TextField(
          controller: _description,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(
              labelText: '用中文描述机构的计薪规则',
              hintText: '例如：正式课按年级时薪……试听课每节……鸽子课按……每月超过 40 小时的部分每小时加……',
              border: OutlineInputBorder()),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
              onPressed: _busy || _bundle == null ? null : () => _generate(),
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text('用 ${_llm.model} 生成')),
        ),
        if (_llmReply != null && !extractRulePackageJson(_llmReply!).startsWith('{')) ...[
          _note('AI 需要你先回答这些问题（请把回答补充到上面的描述中，再点生成）：'),
          SelectableText(_llmReply!),
        ],
      ],
    ];
  }

  List<Widget> _pasteSection() => [
        _title('第二步：粘贴 AI 生成的规则包，或导入 .ttmrule 文件'),
        TextField(
          key: const ValueKey('ai-rule-paste'),
          controller: _paste,
          minLines: 5,
          maxLines: 12,
          style: const TextStyle(fontFamily: 'Consolas', fontSize: 12),
          decoration: const InputDecoration(
              labelText: '规则包 JSON',
              hintText: '可以连同 AI 的说明文字一起粘贴，软件会自动取出 JSON',
              border: OutlineInputBorder()),
        ),
        Wrap(spacing: 8, children: [
          TextButton.icon(
              onPressed: _busy ? null : _importFile,
              icon: const Icon(Icons.file_open_outlined),
              label: const Text('导入 .ttmrule 文件')),
          FilledButton.icon(
              key: const ValueKey('ai-rule-check'),
              onPressed: _busy ? null : _runCheck,
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('检查规则包')),
        ]),
      ];

  List<Widget> _resultSection(RuleCheckResult check) {
    if (!check.accepted) {
      return [
        _title('检查结果'),
        _note('未通过检查，共 ${check.problems.length} 个问题。把问题清单复制给 AI，让它修改后输出完整 JSON：', error: true),
        for (var i = 0; i < check.problems.length && i < 30; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SelectableText('${i + 1}. ${check.problems[i].aiText}'),
          ),
        if (check.problems.length > 30) _note('……其余 ${check.problems.length - 30} 个问题包含在复制的清单中'),
        Wrap(spacing: 8, children: [
          FilledButton.tonalIcon(
              key: const ValueKey('ai-rule-copy-problems'),
              onPressed: _bundle == null ? null : _copyProblems,
              icon: const Icon(Icons.copy_outlined),
              label: const Text('复制错误给 AI')),
          if (_llm.isConfigured && _llmReply != null)
            TextButton.icon(
                onPressed: _busy ? null : () => _generate(fix: true),
                icon: const Icon(Icons.auto_fix_high_outlined),
                label: const Text('让 AI 按错误修改')),
        ]),
      ];
    }
    return [
      _title('检查结果'),
      _note(
          '已通过：格式与静态检查；测试样例 ${check.testCount} 条全部通过，覆盖要求 '
          '${check.coverageCovered}/${check.coverageRequired} 项；中文回译如下。请核对回译与机构规则一致，再做第四道「试算」。',
          ok: true),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('中文回译：${check.name ?? ''} ${check.version ?? ''}'),
        initiallyExpanded: true,
        children: [
          Container(
            constraints: const BoxConstraints(maxHeight: 260),
            child: SingleChildScrollView(
              child: SelectableText(check.translation.join('\n')),
            ),
          ),
        ],
      ),
      ..._trialSection(check),
      ..._saveSection(check),
    ];
  }

  List<Widget> _trialSection(RuleCheckResult check) {
    final keys = ruleGradeKeys(check.text);
    return [
      _title('第四道：试算'),
      _note('参数按下方表单（默认值）计算。也可以用「按期间试算」输入某个月的课次，与机构实发工资对照。'),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 140,
          child: DropdownButtonFormField<String>(
            initialValue: _trialType,
            decoration: const InputDecoration(labelText: '课型', border: OutlineInputBorder(), isDense: true),
            items: [
              for (final e in _lessonTypes.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => _trialType = v ?? 'regular'),
          ),
        ),
        SizedBox(
          width: 120,
          child: TextField(
            controller: _trialMinutes,
            decoration: InputDecoration(
                labelText: _trialType == 'conversion_reward' ? '奖励课时' : '时长（分钟）',
                border: const OutlineInputBorder(),
                isDense: true),
          ),
        ),
        SizedBox(
          width: 150,
          child: TextField(
            controller: _trialGrade,
            decoration: InputDecoration(
                labelText: '年级代号',
                helperText: keys.isEmpty ? null : keys.join('、'),
                border: const OutlineInputBorder(),
                isDense: true),
          ),
        ),
        SizedBox(
          width: 130,
          child: TextField(
            controller: _trialRate,
            decoration: const InputDecoration(
                labelText: '自定义时薪（可空）', border: OutlineInputBorder(), isDense: true),
          ),
        ),
        SizedBox(
          width: 130,
          child: TextField(
            controller: _trialPrior,
            decoration: const InputDecoration(
                labelText: '之前累计课时（可空）', border: OutlineInputBorder(), isDense: true),
          ),
        ),
        FilterChip(
            label: const Text('鸽子课'),
            selected: _trialNoShow,
            onSelected: (v) => setState(() => _trialNoShow = v)),
        TextButton.icon(
            key: const ValueKey('ai-rule-trial'),
            onPressed: _trialSession,
            icon: const Icon(Icons.calculate_outlined),
            label: const Text('试算单节课')),
      ]),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('按期间、批量课次或延迟权益试算（JSON 输入，写法同官方文档第八章）'),
        children: [
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _advancedStage,
            decoration: const InputDecoration(labelText: '试算阶段', border: OutlineInputBorder(), isDense: true),
            items: [
              for (final e in _trialStages.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => _advancedStage = v ?? 'month'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _advancedInput,
            minLines: 3,
            maxLines: 8,
            style: const TextStyle(fontFamily: 'Consolas', fontSize: 12),
            decoration: const InputDecoration(
                hintText: '例如：{"period": {"key": "2026-11"}, "timezone": "Asia/Shanghai", "lessons": [{"id": "a", '
                    '"studentId": "s1", "type": "regular", "minutes": 120, "date": "2026-11-03", "utc": "2026-11-03T02:00:00Z"}]}',
                border: OutlineInputBorder()),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                onPressed: _trialAdvanced,
                icon: const Icon(Icons.calculate_outlined),
                label: const Text('试算')),
          ),
        ],
      ),
      if (_trialError != null) _note(_trialError!, error: true),
      if (_trialLines != null)
        Card.outlined(
          margin: const EdgeInsets.only(top: 4),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: SelectableText(_trialLines!.join('\n'), key: const ValueKey('ai-rule-trial-result')),
          ),
        ),
    ];
  }

  List<Widget> _saveSection(RuleCheckResult check) {
    final supported = RulesInstitutionService.frameworkSupported;
    final readOnly = _service.readOnly;
    final form = _form;
    final bindings = supported ? _service.bindings() : const <RuleBindingInfo>[];
    return [
      _title('最后：保存为自制规则包并使用'),
      if (!supported) _note('$rulesUnsupportedReason：可以复制文档、检查、试算和导出规则文件，但暂时不能保存或绑定。', error: true),
      if (readOnly) _note('会员已到期，资料只读：不能保存规则包或新建机构。', error: true),
      _note('保存时软件会为规则包分配本账号的编号（user.…），标为「非官方」；它由你自己维护，不接收官方更新。'),
      if (supported && !readOnly) ...[
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _bindTo,
          decoration: const InputDecoration(labelText: '用于', border: OutlineInputBorder(), isDense: true),
          items: [
            const DropdownMenuItem(value: '', child: Text('新建一个规则机构')),
            for (final b in bindings)
              DropdownMenuItem(
                  value: b.institutionId,
                  child: Text('改用于「${b.institutionName}」（当前：${b.sourceLabel}）',
                      overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => _selectBinding(v ?? ''),
        ),
        const SizedBox(height: 8),
        if (_bindTo.isEmpty) ...[
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: '机构名称', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          Text('年级（由你在机构中增删，规则包只决定每个年级要填哪些价格）', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          RuleGradeListEditor(
              grades: _grades,
              onChanged: (g) => setState(() {
                    _grades = g;
                    form?.setGrades(g);
                  })),
          const SizedBox(height: 8),
        ] else
          _note('这家机构从本月 1 日起改按这份规则包计算；保存前会在资料副本上列出金额变化。'),
        if (form != null) ...[
          Text('参数（已按规则包默认值预填，可修改）', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          RuleParamForm(controller: form),
        ],
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final check = _check;
    final canSave = check != null &&
        check.accepted &&
        RulesInstitutionService.frameworkSupported &&
        !_service.readOnly &&
        !_busy;
    return AlertDialog(
      title: const Text('用 AI 制作规则'),
      content: SizedBox(
        width: 760,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._copySection(),
              ..._llmSection(),
              ..._pasteSection(),
              if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
              if (_notice != null) Padding(padding: const EdgeInsets.only(top: 8), child: _note(_notice!)),
              if (check != null) ..._resultSection(check),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: _note(_error!, error: true)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('关闭')),
        TextButton.icon(
            onPressed: _busy || _paste.text.trim().isEmpty ? null : _export,
            icon: const Icon(Icons.save_alt_outlined),
            label: const Text('导出规则文件')),
        FilledButton(
          key: const ValueKey('ai-rule-save'),
          onPressed: canSave ? _save : null,
          child: Text(_bindTo.isEmpty ? '保存并创建机构' : '保存并绑定'),
        ),
      ],
    );
  }
}
