import 'dart:convert';

import 'calculator.dart';
import 'coverage.dart';
import 'coverage_recorder.dart';
import 'errors.dart';
import 'identity.dart';
import 'json.dart';
import 'json_access.dart';
import 'limits.dart';
import 'package.dart';
import 'semantic_suite.dart';
import 'test_runner.dart';
import 'translate.dart';
import 'trial.dart';
import 'versioning.dart';

/// 把关模式：自制与导入的用户包走四道把关；投稿包与官方包另外必须通过平台语义测试集。
const Map<String, String> gateModes = {
  'user': '用户规则包（自制、文件、分享码）',
  'submission': '投稿审核（申请转为官方）',
  'official': '官方规则包（后台发布、官方目录）',
};

const Map<String, String> gateTitles = {
  'format': '第一道：格式与静态检查',
  'tests': '第二道：测试样例与覆盖检查',
  'translation': '第三道：中文回译',
  'semantic': '平台语义测试集',
  'version': '版本规则',
  'trial': '第四道：试算',
};

/// 统一加载流程：无论来自官方、自制、文件、分享码还是 AI，都走同一套检查（方案第十节）。
///
/// [rawPackage] 为规则包文本或已解析的对象。[input] 字段：
/// - `mode`：`user` | `submission` | `official`（必填）；
/// - `channel`：来源渠道，见 [packageChannels]（必填）；
/// - `signatureVerified`：官方目录渠道由调用方在引擎外验证签名后填写；
/// - `params`：试算使用的参数（不填用默认值）；平台语义测试集只用规则包自己的
///   `semanticParams`（投稿与官方模式必填）；
/// - `previous`：同一规则包的上一版本（文本或对象），填写时检查版本规则；
/// - `trial`：`{"stage", "input"}`，填写时执行试算（试算失败不影响是否通过）。
///
/// 返回每道把关的结果、全部问题（每条都带错误码、位置和可直接复制给 AI 的中文）
/// 以及汇总的 `aiText`。
Map<String, Object?> runGates(Object? rawPackage, Object? rawInput,
    {EngineLimits limits = const EngineLimits()}) {
  const inputPath = '/input';
  final input = asObject(rawInput, inputPath, '把关请求');
  checkKeys(
      input,
      const {
        'mode',
        'channel',
        'signatureVerified',
        'params',
        'previous',
        'trial'
      },
      inputPath,
      '把关请求');
  final mode = requireString(input, 'mode', inputPath, '把关请求');
  if (!gateModes.containsKey(mode)) {
    throw RuleError(
        'E_REQUEST', '把关模式「$mode」不支持；可选：${gateModes.keys.join('、')}',
        path: pointer(inputPath, 'mode'));
  }
  final channel = requireString(input, 'channel', inputPath, '把关请求');
  if (!packageChannels.containsKey(channel)) {
    throw RuleError(
        'E_REQUEST', '不认识的来源渠道「$channel」；可选：${packageChannels.keys.join('、')}',
        path: pointer(inputPath, 'channel'));
  }
  if ((mode == 'official') != officialChannels.contains(channel)) {
    throw RuleError(
        'E_REQUEST',
        mode == 'official'
            ? 'official 模式只用于 ${officialChannels.join('、')} 渠道'
            : '${officialChannels.join('、')} 渠道必须使用 official 模式',
        path: pointer(inputPath, 'mode'));
  }
  final signatureVerified =
      optionalBool(input, 'signatureVerified', inputPath, '把关请求') ?? false;

  final gates = <Map<String, Object?>>[];
  final problems = <Map<String, Object?>>[];
  void addGate(String gate, String status, List<RuleError> errors,
      [Map<String, Object?> extra = const {}]) {
    gates.add({
      'gate': gate,
      'title': gateTitles[gate],
      'status': status,
      ...extra,
      'errors': [for (final e in errors) e.toJson()],
    });
    for (final e in errors) {
      problems.add({...e.toJson(), 'gate': gate});
    }
  }

  // 第一道：格式与静态检查。尽量一次列出多个问题，方便交给 AI 一起修改。
  final formatErrors = <RuleError>[];
  Map<String, Object?>? root;
  RulePackage? package;
  try {
    if (rawPackage is String) {
      final bytes = utf8.encode(rawPackage).length;
      if (bytes > limits.maxPackageBytes) {
        throw RuleError('E_LIMIT_SIZE',
            '规则包大小 ${(bytes / 1024).toStringAsFixed(1)} KB，超过上限 ${limits.maxPackageBytes ~/ 1024} KB');
      }
      root = asObject(parseJson(rawPackage, source: '规则包'), '', '规则包');
    } else {
      root = asObject(rawPackage, '', '规则包');
    }
  } on RuleError catch (e) {
    formatErrors.add(e);
  }
  if (root != null) {
    final id = root['id'];
    final source = root['source'];
    if (id is String) {
      formatErrors.addAll(identityErrors(
          id: id,
          source: source is String ? source : null,
          channel: channel,
          signatureVerified: signatureVerified));
    }
    try {
      package = RulePackage.fromValue(root, limits: limits);
    } on RuleError catch (e) {
      formatErrors.add(e);
    }
    formatErrors.addAll(_testPresenceErrors(root, package));
  }
  addGate('format', formatErrors.isEmpty ? 'passed' : 'failed', formatErrors);

  Map<String, Object?>? summary;
  if (package == null) {
    for (final gate in const ['tests', 'translation']) {
      addGate(gate, 'skipped', const [], {'note': '规则包无法加载，未执行'});
    }
  } else {
    summary = {
      'id': package.id,
      'name': package.name,
      'version': package.version,
      'language': supportedLanguage,
      'source': package.source,
      'scope': package.scope,
      'contentHash': package.digest,
      'computationDigest': computationDigest(package),
      'nodeCount': package.nodeCount,
    };

    // 第二道：跑测试样例并做覆盖检查。
    if (package.tests.isEmpty) {
      addGate('tests', 'failed', const [], {'note': '没有测试样例，见第一道的问题'});
    } else {
      final recorder = CoverageRecorder();
      final results =
          runPackageTests(package, limits: limits, coverage: recorder);
      final testErrors = <RuleError>[
        for (var i = 0; i < results.length; i++)
          if (!results[i].passed)
            RuleError('E_TEST_FAILED',
                '测试样例「${results[i].name}」未通过：${results[i].message}',
                path: pointer('/tests', i)),
      ];
      final items = coverageItems(package, recorder);
      final missing = items.where((i) => !i.covered).toList();
      testErrors.addAll(missing.map((i) => i.toError()));
      addGate('tests', testErrors.isEmpty ? 'passed' : 'failed', testErrors, {
        'results': [for (final r in results) r.toJson()],
        'coverage': {
          'passed': missing.isEmpty,
          'required': items.length,
          'covered': items.length - missing.length,
          'items': [for (final i in items) i.toJson()],
        },
      });
    }

    // 第三道：中文回译。
    final lines = translatePackage(package);
    addGate('translation', 'passed', const [],
        {'lines': lines, 'text': lines.join('\n')});

    if (mode != 'user' && package.semanticParams == null) {
      addGate('semantic', 'failed', [
        RuleError(
            'E_SEMANTIC_PARAMS',
            '官方规则包和投稿规则包必须在顶层 semanticParams 中提供一套有代表性的参数'
                '（与 params 写法相同：年级表至少写一个年级并填满每一列，档位、比例等都写上实际会用的值），'
                '平台语义测试集用它运行；它不参与计薪',
            path: '/semanticParams')
      ]);
    } else if (mode != 'user') {
      final suite = runSemanticSuite(package,
          params: package.semanticParams, limits: limits);
      final suiteErrors = [
        for (final e in suite['errors'] as List<Object?>)
          _errorFromJson(e as Map<String, Object?>)
      ];
      addGate(
          'semantic', suiteErrors.isEmpty ? 'passed' : 'failed', suiteErrors, {
        'version': suite['version'],
        'checks': suite['checks'],
      });
    }

    final previousRaw = input['previous'];
    if (previousRaw != null) {
      try {
        final previous = previousRaw is String
            ? RulePackage.load(previousRaw, limits: limits)
            : RulePackage.fromValue(previousRaw, limits: limits);
        final report = checkVersionChange(previous, package);
        final versionErrors = [
          for (final e in report['errors'] as List<Object?>)
            _errorFromJson(e as Map<String, Object?>)
        ];
        addGate('version', versionErrors.isEmpty ? 'passed' : 'failed',
            versionErrors, {
          for (final e in report.entries)
            if (e.key != 'errors' && e.key != 'passed') e.key: e.value,
        });
      } on RuleError catch (e) {
        addGate('version', 'failed', [
          RuleError(
              'E_VERSION_PREVIOUS', '上一版本（input.previous）无法加载：${e.aiText}',
              path: pointer(inputPath, 'previous'))
        ]);
      }
    }

    final trial = input['trial'];
    if (trial != null) {
      try {
        final engine =
            SalaryRuleEngine(package, params: input['params'], limits: limits);
        gates.add({
          'gate': 'trial',
          'title': gateTitles['trial'],
          'status': 'passed',
          'result': runTrial(engine, trial),
          'errors': const <Object?>[],
        });
      } on RuleError catch (e) {
        gates.add({
          'gate': 'trial',
          'title': gateTitles['trial'],
          'status': 'failed',
          'note': '试算失败不影响是否通过把关，请检查试算数据或规则',
          'errors': [e.toJson()],
        });
      }
    }
  }

  final accepted = problems.isEmpty;
  final name = summary == null ? '' : '「${summary['name']}」';
  return {
    'accepted': accepted,
    'mode': mode,
    'channel': channel,
    'package': summary,
    'gates': gates,
    'problems': problems,
    'aiText': accepted
        ? '规则包$name通过了全部检查（${gateModes[mode]}）。'
        : '规则包$name未通过检查，共 ${problems.length} 个问题，请逐条修改后重新提交：\n'
            '${[
            for (var i = 0; i < problems.length; i++)
              '${i + 1}. ${problems[i]['aiText']}'
          ].join('\n')}',
  };
}

