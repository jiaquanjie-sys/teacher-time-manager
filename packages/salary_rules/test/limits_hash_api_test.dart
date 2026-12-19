import 'package:salary_rules/salary_rules.dart';
import 'package:test/test.dart';

import 'helpers.dart';

String nested(int depth) {
  var expr = '1';
  for (var i = 0; i < depth - 1; i++) {
    expr = '{"-":[$expr]}';
  }
  return expr;
}

Map<String, Object?> call(Map<String, Object?> request) =>
    parseJson(handleJsonRequest(canonicalJson(request)))
        as Map<String, Object?>;

void main() {
  group('资源上限', () {
    test('package size over 256 KB is rejected before parsing', () {
      final text = pkg('"description":"${'x' * (256 * 1024)}"');
      expect(() => RulePackage.load(text), throwsRule('E_LIMIT_SIZE'));
    });

    test('more than 5000 expression nodes is rejected', () {
      final big = '{"+":[${List.filled(5001, '1').join(',')}]}';
      expect(() => load(regularOnly(big)), throwsRule('E_LIMIT_NODES'));
      final ok = '{"+":[${List.filled(4000, '1').join(',')}]}';
      expect(load(regularOnly(ok)).nodeCount, 4001);
    });

    test('nesting deeper than 32 levels is rejected, including through refs',
        () {
      expect(load(regularOnly(nested(32))).nodeCount, 32);
      expect(() => load(regularOnly(nested(33))), throwsRule('E_LIMIT_DEPTH'));
      final viaRef = errorOf(() => load(regularOnly('{"-":[{"ref":"deep"}]}',
          extra: '"definitions":{"deep":${nested(31)}}')));
      expect(viaRef.code, 'E_LIMIT_DEPTH');
    });

    test('tiers, grade rows, custom fields and tests have upper bounds', () {
      final tiers =
          [for (var i = 0; i < 51; i++) '{"from":$i,"add":1}'].join(',');
      expect(
          () => load(
              '"parameters":[{"key":"t","type":"tiers","default":[$tiers]}]'),
          throwsRule('E_LIMIT_TIERS'));
      expect(() => load(regularOnly('{"tiered":[1,[$tiers],"all"]}')),
          throwsRule('E_LIMIT_TIERS'));
      final rows = [for (var i = 0; i < 101; i++) '"g$i":{"p":1}'].join(',');
      expect(
          () => load(
              '"parameters":[{"key":"g","type":"grade_columns","columns":[{"key":"p","type":"money"}],"default":{$rows}}]'),
          throwsRule('E_LIMIT_GRADE_ROWS'));
      final fields = [
        for (var i = 0; i < 31; i++)
          '{"key":"f$i","owner":"student","type":"bool"}'
      ].join(',');
      expect(
          () => load('"customFields":[$fields]'), throwsRule('E_LIMIT_FIELDS'));
      final tests =
          List.filled(201, '{"name":"t","session":{},"expect":{}}').join(',');
      expect(() => load('"tests":[$tests]'), throwsRule('E_LIMIT_TESTS'));
    });

    test('raw payroll lesson batches are not capped by fixture expansion', () {
      final engine = engineFor(regularOnly('1'));
      final lessons = [
        for (var i = 0; i < 10001; i++)
          {
            'id': 'l$i',
            'studentId': 's',
            'type': 'regular',
            'minutes': 60,
            'utc': '2026-11-01T00:00:00Z',
          }
      ];
      final result = engine.sessions({
        'students': {
          's': <String, Object?>{},
        },
        'lessons': lessons,
      });
      expect((result['lessons'] as List).length, 10001);
    });

    test('step budget aborts long collection iteration', () {
      final body = pkg(
          '"monthly":[{"lineId":"m","line":"月","settlement":"realtime",'
          '"amount":{"sum":[{"var":"month.lessons"},true,{"var":"item.lesson.hours"}]}}],'
          '"fixtures":{"many":{"repeat":2000,"lesson":{"type":"regular","minutes":60,"date":"2026-11-02"}}}');
      final request = {
        'op': 'period',
        'package': body,
        'input': parseJson(
            '{"period":{"key":"2026-11"},"timezone":"Asia/Shanghai","lessons":"@fixture:many"}'),
      };
      final ok = call(request);
      expect(ok['ok'], isTrue);
      expect(((ok['result'] as Map)['amounts'] as Map)['m'], '2000.00');
      final aborted =
          call({...request, 'options': parseJson('{"stepBudget":1000}')});
      expect(aborted['ok'], isFalse);
      expect((aborted['error'] as Map)['code'], 'E_STEP_BUDGET');
      expect((aborted['error'] as Map)['aiText'] as String,
          contains('计算步数超过上限 1000'));
    });
  });

  group('计算哈希', () {
    const body = '"parameters":[{"key":"rate","type":"money","default":90}],'
        '"session":{"regular":{"lineId":"regular","line":"正式课","amount":{"*":[{"param":"rate"},{"var":"lesson.hours"}]}}}';

    Map<String, Object?> run(
            {String params = '{}',
            String input = '{"lesson":{"type":"regular","minutes":90}}',
            String? text}) =>
        (call({
          'op': 'session',
          'package': text ?? pkg(body),
          'params': parseJson(params),
          'input': parseJson(input),
        })['result'] as Map<String, Object?>);

    test(
        'identical inputs give identical hashes, regardless of key order or whitespace',
        () {
      final a = run();
      final b =
          run(input: '{ "lesson" : { "minutes" : 90 , "type" : "regular" } }');
      final c = run(text: pkg(body).replaceAll(',', ' , '));
      expect(a['calculationHash'], b['calculationHash']);
      expect(a['outputHash'], b['outputHash']);
      expect(a['calculationHash'], c['calculationHash']);
      expect(a['calculationHash'], matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    test('parameter snapshot, package content and input all change the hash',
        () {
      final base = run()['calculationHash'];
      expect(run(params: '{"rate":95}')['calculationHash'], isNot(base));
      expect(
          run(input: '{"lesson":{"type":"regular","minutes":91}}')[
              'calculationHash'],
          isNot(base));
      expect(
          run(text: pkg(body.replaceFirst('正式课', '正式课程')))['calculationHash'],
          isNot(base));
    });

    test('session snapshot records only the inputs actually read', () {
      final result = run(
          input:
              '{"lesson":{"type":"regular","minutes":90,"date":"2026-11-03"},"student":{"customHourlyRate":150}}');
      expect(result['usedInputs'], {
        'data': {
          'lesson.hours': r('1.5'),
          'lesson.type': 'regular',
          'lesson.noShow': false
        },
        'params': {'rate': r('90')},
      });
    });

    test(
        'lessons priced through different branches never share a calculation hash',
        () {
      final both =
          pkg('"session":{"regular":{"lineId":"r","line":"正式课","amount":10},'
              '"trial":{"lineId":"t","line":"试听课","amount":10}}');
      final regular =
          run(text: both, input: '{"lesson":{"type":"regular","minutes":60}}');
      final trial =
          run(text: both, input: '{"lesson":{"type":"trial","minutes":60}}');
      expect(regular['calculationHash'], isNot(trial['calculationHash']));
    });

    test('hash function combines engine version, stage and digests', () {
      final h1 = calculationHash(
          stage: 'session',
          packageDigest: 'p',
          paramsDigest: 'q',
          input: {'a': 1});
      final h2 = calculationHash(
          stage: 'period',
          packageDigest: 'p',
          paramsDigest: 'q',
          input: {'a': 1});
      expect(h1, isNot(h2));
      expect(engineId, '$engineName@$engineVersion');
    });
  });

  group('JSON 入口', () {
    test('engineInfo and check', () {
      final info = call({'op': 'engineInfo'});
      expect(canonicalJson(info['result']),
          '{"engine":"salary_rules","language":1,"version":"$engineVersion"}');
      final check = call({'op': 'check', 'package': pkg(regularOnly('1'))});
      expect((check['result'] as Map)['session'], {
        'regular': ['regular']
      });
    });

    test('errors come back as a structured envelope with Chinese text for AI',
        () {
      final bad = call({
        'op': 'session',
        'package': pkg(regularOnly('{"var":"lesson.price"}'))
      });
      expect(bad['ok'], isFalse);
      final error = bad['error'] as Map<String, Object?>;
      expect(error['code'], 'E_UNKNOWN_VAR');
      expect(error['path'], '/session/regular/amount');
      expect(error['aiText'],
          startsWith('规则包错误（E_UNKNOWN_VAR），位置 /session/regular/amount：'));
      expect((call({'op': 'nope'})['error'] as Map)['code'], 'E_REQUEST');
      expect((parseJson(handleJsonRequest('{"op":')) as Map)['ok'], isFalse);
    });

    test('runTests reports each package test', () {
      final text = pkg('${regularOnly('{"*":[90,{"var":"lesson.hours"}]}')},'
          '"tests":[{"name":"ok","session":{"lesson":{"type":"regular","minutes":60}},"expect":{"regular":90}},'
          '{"name":"bad","session":{"lesson":{"type":"regular","minutes":60}},"expect":{"正式课":80}}]');
      final result = call({'op': 'runTests', 'package': text})['result']
          as Map<String, Object?>;
      expect(result['passed'], isFalse);
      final results = result['results'] as List<Object?>;
      expect((results[0] as Map)['passed'], isTrue);
      expect((results[1] as Map)['message'], '「正式课」预期 80，实际 90');
    });
  });
}
