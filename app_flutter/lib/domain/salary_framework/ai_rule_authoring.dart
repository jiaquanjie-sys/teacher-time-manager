import 'package:salary_rules/salary_rules.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/openai_compatible_client.dart';

/// 官方规则文档的软件内副本（与仓库 docs/salary-rules/v1 逐字节相同，由引擎包的
/// tool/generate_rule_docs.dart 生成，测试核对两者一致）。
const ruleDocsAssetDir = 'assets/salary_rules_docs/v$supportedLanguage';
const ruleDocsGuideAsset = '$ruleDocsAssetDir/guide.md';
const ruleDocsSchemaAsset = '$ruleDocsAssetDir/schema.md';
const ruleDocsPromptAsset = '$ruleDocsAssetDir/prompt-template.md';

const _rulesPlaceholder = '（请在这里用中文完整描述你们机构的计薪规则：正式课、试听课、转化奖励、'
    '鸽子课怎么算，有没有超课时 / 满勤 / 季度等期间奖励，期间怎么划分、何时结算锁定，'
    '哪些课计入统计。说不清的地方 AI 会先提问。）';

/// 官方文档、JSON Schema 与提示词模板。
class RuleDocsBundle {
  RuleDocsBundle({required this.guide, required this.schema, required this.promptTemplate});

  final String guide;
  final String schema;
  final String promptTemplate;

  static Future<RuleDocsBundle> load(Future<String> Function(String asset) loadString) async =>
      RuleDocsBundle(
        guide: await loadString(ruleDocsGuideAsset),
        schema: await loadString(ruleDocsSchemaAsset),
        promptTemplate: await loadString(ruleDocsPromptAsset),
      );

  String _block(String tag) {
    final m = RegExp('```text $tag\\n([\\s\\S]*?)\\n```')
        .firstMatch(promptTemplate.replaceAll('\r\n', '\n'));
    if (m == null) throw const AppException('提示词模板缺失，请重新安装软件');
    return m.group(1)!;
  }

  String get mainPrompt => _block('prompt-main');
  String get fixPrompt => _block('prompt-fix');

  /// 交给 AI 的文档：默认去掉完整范例（三份官方规则包全文），可选加回范例、附 JSON Schema。
  String docs({bool includeExamples = false, bool includeSchema = false}) {
    var text = guide.replaceAll('\r\n', '\n');
    if (!includeExamples) {
      text = text.replaceAllMapped(
          RegExp(r'<!-- generated:(example-[a-z0-9-]+) -->\n[\s\S]*?<!-- /generated:\1 -->'),
          (_) => '（此处省略官方规则包全文，需要时可在软件中勾选「包含完整范例」后重新复制。）');
    }
    return includeSchema ? '$text\n\n${schema.replaceAll('\r\n', '\n')}' : text;
  }

  /// 「复制给 AI」的全文；[rules] 为空时放一段提示老师填写规则的文字。
  /// 默认是精简版（不含完整范例、不附 Schema），需要时再加。
  String buildPrompt({
    required String machine,
    String rules = '',
    bool includeExamples = false,
    bool includeSchema = false,
  }) =>
      mainPrompt
          .replaceAll('{{DOCS}}', docs(includeExamples: includeExamples, includeSchema: includeSchema))
          .replaceAll('{{MACHINE}}', machine)
          .replaceAll('{{RULES}}', rules.trim().isEmpty ? _rulesPlaceholder : rules.trim());

  String buildFixPrompt(String problems) => fixPrompt.replaceAll('{{PROBLEMS}}', problems.trim());

  /// 各复制选项的字数：精简版全文，以及加上完整范例、附 Schema 各多出多少字。
  ({int lite, int examples, int schema}) promptSizes(String machine) {
    final lite = buildPrompt(machine: machine).length;
    return (
      lite: lite,
      examples: buildPrompt(machine: machine, includeExamples: true).length - lite,
      schema: buildPrompt(machine: machine, includeSchema: true).length - lite,
    );
  }
}

/// 字数的中文近似写法，例如「约 8.0 万字」「约 900 字」。
String approxChars(int n) =>
    n >= 10000 ? '约 ${(n / 10000).toStringAsFixed(1)} 万字' : '约 $n 字';

