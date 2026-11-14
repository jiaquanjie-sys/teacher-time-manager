import 'dart:io';

import 'package:salary_rules/salary_rules.dart';
import 'package:test/test.dart';

import 'helpers.dart';
import 'support.dart';

const String gateSamplesDir = '../../rule-packs/gate-samples';

String gateFile(String name) =>
    File('$gateSamplesDir/$name').readAsStringSync();

/// 把用例中的 `{"@file": 文件名, "replace": [[原文, 新文], ...]}` 换成文件文本（与服务端相同）。
Object? resolveFiles(Object? value) {
  if (value is Map<String, Object?>) {
    final file = value['@file'];
    if (file is String) {
      var text = gateFile(file);
      for (final pair in (value['replace'] as List<Object?>?) ?? const []) {
        final p = pair as List<Object?>;
        text = text.replaceAll(p[0] as String, p[1] as String);
      }
      return text;
    }
    return {for (final e in value.entries) e.key: resolveFiles(e.value)};
  }
  if (value is List<Object?>) return [for (final v in value) resolveFiles(v)];
  return value;
}

Map<String, Object?> gateRequest(Map<String, Object?> c) => {
      'op': c['op'],
      'package': resolveFiles(c['package']),
      if (c.containsKey('params')) 'params': c['params'],
      if (c.containsKey('input')) 'input': resolveFiles(c['input']),
    };

Map<String, Object?> call(Map<String, Object?> request) =>
    parseJson(handleJsonRequest(canonicalJson(request)))
        as Map<String, Object?>;

List<String> problemCodes(Map<String, Object?> result) {
  final list =
      (result['problems'] ?? result['errors']) as List<Object?>? ?? const [];
  return {for (final p in list) (p as Map<String, Object?>)['code'] as String}
      .toList()
    ..sort();
}

List<String> failedChecks(Map<String, Object?> result) {
  var checks = result['checks'] as List<Object?>?;
  if (checks == null) {
    for (final g in (result['gates'] as List<Object?>?) ?? const []) {
      final gate = g as Map<String, Object?>;
      if (gate['gate'] == 'semantic') checks = gate['checks'] as List<Object?>;
    }
  }
  return [
    for (final c in checks ?? const <Object?>[])
      if ((c as Map<String, Object?>)['status'] == 'failed') c['id'] as String
  ]..sort();
}

