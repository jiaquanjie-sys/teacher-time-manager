import 'calculator.dart';
import 'coverage_recorder.dart';
import 'errors.dart';
import 'json_access.dart';
import 'limits.dart';
import 'package.dart';
import 'rational.dart';

/// 测试样例在没有写期间时区时使用的默认时区（账号默认时区，方案第十二节第 11 条）。
const String defaultTestTimezone = 'Asia/Shanghai';

class RuleTestResult {
  const RuleTestResult(this.name, this.passed, this.message);

  final String name;
  final bool passed;
  final String message;

  Map<String, Object?> toJson() =>
      {'name': name, 'passed': passed, 'message': message};
}

const Set<String> _stageKeys = {
  'session',
  'sessions',
  'period',
  'month',
  'obligations'
};

/// 逐条运行规则包自带的 `tests`；任一条不符即判定失败，并给出「预期 X，实际 Y」。
///
/// 提供 [coverage] 时同时记录测试走到的分支与边界（第二道把关的覆盖检查）。
List<RuleTestResult> runPackageTests(RulePackage package,
    {EngineLimits limits = const EngineLimits(), CoverageRecorder? coverage}) {
  final results = <RuleTestResult>[];
  for (var i = 0; i < package.tests.length; i++) {
    final path = pointer('/tests', i);
    final test = asObject(package.tests[i], path, '测试样例');
    final name = optionalString(test, 'name', path, '测试样例') ?? '第 ${i + 1} 条';
    try {
      results.add(_runOne(package, test, path, name, limits, coverage));
    } on RuleError catch (e) {
      results.add(RuleTestResult(name, false, e.aiText));
    }
  }
  return results;
}

/// 测试样例使用的计算阶段（session、sessions、period、month、obligations 之一）。
String? testStageOf(Object? test) {
  if (test is! Map<String, Object?>) return null;
  final stages = test.keys.where(_stageKeys.contains).toList();
  return stages.length == 1 ? stages.single : null;
}

RuleTestResult _runOne(RulePackage package, Map<String, Object?> test,
    String path, String name, EngineLimits limits, CoverageRecorder? coverage) {
  checkKeys(
      test,
      {'name', 'params', 'expect', 'expectError', 'description', ..._stageKeys},
      path,
      '测试样例');
  final stages = test.keys.where(_stageKeys.contains).toList();
  if (stages.length != 1) {
    throw RuleError(
        'E_TEST', '测试样例必须且只能包含 session、sessions、period、month、obligations 之一',
        path: path);
  }
  final stage = stages.single;
  final expectError = optionalString(test, 'expectError', path, '测试样例');
  if ((expectError == null) == (test['expect'] == null)) {
    throw RuleError('E_TEST', '测试样例必须二选一写 expect 或 expectError', path: path);
  }
  Map<String, Object?> result;
  try {
    final engine = SalaryRuleEngine(package,
        params: test['params'], limits: limits, coverage: coverage);
    result = _run(engine, stage, test[stage], pointer(path, stage));
  } on RuleError catch (e) {
    if (expectError != null) {
      return e.code == expectError
          ? RuleTestResult(name, true, '按预期报错 ${e.code}')
          : RuleTestResult(
              name, false, '预期报错 $expectError，实际报错 ${e.code}：${e.message}');
    }
    rethrow;
  }
  if (expectError != null) {
    return RuleTestResult(name, false, '预期报错 $expectError，实际计算成功');
  }
  final expect = asObject(test['expect'], pointer(path, 'expect'), 'expect');
  final failures = <String>[];
  switch (stage) {
    case 'sessions':
      final byLesson = result['byLesson'] as Map<String, Object?>;
      final lessons = {
        for (final l in result['lessons'] as List<Object?>)
          (l as Map)['lessonId']: l
      };
      for (final entry in expect.entries) {
        final lesson = lessons[entry.key];
        if (lesson == null || byLesson[entry.key] == null) {
          failures.add('没有课次「${entry.key}」的计价结果');
          continue;
        }
        _compareLines(asObject(entry.value, pointer(path, 'expect'), '课次预期'),
            lesson as Map<String, Object?>, failures,
            prefix: '${entry.key}.');
      }
    case 'obligations':
      _compareObligations(expect, result, failures);
    default:
      _compareLines(expect, result, failures);
  }
  return failures.isEmpty
      ? RuleTestResult(name, true, '通过')
      : RuleTestResult(name, false, failures.join('；'));
}