/// 本机可用数据：规则语言与引擎版本、本机各机构的名称与年级代号。不含学生、课次等个人资料。
String machineDataText(Database db) {
  final lines = <String>[
    '规则语言版本：$supportedLanguage（规则包写 "language": $supportedLanguage）',
    '计薪引擎：$engineName@$engineVersion',
    '课型（lesson.type）：regular 正式课、trial 试听课、conversion_reward 转化奖励课；任何课型都可能被标记为鸽子课（lesson.noShow）。',
    '试听类型（trial.kind）：new_sign 新签、expand 扩科；未标记时为空。',
  ];
  final institutions = <String>[];
  try {
    final grades = <String, List<String>>{};
    for (final r in db.select(
        'SELECT institution_id, grade_level, grade_label FROM salary_institution_grade_rates '
        'ORDER BY institution_id, sort_order, grade_level')) {
      grades
          .putIfAbsent(r['institution_id'] as String, () => [])
          .add('${r['grade_level']}（${r['grade_label']}）');
    }
    for (final r in db.select(
        "SELECT id, name, COALESCE(calc_mode, 'legacy') AS calc_mode FROM salary_institutions "
        'WHERE COALESCE(user_visible, 1) = 1 ORDER BY created_at, id')) {
      final list = grades[r['id']] ?? const <String>[];
      institutions.add('- ${r['name']}（${r['calc_mode'] == 'rules' ? '规则包计薪' : '旧算法'}）：'
          '${list.isEmpty ? '还没有年级' : '年级代号 ${list.join('、')}'}');
    }
  } on SqliteException {
    // 极旧的库没有这些列时只给出通用信息。
  }
  lines.add('本机机构与年级代号（grade.key 的取值；规则包年级表的默认值请用这些代号）：');
  if (institutions.isEmpty) {
    lines.add('- 本机还没有机构。常用年级代号：'
        '${gradeLevelLabels.entries.map((e) => '${e.key}（${e.value}）').join('、')}，也可以用 custom_1 这类自定义代号。');
  } else {
    lines.addAll(institutions);
  }
  return lines.join('\n');
}

/// 从 AI 的回复中取出规则包 JSON：去掉 Markdown 代码块标记和前后的说明文字。
String extractRulePackageJson(String reply) {
  var text = reply.trim();
  final fence = RegExp(r'```(?:json|ttmrule)?\s*\n([\s\S]*?)\n\s*```').firstMatch(text);
  if (fence != null) text = fence.group(1)!.trim();
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start < 0 || end <= start) return text;
  return text.substring(start, end + 1);
}

/// 一条检查问题（与引擎把关报告中的问题一一对应）。
class RuleProblem {
  const RuleProblem({required this.code, required this.path, required this.aiText, required this.gate});
  final String code;
  final String path;
  final String aiText;
  final String gate;
}

/// 用户模式四道把关的结果（第四道试算另由 [runRuleTrial] 执行）。
class RuleCheckResult {
  const RuleCheckResult({
    required this.text,
    required this.accepted,
    required this.problems,
    required this.aiText,
    required this.translation,
    required this.testCount,
    required this.coverageRequired,
    required this.coverageCovered,
    this.name,
    this.version,
  });

  /// 检查时使用的规则包文本（已去掉 AI 回复中的多余文字）。
  final String text;
  final bool accepted;
  final List<RuleProblem> problems;

  /// 可以整段复制给 AI 的问题清单。
  final String aiText;
  final List<String> translation;
  final int testCount;
  final int coverageRequired;
  final int coverageCovered;
  final String? name;
  final String? version;
}

/// 在本机用引擎执行用户模式的把关（格式与静态检查、测试与覆盖、中文回译）。
/// [channel] 为 `authored`（粘贴、AI 生成）或 `file`（导入 .ttmrule）。
RuleCheckResult checkRulePackage(String raw, {String channel = 'authored'}) {
  final text = extractRulePackageJson(raw);
  if (text.trim().isEmpty) {
    return RuleCheckResult(
        text: text,
        accepted: false,
        problems: const [
          RuleProblem(code: 'E_JSON', path: '', aiText: '规则包内容为空：请粘贴 AI 输出的完整 JSON', gate: 'format')
        ],
        aiText: '规则包内容为空：请粘贴 AI 输出的完整 JSON',
        translation: const [],
        testCount: 0,
        coverageRequired: 0,
        coverageCovered: 0);
  }
  final out = localSalaryEngine({
    'op': 'gate',
    'package': text,
    'input': {'mode': 'user', 'channel': channel},
  });
  if (out['ok'] != true) {
    final e = out['error'] as Map;
    final message = (e['aiText'] ?? e['message'] ?? '规则包检查失败').toString();
    return RuleCheckResult(
        text: text,
        accepted: false,
        problems: [
          RuleProblem(code: '${e['code']}', path: '${e['path'] ?? ''}', aiText: message, gate: 'format')
        ],
        aiText: message,
        translation: const [],
        testCount: 0,
        coverageRequired: 0,
        coverageCovered: 0);
  }
  final report = out['result'] as Map;
  final gates = {for (final g in (report['gates'] as List).cast<Map>()) g['gate']: g};
  final tests = gates['tests'];
  final coverage = tests?['coverage'] as Map?;
  final package = report['package'] as Map?;
  int count(Object? v) => v is Rational ? v.toSafeInt() ?? 0 : (v is int ? v : 0);
  return RuleCheckResult(
    text: text,
    accepted: report['accepted'] == true,
    problems: [
      for (final p in (report['problems'] as List).cast<Map>())
        RuleProblem(
            code: '${p['code']}',
            path: '${p['path'] ?? ''}',
            aiText: '${p['aiText'] ?? p['message']}',
            gate: '${p['gate']}'),
    ],
    aiText: '${report['aiText']}',
    translation: [
      for (final l in (gates['translation']?['lines'] as List?) ?? const []) '$l',
    ],
    testCount: ((tests?['results'] as List?) ?? const []).length,
    coverageRequired: count(coverage?['required']),
    coverageCovered: count(coverage?['covered']),
    name: package?['name'] as String?,
    version: package?['version'] as String?,
  );
}

