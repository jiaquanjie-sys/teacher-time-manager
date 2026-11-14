import 'dart:io';

import 'package:salary_rules/salary_rules.dart';
import 'package:salary_rules/src/compiler.dart' show ruleOps;
import 'package:test/test.dart';

import 'schema_validator.dart';

const String docsRoot = '../../docs/salary-rules';

class DocBlock {
  DocBlock(this.file, this.line, this.info, this.text);
  final String file;
  final int line;
  final String info;
  final String text;

  String get kind => info.split(' ').length > 1 ? info.split(' ')[1] : '';
  String get label => '$file:$line（$info）';
}

/// 文档中全部 Markdown 代码块（行首可有缩进）。
List<DocBlock> docBlocks() {
  final blocks = <DocBlock>[];
  final files = Directory(docsRoot)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.md'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    final name = f.path.substring(docsRoot.length + 1).replaceAll('\\', '/');
    final lines = f.readAsStringSync().replaceAll('\r\n', '\n').split('\n');
    for (var i = 0; i < lines.length; i++) {
      final open = RegExp(r'^\s*```(.*)$').firstMatch(lines[i]);
      if (open == null) continue;
      final body = <String>[];
      var j = i + 1;
      while (j < lines.length && !RegExp(r'^\s*```\s*$').hasMatch(lines[j])) {
        body.add(lines[j]);
        j++;
      }
      blocks.add(DocBlock(name, i + 1, open.group(1)!.trim(), body.join('\n')));
      i = j;
    }
  }
  return blocks;
}

Set<String> opsUsed(Object? node) {
  final ops = <String>{};
  void walk(Object? n) {
    if (n is Map) {
      for (final e in n.entries) {
        if (ruleOps.contains(e.key)) ops.add(e.key as String);
        walk(e.value);
      }
    } else if (n is List) {
      n.forEach(walk);
    }
  }

  walk(node);
  return ops;
}

const Map<String, String> _branchOfType = {
  'regular': 'regular',
  'trial': 'trial',
  'conversion_reward': 'conversionReward',
};

/// 在示例底座上计算一个积木小例子，返回明细「example」的金额；报错时返回错误码。
({String? amount, String? error}) runBlock(
    Map<String, Object?> harness, Map<String, Object?> example) {
  final expect = example['expect'];
  final expr = example['expr'];
  final amount = expect is bool
      ? {'if': [expr, Rational.one, Rational.zero]}
      : expect is String
          ? {'case': [expr, expect, Rational.one, Rational.zero]}
          : expr;
  final line = {
    'lineId': 'example',
    'line': '示例结果',
    'kind': 'adjustment',
    'reason': '示例',
    'amount': amount,
  };
  final session =
      Map<String, Object?>.of(harness['session'] as Map<String, Object?>);
  final package = <String, Object?>{
    'format': 'ttm-salary-rule',
    'language': Rational.one,
    'id': 'doc.block-example',
    'name': '积木小例子',
    'version': '1.0.0',
    'source': 'user',
    'parameters': harness['parameters'],
    'customFields': harness['customFields'],
    'definitions': harness['definitions'],
    'periodDefinition': harness['periodDefinition'],
  };
  late Map<String, Object?> request;
  if (example['session'] != null) {
    final input = example['session'] as Map<String, Object?>;
    final lesson = input['lesson'] as Map<String, Object?>;
    final branch = lesson['noShow'] == true
        ? 'noShow'
        : _branchOfType[lesson['type']]!;
    session[branch] = line;
    package['session'] = session;
    request = {'op': 'session', 'package': package, 'input': input};
  } else {
    final input =
        Map<String, Object?>.of(example['period'] as Map<String, Object?>);
    input['timezone'] ??= 'Asia/Shanghai';
    package['session'] = session;
    package['period'] = {
      'lines': [
        {...line, 'settlement': 'realtime'}
      ]
    };
    request = {'op': 'period', 'package': package, 'input': input};
  }
  if (example['params'] != null) request['params'] = example['params'];
  final response = parseJson(handleJsonRequest(canonicalJson(request)))
      as Map<String, Object?>;
  if (response['ok'] != true) {
    return (
      amount: null,
      error: (response['error'] as Map<String, Object?>)['code'] as String
    );
  }
  final lines = (response['result'] as Map<String, Object?>)['lines']
      as List<Object?>;
  final hit = lines
      .cast<Map<String, Object?>>()
      .where((l) => l['lineId'] == 'example')
      .toList();
  return (amount: hit.isEmpty ? null : hit.single['amount'] as String, error: null);
}

