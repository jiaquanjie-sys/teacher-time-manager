import 'dart:io';

import 'package:salary_rules/salary_rules.dart';
import 'package:salary_rules/src/compiler.dart';
import 'package:salary_rules/src/identity.dart';
import 'package:salary_rules/src/json_access.dart';
import 'package:salary_rules/src/lines.dart';
import 'package:salary_rules/src/obligation_template.dart';
import 'package:salary_rules/src/package.dart';
import 'package:salary_rules/src/params.dart';
import 'package:salary_rules/src/period_definition.dart';
import 'package:test/test.dart';

import 'gates_test.dart' show gateSamplesDir;
import 'schema_validator.dart';
import 'support.dart';

/// `rule-packs/schema/ttmrule.schema.json` 与引擎结构检查必须一致。
void main() {
  final schema = parseJson(File('../../rule-packs/schema/ttmrule.schema.json')
      .readAsStringSync()) as Map<String, Object?>;
  final defs = schema[r'$defs'] as Map<String, Object?>;
  final validator = SchemaValidator(schema);

  Map<String, Object?> props(Object? s) =>
      (s as Map<String, Object?>)['properties'] as Map<String, Object?>;
  Set<Object?> enumOf(Object? s) =>
      ((s as Map<String, Object?>)['enum'] as List<Object?>).toSet();

  test('top-level fields and required fields', () {
    expect(props(schema).keys.toSet(), RulePackage.topLevelKeys);
    expect((schema['required'] as List).toSet(),
        {'format', 'language', 'id', 'name', 'version', 'tests'});
    expect(enumOf(props(schema)['source']), packageSources);
    expect(props(props(schema)['session']).keys.toSet(),
        sessionBranchLabels.keys.toSet());
  });

  test('expression operators are exactly the engine whitelist', () {
    final object = ((defs['expr'] as Map)['anyOf'] as List).last as Map;
    expect(enumOf(object['propertyNames']), ruleOps);
  });

  test('parameter, column, field, line, period and obligation vocabularies',
      () {
    expect(enumOf(props(defs['parameter'])['type']), parameterTypes);
    expect(enumOf(props(defs['column'])['type']), columnTypes);
    expect(enumOf(props(defs['customField'])['type']),
        scalarTypeLabels.keys.toSet());
    expect(enumOf(props(defs['customField'])['owner']), FieldDecl.owners);
    expect(enumOf(defs['lineKind']), lineKinds);
    expect(enumOf(defs['lineMode']), lineModes);
    expect(enumOf(props(defs['periodLine'])['settlement']), settlementModes);
    expect(enumOf(props(defs['periodDefinition'])['type']),
        {...periodTypes, 'monthly'});
    expect(enumOf(props(defs['periodDefinition'])['weekStart']),
        weekdayNames.toSet());
    final obligation = props(defs['obligation']);
    expect(obligation.keys.toSet(), ObligationTemplate.keys);
    expect(enumOf(obligation['on']), obligationCreateEvents);
    for (final policy in obligationPolicies.entries) {
      expect(enumOf(obligation[policy.key]), policy.value, reason: policy.key);
    }
    expect(enumOf(obligation['redeemAs']), sessionBranchLabels.keys.toSet());
  });

  test('id, version, identifier and lineId patterns agree with the engine', () {
    bool schemaMatches(Object? s, String v) =>
        RegExp((s as Map<String, Object?>)['pattern'] as String).hasMatch(v) &&
        v.length <= ((s['maxLength'] as Rational?)?.toSafeInt() ?? 1 << 30);
    for (final v in [
      'user.0123456789abcdef0123456789abcdef',
      'a',
      'a.b-c_d',
      'a:b',
      '.a',
      'a..b',
      'a.',
      '中',
      'x' * 129,
      'Official.X',
      '-a',
    ]) {
      expect(
          schemaMatches(props(schema)['id'], v), packageIdPattern.hasMatch(v),
          reason: v);
    }
    for (final v in [
      '1.0.0',
      '0.0.0',
      '01.0.0',
      '1.0',
      '1.0.0.0',
      '1234567890.0.0'
    ]) {
      expect(schemaMatches(props(schema)['version'], v),
          packageVersionPattern.hasMatch(v),
          reason: v);
    }
    for (final v in ['a', 'a_1', '_a', '1a', 'a-b', 'x' * 65]) {
      expect(
          schemaMatches(defs['identifier'], v), identifierPattern.hasMatch(v),
          reason: v);
    }
    for (final v in ['a', 'a.b-c', '1a', 'a b', 'x' * 65]) {
      expect(schemaMatches(defs['lineId'], v), lineIdPattern.hasMatch(v),
          reason: v);
    }
  });

  final packages = [
    for (final dir in [samplesDir, gateSamplesDir])
      for (final f in Directory(dir).listSync().whereType<File>())
        if (f.path.endsWith('.ttmrule')) f,
  ]..sort((a, b) => a.path.compareTo(b.path));

  for (final file in packages) {
    test('schema accepts ${file.uri.pathSegments.last}', () {
      final value = parseJson(file.readAsStringSync());
      expect(validator.validate(value), isEmpty);
      expect(() => RulePackage.fromValue(value), returnsNormally);
    });
  }

  final base = parseJson(
          File('$gateSamplesDir/gate-grade-hourly.ttmrule').readAsStringSync())
      as Map<String, Object?>;
  final fulltime = parseJson(
      File('$samplesDir/capability-wenxiaoxing-fulltime.ttmrule')
          .readAsStringSync()) as Map<String, Object?>;
  Map<String, Object?> periodVariant(
      List<Object?> Function(List<Map<String, Object?>> lines) lines,
      {bool withReplaces = true}) {
    final period = fulltime['period'] as Map<String, Object?>;
    return {
      ...fulltime,
      'period': {
        if (withReplaces) 'replaces': period['replaces'],
        'lines': lines(
            (period['lines'] as List<Object?>).cast<Map<String, Object?>>()),
      },
    };
  }

  final invalid = <String, Map<String, Object?>>{
    '缺少 tests': {...base}..remove('tests'),
    '不认识的顶层字段': {...base, 'extra': true},
    '版本号两段': {...base, 'version': '1.0'},
    'id 含冒号': {...base, 'id': 'a:b'},
    'source 不是 official 或 user': {...base, 'source': 'shared'},
    'period 与 monthly 同时出现': {
      ...base,
      'period': {'lines': <Object?>[]}
    },
    '未知运算': {
      ...base,
      'definitions': {
        'hourly': {
          'pow': [Rational.one]
        }
      }
    },
    '明细缺少 line': {
      ...base,
      'session': {
        'regular': {'lineId': 'regular', 'amount': Rational.one}
      }
    },
    '扣款明细没有原因': {
      ...base,
      'session': {
        'regular': {
          'lineId': 'regular',
          'line': '正式课',
          'kind': 'deduction',
          'amount': Rational.one
        }
      }
    },
    'fixed_cycle 缺少 startDay': {
      ...base,
      'periodDefinition': {'type': 'fixed_cycle', 'timezone': 'account_frozen'}
    },
    '声明替代按课计薪但期间明细没写 mode': periodVariant((lines) => [
          for (final l in lines) {...l}..remove('mode')
        ]),
    '声明替代按课计薪但没有 replace 明细': periodVariant((lines) => [
          for (final l in lines) {...l, 'mode': 'add'}
        ]),
    '没有替代声明却写了 mode replace':
        periodVariant((lines) => lines, withReplaces: false),
  };
  for (final entry in invalid.entries) {
    test('schema and gate both reject: ${entry.key}', () {
      expect(validator.validate(entry.value), isNotEmpty);
      final report = runGates(entry.value, {'mode': 'user', 'channel': 'file'});
      expect(report['accepted'], isFalse);
      final format = (report['gates'] as List).first as Map<String, Object?>;
      expect(format['status'], 'failed',
          reason: canonicalJson(report['problems']));
    });
  }
}