Map<String, Object?> _run(
    SalaryRuleEngine engine, String stage, Object? raw, String path) {
  switch (stage) {
    case 'session':
      return engine.session(raw);
    case 'sessions':
      return engine.sessions(raw);
    case 'obligations':
      return engine.obligations(raw);
    case 'period':
      final input = Map.of(asObject(raw, path, 'period 测试输入'));
      input['timezone'] ??= defaultTestTimezone;
      return engine.period(input);
    default:
      final month = asObject(raw, path, 'month 测试输入');
      checkKeys(
          month,
          const {
            'key', 'date', 'timezone', 'lessons', 'students', 'grades',
            'institution', //
            'fields', 'events',
          },
          path,
          'month 测试输入');
      return engine.period({
        for (final e in month.entries)
          if (e.key != 'key' && e.key != 'date') e.key: e.value,
        'period': {
          if (month['key'] != null) 'key': month['key'],
          if (month['date'] != null) 'date': month['date'],
        },
        'timezone': month['timezone'] ?? defaultTestTimezone,
      });
  }
}

/// 预期的键可以是 lineId 或显示名称（`line`）；`$total` 表示合计；值为 null 表示该明细不应出现。
void _compareLines(Map<String, Object?> expect, Map<String, Object?> result,
    List<String> failures,
    {String prefix = ''}) {
  final lines = [
    for (final l in result['lines'] as List<Object?>) l as Map<String, Object?>
  ];
  for (final entry in expect.entries) {
    String? actual;
    if (entry.key == r'$total') {
      actual = result['total'] as String;
    } else if (entry.key == r'$replacedCount') {
      final count = (result['replaced'] as List<Object?>?)?.length ?? 0;
      _compareNumber('$prefix${entry.key}', entry.value,
          Rational.fromInt(count).toFixed(2), failures);
      continue;
    } else {
      final matches = lines
          .where((l) => l['lineId'] == entry.key || l['line'] == entry.key);
      actual = matches.isEmpty ? null : matches.first['amount'] as String;
    }
    _compareNumber('$prefix${entry.key}', entry.value, actual, failures);
  }
}

void _compareNumber(
    String label, Object? expected, String? actual, List<String> failures) {
  if (expected == null) {
    if (actual != null) failures.add('「$label」预期没有这条明细，实际 $actual');
    return;
  }
  if (expected is! Rational) {
    failures.add('「$label」的预期值必须是数字');
    return;
  }
  if (actual == null) {
    failures.add('「$label」预期 ${expected.toCanonicalString()}，实际没有这条明细');
    return;
  }
  final actualValue = Rational.tryParseDecimal(actual)!;
  if (actualValue != expected) {
    failures.add(
        '「$label」预期 ${expected.toCanonicalString()}，实际 ${actualValue.toCanonicalString()}');
  }
}

void _compareObligations(Map<String, Object?> expect,
    Map<String, Object?> result, List<String> failures) {
  final byId = result['byId'] as Map<String, Object?>;
  for (final entry in expect.entries) {
    if (entry.key == r'$redemptions') {
      final count = (result['redemptions'] as List<Object?>).length;
      if (entry.value is! Rational ||
          (entry.value as Rational) != Rational.fromInt(count)) {
        failures.add('兑现次数预期 ${entry.value}，实际 $count');
      }
      continue;
    }
    final actual = byId[entry.key] as Map<String, Object?>?;
    if (actual == null) {
      failures.add('没有权益「${entry.key}」');
      continue;
    }
    final want = entry.value;
    if (want is! Map<String, Object?>) {
      failures.add('权益「${entry.key}」的预期必须是对象');
      continue;
    }
    for (final field in want.entries) {
      final a = actual[field.key];
      final ok = field.value is Rational && a is Rational
          ? field.value == a
          : field.value == a ||
              (field.value is Rational &&
                  a is int &&
                  field.value == Rational.fromInt(a));
      if (!ok)
        failures.add('权益「${entry.key}」的 ${field.key} 预期 ${field.value}，实际 $a');
    }
  }
}