/// 官方规则文档中的每个 JSON 代码块都按标签自动测试（标签说明见 docs/salary-rules/README.md）。
void main() {
  final blocks = docBlocks();
  final json = blocks.where((b) => b.info.split(' ').first == 'json').toList();
  final schemaRoot = parseJson(
          File('../../rule-packs/schema/ttmrule.schema.json').readAsStringSync())
      as Map<String, Object?>;
  final defs = schemaRoot[r'$defs'] as Map<String, Object?>;
  final harnessBlocks = json.where((b) => b.kind == 'harness').toList();

  test('every json block carries a known label', () {
    const kinds = {'ttmrule', 'ttmrule-official', 'harness', 'block', 'schema'};
    for (final b in json) {
      final ok = kinds.contains(b.kind) || b.kind.startsWith('fragment=');
      expect(ok, isTrue, reason: '${b.label} 缺少或写错了测试标签');
    }
    expect(harnessBlocks, hasLength(1));
  });

  test('every block of the whitelist has at least one small example', () {
    final used = <String>{};
    for (final b in json.where((b) => b.kind == 'block')) {
      used.addAll(opsUsed((parseJson(b.text) as Map)['expr']));
    }
    expect(ruleOps.difference(used), isEmpty);
  });

  test('the docs carry user packages, failing samples and official examples',
      () {
    int count(bool Function(DocBlock) test) => json.where(test).length;
    expect(count((b) => b.info == 'json ttmrule'), greaterThanOrEqualTo(4));
    expect(count((b) => b.info.startsWith('json ttmrule expect-error=')),
        greaterThanOrEqualTo(4));
    expect(count((b) => b.kind == 'ttmrule-official'), 3);
    expect(count((b) => b.kind == 'schema'), 1);
  });

  final harness = harnessBlocks.isEmpty
      ? const <String, Object?>{}
      : parseJson(harnessBlocks.single.text) as Map<String, Object?>;

  for (final b in json) {
    test(b.label, () {
      final value = parseJson(b.text);
      final parts = b.info.split(' ');
      switch (b.kind) {
        case 'ttmrule':
          final expectError = parts.length > 2 && parts[2].startsWith('expect-error=')
              ? parts[2].substring('expect-error='.length)
              : null;
          final report = runGates(b.text, {'mode': 'user', 'channel': 'file'});
          if (expectError == null) {
            expect(report['accepted'], isTrue, reason: report['aiText'] as String?);
            expect((value as Map)['id'], 'user.draft',
                reason: '文档中的用户规则包示例统一写 user.draft');
          } else {
            expect(report['accepted'], isFalse);
            final codes = [
              for (final p in report['problems'] as List<Object?>)
                (p as Map<String, Object?>)['code']
            ];
            expect(codes, contains(expectError), reason: report['aiText'] as String?);
          }
        case 'ttmrule-official':
          final report = runGates(b.text, {'mode': 'official', 'channel': 'admin'});
          expect(report['accepted'], isTrue, reason: report['aiText'] as String?);
        case 'harness':
          expect((value as Map).keys.toSet(),
              {'parameters', 'customFields', 'definitions', 'periodDefinition', 'session'});
        case 'block':
          final example = value as Map<String, Object?>;
          expect(
              example.keys.toSet().difference(
                  {'expr', 'session', 'period', 'params', 'expect', 'expectError'}),
              isEmpty);
          expect((example['session'] == null) != (example['period'] == null), isTrue,
              reason: '小例子必须二选一写 session 或 period');
          expect(example.containsKey('expect') != example.containsKey('expectError'),
              isTrue);
          final out = runBlock(harness, example);
          if (example.containsKey('expectError')) {
            expect(out.error, example['expectError'],
                reason: '实际：${out.error ?? '计算成功 ${out.amount}'}');
            return;
          }
          expect(out.error, isNull, reason: out.error);
          final want = example['expect'];
          final wanted = want is bool
              ? (want ? Rational.one : Rational.zero)
              : want is String
                  ? Rational.one
                  : want as Rational;
          expect(out.amount, isNotNull, reason: '没有输出结果明细');
          expect(Rational.tryParseDecimal(out.amount!), wanted,
              reason: '预期 ${canonicalJson(want)}，实际 ${out.amount}');
        case 'schema':
          expect(canonicalJson(value), canonicalJson(schemaRoot));
        default:
          final def = b.kind.substring('fragment='.length);
          expect(defs.containsKey(def), isTrue, reason: 'Schema 中没有 \$defs/$def');
          final validator =
              SchemaValidator({r'$defs': defs, r'$ref': '#/\$defs/$def'});
          expect(validator.validate(value), isEmpty);
      }
    });
  }
}
