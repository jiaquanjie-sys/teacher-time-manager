import 'calculator.dart';
import 'errors.dart';
import 'explain.dart';
import 'gates.dart';
import 'identity.dart';
import 'json.dart';
import 'json_access.dart';
import 'legacy_convert.dart';
import 'limits.dart';
import 'package.dart';
import 'semantic_suite.dart';
import 'test_runner.dart';
import 'translate.dart';
import 'trial.dart';
import 'versioning.dart';

const Set<String> engineOps = {
  'engineInfo', 'check', 'session', 'sessions', 'period', 'periodFor', //
  'obligations', 'runTests', 'gate', 'canonical', 'translate', 'identity',
  'versionCheck', 'trial', 'semanticSuite', 'legacyConvert', 'explain',
};

/// JSON 进、JSON 出的统一入口（供 `dart compile js` 后在 Node 中调用，任务 04）。
///
/// 请求：`{"op": "...", "package": "<规则包 JSON 文本>" 或对象, "params": {...},
/// "input": {...}, "options": {"stepBudget": N}}`。
/// 响应：`{"ok": true, "result": ...}` 或 `{"ok": false, "error": {...}}`，
/// 以规范化 JSON 输出，数字为精确十进制。
String handleJsonRequest(String requestText) {
  try {
    final request = asObject(parseJson(requestText, source: '请求'), '', '请求');
    return canonicalJson({'ok': true, 'result': handleRequest(request)});
  } on RuleError catch (e) {
    return canonicalJson({'ok': false, 'error': e.toJson()});
  } catch (e) {
    return canonicalJson({
      'ok': false,
      'error': RuleError('E_INTERNAL', '引擎内部错误：$e').toJson(),
    });
  }
}

Object? handleRequest(Map<String, Object?> request) {
  checkKeys(
      request, const {'op', 'package', 'params', 'input', 'options'}, '', '请求');
  final op = requireString(request, 'op', '', '请求');
  if (!engineOps.contains(op)) {
    throw RuleError('E_REQUEST', '不支持的操作「$op」；可选：${engineOps.join('、')}',
        path: '/op');
  }
  if (op == 'engineInfo') {
    return {
      'engine': engineName,
      'version': engineVersion,
      'language': supportedLanguage
    };
  }
  if (op == 'legacyConvert') return convertLegacyInstitution(request['input']);
  var limits = const EngineLimits();
  if (request['options'] != null) {
    final options = asObject(request['options'], '/options', 'options');
    checkKeys(options, const {'stepBudget'}, '/options', 'options');
    final budget = optionalInt(options, 'stepBudget', '/options', 'options',
        min: 1, max: limits.stepBudget);
    limits = limits.copyWith(stepBudget: budget);
  }
  final rawPackage = request['package'];
  if (op == 'gate') {
    return runGates(rawPackage, request['input'], limits: limits);
  }
  final package = rawPackage is String
      ? RulePackage.load(rawPackage, limits: limits)
      : RulePackage.fromValue(rawPackage, limits: limits);
  switch (op) {
    case 'check':
      return describePackage(package);
    case 'runTests':
      final results = runPackageTests(package, limits: limits);
      return {
        'passed': results.every((r) => r.passed),
        'results': [for (final r in results) r.toJson()],
      };
    case 'canonical':
      return canonicalForm(package);
    case 'translate':
      final lines = translatePackage(package);
      return {'lines': lines, 'text': lines.join('\n')};
    case 'identity':
      return _identity(package, request['input']);
    case 'versionCheck':
      final input = asObject(request['input'], '/input', '版本检查请求');
      checkKeys(input, const {'previous'}, '/input', '版本检查请求');
      final previous = input['previous'];
      return checkVersionChange(
          previous is String
              ? RulePackage.load(previous, limits: limits)
              : RulePackage.fromValue(previous, limits: limits),
          package);
    case 'semanticSuite':
      return runSemanticSuite(package,
          params: request['params'], limits: limits);
    case 'explain':
      return explainPackage(package,
          params: request['params'], input: request['input'], limits: limits);
  }
  final engine =
      SalaryRuleEngine(package, params: request['params'], limits: limits);
  final input = request['input'];
  switch (op) {
    case 'session':
      return engine.session(input);
    case 'sessions':
      return engine.sessions(input);
    case 'period':
      return engine.period(input);
    case 'periodFor':
      return engine.periodFor(input);
    case 'trial':
      return runTrial(engine, input);
    default:
      return engine.obligations(input);
  }
}

Map<String, Object?> _identity(RulePackage package, Object? raw) {
  const path = '/input';
  final input = asObject(raw, path, '导入身份请求');
  checkKeys(input, const {'channel', 'existing', 'random'}, path, '导入身份请求');
  final existing = input['existing'] == null
      ? const <Object?>[]
      : asArray(input['existing'], pointer(path, 'existing'), 'existing');
  return resolveImport(package,
      channel: requireString(input, 'channel', path, '导入身份请求'),
      existing: [
        for (var i = 0; i < existing.length; i++)
          ExistingPackage.parse(
              existing[i], pointer(pointer(path, 'existing'), i)),
      ],
      random: optionalString(input, 'random', path, '导入身份请求'));
}

Map<String, Object?> describePackage(RulePackage package) => {
      'id': package.id,
      'name': package.name,
      'version': package.version,
      'language': supportedLanguage,
      'source': package.source,
      'scope': package.scope,
      'digest': package.digest,
      'nodeCount': package.nodeCount,
      'parameters': package.parameters.keys.toList(),
      'customFields': [for (final f in package.fields.values) f.id],
      'session': {
        for (final b in package.sessionBranches.values)
          b.name: [for (final l in b.lines) l.lineId],
      },
      'obligations': [for (final t in package.obligations) t.id],
      if (package.obligations.isNotEmpty)
        'obligationSettlement': {
          for (final t in package.obligations) t.id: t.settlement
        },
      if (package.periodDefinition != null)
        'periodDefinition': package.periodDefinition!.toJson(),
      if (package.period != null)
        'period': {
          'lines': [
            for (final l in package.period!.lines)
              {
                'lineId': l.lineId,
                'settlement': l.settlement,
                'mode': l.effectiveMode,
              },
          ],
          'replaces': package.period!.replaces.length,
        },
      'tests': package.tests.length,
      'engine': engineVersion,
    };