/// 第四道把关：用任意数据试算。[stage] 为 session、sessions、period、month、obligations、periodFor。
/// 返回逐行中文结果；数据或规则有误时抛出带中文原因的 [AppException]。
List<String> runRuleTrial(String text, Map<String, Object?> params, String stage, Object? input) {
  final out = localSalaryEngine({
    'op': 'trial',
    'package': text,
    'params': params,
    'input': {'stage': stage, 'input': input},
  });
  if (out['ok'] != true) {
    final e = out['error'] as Map;
    throw AppException('试算失败：${e['aiText'] ?? e['message']}');
  }
  final result = out['result'] as Map;
  final lines = <String>[];
  void describe(Map? r, String prefix) {
    if (r == null) return;
    for (final l in ((r['lines'] as List?) ?? const []).cast<Map>()) {
      lines.add('$prefix${l['line']}（${l['lineId']}）：¥${l['amount']}');
    }
    if (r['total'] != null) lines.add('$prefix合计：¥${r['total']}');
  }

  switch (stage) {
    case 'session':
    case 'period':
      final r = result['result'] as Map;
      if (stage == 'session' && ((r['lines'] as List?) ?? const []).isEmpty) {
        lines.add('这节课没有薪资明细（例如没有写鸽子课处理的鸽子课）。');
      }
      describe(r, '');
    case 'sessions':
      for (final l in (((result['result'] as Map)['lessons'] as List?) ?? const []).cast<Map>()) {
        describe(l, '课次 ${l['lessonId']} · ');
      }
    case 'month':
      final summary = result['summary'] as Map;
      describe(result['period'] as Map?, '期间 · ');
      lines.add('课次 ${summary['lessonCount']} 节，单节合计 ¥${summary['perLessonTotal']}，'
          '被期间替代 ¥${summary['replacedTotal']}，期间明细 ¥${summary['periodTotal']}，'
          '本期合计 ¥${summary['total']}');
    default:
      lines.add(canonicalJson(result['result']));
  }
  return lines;
}

/// 单节课试算的输入。
Map<String, Object?> sessionTrialInput({
  required String type,
  required int minutes,
  String? gradeKey,
  bool noShow = false,
  Rational? customHourlyRate,
  Rational? rewardHours,
  Rational? priorRegularHours,
  String? trialKind,
}) =>
    {
      'lesson': {
        'type': type,
        if (type == 'conversion_reward') 'rewardHours': rewardHours ?? Rational.one else 'minutes': minutes,
        if (noShow) 'noShow': true,
      },
      if (gradeKey != null && gradeKey.isNotEmpty) 'grade': {'key': gradeKey},
      if (customHourlyRate != null || priorRegularHours != null)
        'student': {
          if (customHourlyRate != null) 'customHourlyRate': customHourlyRate,
          if (priorRegularHours != null) 'priorRegularHours': priorRegularHours,
        },
      if (type == 'trial' && trialKind != null) 'trial': {'kind': trialKind, 'converted': true},
    };

/// 规则包年级表参数默认值中出现的年级代号（试算时可选）。
List<String> ruleGradeKeys(String text) {
  try {
    final value = parseJson(text);
    if (value is! Map) return const [];
    final keys = <String>[];
    for (final p in (value['parameters'] as List? ?? const []).cast<Object?>()) {
      if (p is Map && p['type'] == 'grade_columns' && p['default'] is Map) {
        for (final k in (p['default'] as Map).keys) {
          if (!keys.contains(k)) keys.add('$k');
        }
      }
    }
    return keys;
  } catch (_) {
    return const [];
  }
}

/// 导出文件名：规则包名称去掉文件名中不允许的字符。
String ruleFileName(String text) {
  var name = '规则包';
  try {
    final value = parseJson(text);
    if (value is Map && value['name'] is String && (value['name'] as String).trim().isNotEmpty) {
      name = (value['name'] as String).trim();
    }
  } catch (_) {}
  return '${name.replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), '_')}.ttmrule';
}

/// 可选增强：用软件已有的 AI 模型配置生成规则包。不是必需路径；未配置时抛出 [AppException]。
///
/// [history] 是之前的对话（用于「按错误修改」）：交替的 AI 回复与老师 / 软件的追问。
Future<String> generateRulePackageWithLlm({
  required OpenAiCompatibleClient client,
  required LlmSettings settings,
  required String prompt,
  List<({String role, String content})> history = const [],
}) async {
  if (!settings.isConfigured) {
    throw const AppException('还没有配置 AI 模型：请在「设置」里填写接口地址、模型名和 API Key，或改用「复制给 AI」');
  }
  return client.completeChat(
    settings: settings,
    messages: [
      {'role': 'user', 'content': prompt},
      for (final m in history) {'role': m.role, 'content': m.content},
    ],
    maxTokens: 8192,
    temperature: 0.2,
  );
}
