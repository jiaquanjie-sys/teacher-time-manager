import 'package:salary_rules/salary_rules.dart';
import 'package:salary_rules/src/compiler.dart';
import 'package:salary_rules/src/expr.dart';
import 'package:salary_rules/src/params.dart';
import 'package:test/test.dart';

Rational r(String text) => Rational.tryParseDecimal(text)!;

Object? j(String text) => parseJson(text);

/// 在不做阶段作用域检查的情况下编译并计算一个表达式，用于逐个积木测试。
Object? evalExpr(
  String expr, {
  String params = '[]',
  String values = '{}',
  String definitions = '{}',
  Map<String, Object?> vars = const {},
  int budget = 100000,
}) {
  const limits = EngineLimits();
  final decls = <String, ParamDecl>{
    for (final p in j(params) as List<Object?>)
      (p as Map<String, Object?>)['key'] as String:
          ParamDecl.parse(p, '/parameters', limits),
  };
  final compiler = Compiler(
    params: decls,
    fields: const {},
    definitions: j(definitions) as Map<String, Object?>,
    limits: limits,
  );
  final compiled = compiler.compile(j(expr), '/expr');
  final resolved = ResolvedParams.resolve(decls, j(values), limits);
  final ctx =
      EvalContext(vars: vars, params: resolved.values, stepBudget: budget);
  return compiled.expr.evaluate(ctx);
}

RuleError errorOf(void Function() body) {
  try {
    body();
  } on RuleError catch (e) {
    return e;
  }
  fail('预期抛出 RuleError，实际没有报错');
}

Matcher throwsRule(String code) =>
    throwsA(isA<RuleError>().having((e) => e.code, 'code', code));

/// 给规则包正文补上必需的头部字段。
String pkg(String body, {String id = 'test.pkg'}) =>
    '{"format":"ttm-salary-rule","language":1,"id":"$id","name":"测试","version":"1.0.0",$body}';

RulePackage load(String body) => RulePackage.load(pkg(body));

SalaryRuleEngine engineFor(String body, {String? params}) =>
    SalaryRuleEngine(load(body), params: params == null ? null : j(params));

/// 只有一个正式课分支的规则包，金额为 [amount] 表达式。
String regularOnly(String amount, {String extra = ''}) =>
    '${extra.isEmpty ? '' : '$extra,'}"session":{"regular":{"lineId":"regular","line":"正式课","amount":$amount}}';

String amountOf(Map<String, Object?> result, String lineId) =>
    (result['amounts'] as Map<String, Object?>)[lineId] as String;