RuleError _errorFromJson(Map<String, Object?> json) =>
    RuleError(json['code'] as String, json['message'] as String,
        path: json['path'] as String? ?? '',
        via: [
          for (final v in (json['via'] as List<Object?>?) ?? const [])
            v as String
        ]);

/// `tests` 必填，且每个计算阶段至少有一条测试（方案第七节）。
List<RuleError> _testPresenceErrors(
    Map<String, Object?> root, RulePackage? package) {
  final tests = root['tests'];
  if (tests is! List<Object?> || tests.isEmpty) {
    return [
      RuleError('E_TESTS_MISSING',
          '规则包没有测试样例（tests）；每个规则包都必须写测试样例，至少覆盖每个计算阶段，并写明预期金额',
          path: '/tests')
    ];
  }
  if (package == null) return const [];
  final stages = {for (final t in tests) testStageOf(t)};
  return [
    if (package.sessionBranches.isNotEmpty &&
        !stages.contains('session') &&
        !stages.contains('sessions'))
      RuleError('E_TESTS_STAGE', '规则包有单节课阶段（session），但没有 session 或 sessions 测试',
          path: '/tests'),
    if (package.period != null &&
        !stages.contains('period') &&
        !stages.contains('month'))
      RuleError(
          'E_TESTS_STAGE', '规则包有期间阶段（period 或 monthly），但没有 period 或 month 测试',
          path: '/tests'),
    if (package.obligations.isNotEmpty && !stages.contains('obligations'))
      RuleError('E_TESTS_STAGE',
          '规则包有延迟权益（obligations 或 conversionReward），但没有 obligations 测试',
          path: '/tests'),
  ];
}

/// 规范化文本与摘要：签名、存储与比对都使用这份文本的 UTF-8 字节。
Map<String, Object?> canonicalForm(RulePackage package) {
  final text = canonicalJson(package.value);
  return {
    'id': package.id,
    'version': package.version,
    'language': supportedLanguage,
    'source': package.source,
    'canonical': text,
    'contentHash': package.digest,
    'computationDigest': computationDigest(package),
  };
}