void main() {
  final suite = parseJson(gateFile('gate.cases.json')) as Map<String, Object?>;
  group('gate.cases.json', () {
    for (final raw in suite['cases'] as List<Object?>) {
      final c = raw as Map<String, Object?>;
      test(c['name'] as String, () {
        final response = call(gateRequest(c));
        final expectError = c['expectError'];
        if (expectError != null) {
          expect(response['ok'], isFalse,
              reason: canonicalJson(response['result']));
          expect((response['error'] as Map)['code'], expectError,
              reason: (response['error'] as Map)['aiText'] as String?);
          return;
        }
        expect(response['ok'], isTrue,
            reason: canonicalJson(response['error']));
        final result = response['result'] as Map<String, Object?>;
        if (c['expect'] != null) {
          final mismatches = <String>[];
          matchSubset(c['expect'], result, r'$', mismatches);
          expect(mismatches, isEmpty,
              reason: '${mismatches.join('\n')}\n${result['aiText']}');
        }
        if (c['expectCodes'] != null) {
          expect(problemCodes(result), c['expectCodes'],
              reason: result['aiText'] as String?);
        }
        if (c['expectFailedChecks'] != null) {
          expect(failedChecks(result), c['expectFailedChecks'],
              reason: canonicalJson(result['errors'] ?? result['problems']));
        }
        for (final text
            in (c['expectContains'] as List<Object?>?) ?? const []) {
          expect(canonicalJson(result), contains(text as String));
        }
      });
    }
  });

  group('第一道：格式与 JSON 安全', () {
    test('every problem carries code, JSON Pointer and Chinese text for AI',
        () {
      final result = call({
        'op': 'gate',
        'package': gateFile('official-grade-hourly.ttmrule'),
        'input': {'mode': 'user', 'channel': 'file'},
      })['result'] as Map<String, Object?>;
      final problem =
          (result['problems'] as List<Object?>).single as Map<String, Object?>;
      expect(problem['gate'], 'format');
      expect(problem['path'], '/source');
      expect(
          problem['aiText'], startsWith('规则包错误（E_IMPERSONATION），位置 /source：'));
      expect(result['aiText'], contains('共 1 个问题'));
      expect(result['aiText'], contains('1. 规则包错误（E_IMPERSONATION）'));
    });

    test('several independent problems are reported together', () {
      final text = pkg(
          '"source":"official","session":{"regular":{"lineId":"regular","line":"正式课","amount":1}}',
          id: 'official.x');
      final result = runGates(text, {'mode': 'user', 'channel': 'authored'});
      final codes = {
        for (final p in result['problems'] as List<Object?>) (p as Map)['code']
      };
      expect(codes, {'E_IMPERSONATION', 'E_TESTS_MISSING'});
    });

    test('resource limits are part of the format gate', () {
      var expr = '1';
      for (var i = 0; i < 32; i++) {
        expr = '{"-":[$expr]}';
      }
      final result =
          runGates(pkg(regularOnly(expr)), {'mode': 'user', 'channel': 'file'});
      expect({
        for (final p in result['problems'] as List<Object?>) (p as Map)['code']
      }, {
        'E_LIMIT_DEPTH',
        'E_TESTS_MISSING'
      });
    });

    test(
        'language newer than the engine asks to update the app before anything else',
        () {
      expect(
          () => RulePackage.load(
              '{"format":"ttm-salary-rule","language":3,"id":"a","name":"a","version":"1.0.0","later":true}'),
          throwsA(isA<RuleError>()
              .having((e) => e.code, 'code', 'E_LANGUAGE')
              .having((e) => e.message, 'message', contains('请更新软件'))));
      expect(
          () => RulePackage.load(
              '{"format":"ttm-salary-rule","language":"1","id":"a","name":"a","version":"1.0.0"}'),
          throwsRule('E_SCHEMA'));
    });

    test('package id and version formats', () {
      for (final id in [
        'user.0123456789abcdef0123456789abcdef',
        'example.grade-hourly',
        'a'
      ]) {
        expect(packageIdPattern.hasMatch(id), isTrue, reason: id);
      }
      for (final id in ['a:b', '.a', 'a..b', 'a.', '中文.x', 'a b', 'x' * 129]) {
        expect(packageIdPattern.hasMatch(id), isFalse, reason: id);
      }
      expect(() => RulePackage.load(pkg('"session":{}', id: 'bad:id')),
          throwsRule('E_SCHEMA'));
      for (final v in ['1.0.0', '0.0.1', '10.20.30', '999999999.0.0']) {
        expect(packageVersionPattern.hasMatch(v), isTrue, reason: v);
      }
      for (final v in [
        '1.0',
        '01.0.0',
        '1.0.0-beta',
        '1.0.0.0',
        '1000000000.0.0'
      ]) {
        expect(packageVersionPattern.hasMatch(v), isFalse, reason: v);
      }
    });
  });

  group('规范化与摘要', () {
    test(
        'canonical JSON: sorted keys, no whitespace, shortest decimals, fixed escapes',
        () {
      final value = parseJson(
          '{"b":1.50,"a":[true,null,"中\\u6587\\n\\u0001\\"\\\\/"],"é":0.10,"Z":-0}');
      expect(canonicalJson(value),
          r'{"Z":0,"a":[true,null,"中文\n\u0001\"\\/"],"b":1.5,"é":0.1}');
    });

    test('content hash ignores formatting and key order but not content', () {
      final original = gateFile('gate-grade-hourly.ttmrule');
      final a = RulePackage.load(original);
      final b = RulePackage.load(canonicalJson(parseJson(original)));
      final reordered = canonicalJson(parseJson(original))
          .replaceFirst('"format":"ttm-salary-rule",', '')
          .replaceFirst('{', '{"format":"ttm-salary-rule",');
      final c = RulePackage.load(reordered);
      expect(a.digest, b.digest);
      expect(a.digest, c.digest);
      expect(a.digest, sha256Hex(canonicalJson(a.value)));
      final changed = RulePackage.load(
          original.replaceFirst('"default": 50', '"default": 60'));
      expect(changed.digest, isNot(a.digest));
      final form = canonicalForm(a);
      expect(form['canonical'], canonicalJson(a.value));
      expect(form['contentHash'], a.digest);
    });

    test('computation digest ignores names, labels, description and tests only',
        () {
      final original = RulePackage.load(gateFile('gate-grade-hourly.ttmrule'));
      String digestOfText(String text) =>
          computationDigest(RulePackage.load(text));
      final text = gateFile('gate-grade-hourly.ttmrule');
      final base = computationDigest(original);
      expect(digestOfText(text.replaceAll('"line": "正式课"', '"line": "正式课时费"')),
          base);
      expect(digestOfText(text.replaceAll('"label": "年级价格表"', '"label": "价格"')),
          base);
      expect(
          digestOfText(
              text.replaceFirst('"version": "1.0.0"', '"version": "1.0.9"')),
          base);
      expect(digestOfText(text.replaceFirst('"name": "把关样例', '"name": "改名')),
          base);
      expect(digestOfText(text.replaceFirst('"default": 50', '"default": 40')),
          isNot(base));
      expect(
          digestOfText(text.replaceFirst(
              '"settlement": "lock_on_settle"', '"settlement": "realtime"')),
          isNot(base));
    });
  });

  group('版本规则', () {
    test('comparator orders numerically, not as text', () {
      expect(compareVersions('1.10.0', '1.9.0'), greaterThan(0));
      expect(compareVersions('2.0.0', '10.0.0'), lessThan(0));
      expect(compareVersions('1.0.0', '1.0.0'), 0);
      expect(
          PackageVersion.parse('1.2.3').bumpTo(PackageVersion.parse('1.2.4')),
          'patch');
      expect(
          PackageVersion.parse('1.2.3').bumpTo(PackageVersion.parse('1.3.0')),
          'minor');
      expect(
          PackageVersion.parse('1.2.3').bumpTo(PackageVersion.parse('2.0.0')),
          'major');
      expect(
          PackageVersion.parse('1.2.3').bumpTo(PackageVersion.parse('1.2.2')),
          'downgrade');
      expect(() => compareVersions('1.0', '1.0.0'), throwsRule('E_SCHEMA'));
    });

    test('different package ids are not versions of each other', () {
      final a = RulePackage.load(gateFile('gate-grade-hourly.ttmrule'));
      final b = RulePackage.load(gateFile('gate-cumulative.ttmrule'));
      final report = checkVersionChange(a, b);
      expect(report['passed'], isFalse);
      expect(
          ((report['errors'] as List).single as Map)['code'], 'E_VERSION_ID');
    });
  });

  group('第二道：覆盖检查', () {
    test('the fully covered sample has no missing items', () {
      final package = RulePackage.load(gateFile('gate-grade-hourly.ttmrule'));
      final recorder = CoverageRecorder();
      expect(
          runPackageTests(package, coverage: recorder).every((r) => r.passed),
          isTrue);
      final items = coverageItems(package, recorder);
      expect(items.where((i) => !i.covered).map((i) => i.toJson()), isEmpty);
      expect({for (final i in items) i.kind},
          {'branch', 'empty', 'stage', 'case', 'obligation', 'period', 'tier'});
    });

    test('removing a boundary test reports exactly that boundary', () {
      final text = gateFile('gate-grade-hourly.ttmrule').replaceFirst(
          '"lessons": "@fixture:h60" }, "expect": { "超课时奖励": 0 }',
          '"lessons": "@fixture:h50" }, "expect": { "超课时奖励": 0 }');
      final result = runGates(text, {'mode': 'user', 'channel': 'file'});
      final problems = result['problems'] as List<Object?>;
      expect(problems, hasLength(1));
      final problem = problems.single as Map<String, Object?>;
      expect(problem['code'], 'E_COVERAGE');
      expect(problem['path'], '/monthly/0/amount');
      expect(problem['message'], contains('数值恰好等于边界 60'));
      expect(problem['message'], isNot(contains('边界 100')));
    });

    test(
        'same-instant lessons are required when the rule reads cumulative hours',
        () {
      final text = gateFile('gate-cumulative.ttmrule').replaceAll(
          '"utc": "2026-11-02T02:00:00Z" },\n          { "id": "a"',
          '"utc": "2026-11-02T03:00:00Z" },\n          { "id": "a"');
      final result = runGates(text, {'mode': 'user', 'channel': 'file'});
      final messages = [
        for (final p in result['problems'] as List<Object?>)
          (p as Map)['message'] as String
      ];
      expect(messages, anyElement(contains('UTC 开始时间完全相同')));
    });

    test('obligations need creation, partial redemption and expiry tests', () {
      final package = RulePackage.load(
          File('$samplesDir/capability-generic-stages.ttmrule')
              .readAsStringSync());
      final recorder = CoverageRecorder();
      runPackageTests(package, coverage: recorder);
      final item = coverageItems(package, recorder)
          .singleWhere((i) => i.kind == 'obligation');
      expect(item.missing, ['到期作废（30 天后仍有剩余）']);
    });

    test('coverage recording does not change results or hashes', () {
      final package = RulePackage.load(gateFile('gate-grade-hourly.ttmrule'));
      final input = parseJson(
          '{"lesson":{"type":"regular","minutes":90},"grade":{"key":"senior_1"}}');
      final plain = SalaryRuleEngine(package).session(input);
      final recorded = SalaryRuleEngine(package, coverage: CoverageRecorder())
          .session(input);
      expect(canonicalJson(recorded), canonicalJson(plain));
    });
  });

  group('第三道：中文回译', () {
    test('is deterministic over the canonical content', () {
      final text = gateFile('gate-grade-hourly.ttmrule');
      final a = translatePackage(RulePackage.load(text));
      final b =
          translatePackage(RulePackage.load(canonicalJson(parseJson(text))));
      expect(b, a);
    });

    test(
        'mentions every parameter, definition, branch, line, obligation and tier',
        () {
      final package = RulePackage.load(gateFile('gate-grade-hourly.ttmrule'));
      final text = translatePackage(package).join('\n');
      for (final p in package.parameters.values) {
        expect(text, contains('${p.key}「${p.label}」'));
      }
      for (final name in package.definitions.keys) {
        expect(text, contains('〔定义 $name〕 ='));
      }
      for (final id in [
        ...package.sessionLineIds,
        ...package.period!.lines.map((l) => l.lineId)
      ]) {
        expect(text, contains('lineId $id'));
      }
      expect(text, contains('权益「conversion_reward」'));
      expect(text, contains('超过 60 小时的部分每小时加 8 元；超过 100 小时的部分每小时再加 12 元'));
      expect(text, contains('当月课次 中满足〔（该课次的课型 ＝ 正式课（regular））'));
      expect(text, contains('按 课型 取值：为 试听课（trial） 时 0'));
    });

    test('covers every sample package without failing', () {
      for (final file in Directory(samplesDir).listSync().whereType<File>()) {
        if (!file.path.endsWith('.ttmrule')) continue;
        final lines =
            translatePackage(RulePackage.load(file.readAsStringSync()));
        expect(lines.length, greaterThan(5), reason: file.path);
      }
    });
  });

  group('期间明细 mode 与 semanticParams', () {
    test('mode is kept on period lines and shown in the translation', () {
      final package = RulePackage.load(
          File('$samplesDir/capability-wenxiaoxing-fulltime.ttmrule')
              .readAsStringSync());
      expect(package.period!.lines.map((l) => l.effectiveMode),
          ['replace', 'replace']);
      final monthly = RulePackage.load(gateFile('gate-grade-hourly.ttmrule'));
      expect(monthly.period!.lines.single.effectiveMode, 'add');
      final generic = RulePackage.load(
          File('$samplesDir/capability-generic-stages.ttmrule')
              .readAsStringSync());
      expect(generic.period!.lines.map((l) => l.mode), [null, null, null]);
      expect(generic.period!.lines.map((l) => l.effectiveMode),
          ['add', 'add', 'add']);
      final text = translatePackage(package).join('\n');
      expect(text, contains('方式：替代按课计薪（被替代的单节明细不再发放，改发这条金额）'));
      expect(translatePackage(monthly).join('\n'), contains('方式：在按课计薪之外另加'));
    });

    test('the double-pay check uses replace lines only', () {
      final suite =
          parseJson(gateFile('gate.cases.json')) as Map<String, Object?>;
      final mixed = (suite['cases'] as List<Object?>)
          .cast<Map<String, Object?>>()
          .firstWhere(
              (c) => (c['name'] as String).startsWith('期间明细标记：替代明细之外另加'));
      final report =
          runSemanticSuite(RulePackage.load(mixed['package'] as String));
      final check = (report['checks'] as List<Object?>)
          .cast<Map<String, Object?>>()
          .singleWhere((c) => c['id'] == 'replace_no_double_pay');
      expect(check['status'], 'passed');
      expect(check['scenarios'] as int, greaterThan(1));
    });

    test(
        'semanticParams is validated against the declarations and excluded from the computation digest',
        () {
      final text = gateFile('gate-grade-hourly.ttmrule');
      expect(
          () => RulePackage.load(text.replaceFirst(
              '"noShowRate": 50, "overtime"', '"noShowRate": 150, "overtime"')),
          throwsA(isA<RuleError>()
              .having((e) => e.code, 'code', 'E_PARAM_RANGE')
              .having((e) => e.path, 'path', '/semanticParams/noShowRate')));
      final a = RulePackage.load(text);
      final b = RulePackage.load(text.replaceFirst(
          '"noShowRate": 50, "overtime"', '"noShowRate": 40, "overtime"'));
      expect(a.digest, isNot(b.digest));
      expect(computationDigest(a), computationDigest(b));
      expect(a.semanticParams!.keys, ['grades', 'noShowRate', 'overtime']);
    });
  });

  group('平台语义测试集', () {
    test('official sample passes every applicable check', () {
      final report = runSemanticSuite(
          RulePackage.load(gateFile('official-grade-hourly.ttmrule')));
      expect(report['passed'], isTrue, reason: canonicalJson(report['errors']));
      final status = {
        for (final c in report['checks'] as List<Object?>)
          (c as Map)['id']: c['status'],
      };
      expect(status.keys.toSet(), semanticChecks.keys.toSet());
      expect(status['replace_no_double_pay'], 'not_applicable');
      expect(status['period_monotonic_hours'], 'passed');
      expect(status['obligation_conservation'], 'passed');
    });

    test(
        'engine capability sample with replace mode passes the double-pay check',
        () {
      final report = runSemanticSuite(RulePackage.load(
          File('$samplesDir/capability-wenxiaoxing-fulltime.ttmrule')
              .readAsStringSync()));
      final status = {
        for (final c in report['checks'] as List<Object?>)
          (c as Map)['id']: c['status'],
      };
      expect(status['replace_no_double_pay'], 'passed');
      expect(report['passed'], isTrue, reason: canonicalJson(report['errors']));
    });

    test('user mode does not run the suite; submission and official do', () {
      final text = gateFile('gate-cumulative.ttmrule');
      List<Object?> gatesOf(String mode) => [
            for (final g
                in runGates(text, {'mode': mode, 'channel': 'share'})['gates']
                    as List<Object?>)
              (g as Map)['gate']
          ];
      expect(gatesOf('user'), ['format', 'tests', 'translation']);
      expect(gatesOf('submission'),
          ['format', 'tests', 'translation', 'semantic']);
    });
  });
}
