import 'dart:io';

import 'package:salary_rules/legacy_convert.dart';
import 'package:salary_rules/salary_rules.dart';
import 'package:test/test.dart';

import 'schema_validator.dart';
import 'support.dart';

const String officialDir = '../../rule-packs/official';

/// 官方规则包（任务 08）：四道把关（官方模式）、共享用例、规则说明（explain），以及旧配置转换器。
/// Node 端（server/test/salary-official.test.mjs）读取同一批文件。
void main() {
  final dir = Directory(officialDir);
  final packageFiles = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.ttmrule'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final packages = {
    for (final f in packageFiles)
      f.uri.pathSegments.last: RulePackage.load(f.readAsStringSync()),
  };
  final schema = SchemaValidator(parseJson(
          File('../../rule-packs/schema/ttmrule.schema.json').readAsStringSync())
      as Map<String, Object?>);

  test('official directory holds exactly the packages the converter targets',
      () {
    expect({for (final p in packages.values) p.id: p.version},
        {for (final e in officialPackages.entries) e.key: e.value.version});
    for (final p in packages.values) {
      expect(p.name, officialPackages[p.id]!.name);
      expect(p.source, 'official');
      expect(packages.keys, contains('${p.id}.ttmrule'));
      expect(p.readsCustomRate, officialPackages[p.id]!.customRate,
          reason: '${p.id} 是否使用学生自定义时薪与转换器登记一致');
    }
    expect(packages.keys, isNot(contains('official.wenxiaoxing-fulltime.ttmrule')));
  });

  for (final f in packageFiles) {
    final name = f.uri.pathSegments.last;
    group(name, () {
      test('passes all four gates in official mode', () {
        final report = runGates(f.readAsStringSync(),
            {'mode': 'official', 'channel': 'admin'});
        expect(report['accepted'], isTrue, reason: report['aiText'] as String?);
        final statuses = {
          for (final g in report['gates'] as List<Object?>)
            (g as Map<String, Object?>)['gate']: g['status'],
        };
        expect(statuses, {
          'format': 'passed',
          'tests': 'passed',
          'translation': 'passed',
          'semantic': 'passed',
        });
      });
      test('matches the JSON Schema', () {
        expect(schema.validate(packages[name]!.value), isEmpty);
      });
      test('no-show handling, conversion reward and adjustable details are parameters',
          () {
        final p = packages[name]!;
        expect(p.sessionBranches.keys,
            containsAll(['regular', 'trial', 'conversionReward', 'noShow']));
        final reward = p.obligations.single;
        expect(reward.id, 'conversion_reward');
        expect(reward.pricingVersion, 'origin');
        final defaults = {
          for (final e in p.parameters.entries) e.key: e.value.defaultValue,
        };
        expect(defaults['noShowRate'], Rational.fromInt(50));
        expect(defaults['trialNoShowRate'], Rational.zero);
        expect(defaults['rewardNoShowRate'], Rational.zero);
        if (p.period != null) {
          expect(defaults['overtimeEnabled'], isTrue);
          expect(defaults['monthlyQuota'], Rational.fromInt(50));
          expect(defaults['overtimePerHour'], Rational.fromInt(10));
          expect(defaults['overtimeScope'], 'excess_only');
          expect(p.period!.lines.map((l) => l.settlement), everyElement('realtime'));
        }
        expect(p.explain, isNotEmpty);
      });
    });
  }

  for (final f in dir.listSync().whereType<File>().where((f) =>
      f.path.endsWith('.cases.json') &&
      !f.path.endsWith('legacy-convert.cases.json'))) {
    final name = f.uri.pathSegments.last;
    final suite = parseJson(f.readAsStringSync()) as Map<String, Object?>;
    final packageText =
        File('$officialDir/${suite['package']}').readAsStringSync();
    group(name, () {
      for (final raw in suite['cases'] as List<Object?>) {
        final c = raw as Map<String, Object?>;
        test(c['name'] as String, () => runCase(packageText, suite, c));
      }
    });
  }

  group('legacy-convert.cases.json', () {
    final suite = parseJson(
            File('$officialDir/legacy-convert.cases.json').readAsStringSync())
        as Map<String, Object?>;
    for (final raw in suite['cases'] as List<Object?>) {
      final c = raw as Map<String, Object?>;
      test(c['name'] as String, () {
        final response = parseJson(handleJsonRequest(
                canonicalJson({'op': 'legacyConvert', 'input': c['input']})))
            as Map<String, Object?>;
        expect(response['ok'], isTrue,
            reason: canonicalJson(response['error']));
        final result = response['result'] as Map<String, Object?>;
        final mismatches = <String>[];
        matchSubset(c['expect'], result, r'$', mismatches);
        expect(mismatches, isEmpty, reason: mismatches.join('\n'));
        expect(canonicalJson(convertLegacyInstitution(c['input'])),
            canonicalJson(result),
            reason: 'Dart API 与 JSON 入口结果相同');
        if (c['paramsValid'] == true) {
          final id = (result['package'] as Map<String, Object?>)['id'];
          final package = packages['$id.ttmrule']!;
          final engine = SalaryRuleEngine(package, params: result['params']);
          expect(engine.params.snapshot.keys,
              containsAll((result['params'] as Map<String, Object?>).keys));
        }
      });
    }
  });

  test('converter rejects malformed requests with a located error', () {
    final response = parseJson(handleJsonRequest(canonicalJson({
      'op': 'legacyConvert',
      'input': <String, Object?>{
        'institution': {'id': 'x'},
        'gradeRates': [<String, Object?>{}],
      },
    }))) as Map<String, Object?>;
    expect(response['ok'], isFalse);
    expect((response['error'] as Map<String, Object?>)['path'],
        '/input/gradeRates/0/grade_level');
  });

  test('legacyNumber reads legacy decimals exactly, including exponents', () {
    expect(legacyNumber(26.67)!.toCanonicalString(), '26.67');
    expect(legacyNumber(50.0)!.toCanonicalString(), '50');
    expect(legacyNumber('1e-7')!.toCanonicalString(), '0.0000001');
    expect(legacyNumber(' 12.50 ')!.toCanonicalString(), '12.5');
    expect(legacyNumber('abc', Rational.zero), Rational.zero);
    expect(legacyNumber(null), isNull);
  });

  group('explain（按当前参数生成规则说明）', () {
    Map<String, Object?> explain(String file, Object? params, [Object? input]) {
      final response = parseJson(handleJsonRequest(canonicalJson({
        'op': 'explain',
        'package': File('$officialDir/$file').readAsStringSync(),
        if (params != null) 'params': params,
        if (input != null) 'input': input,
      }))) as Map<String, Object?>;
      expect(response['ok'], isTrue, reason: canonicalJson(response['error']));
      return response['result'] as Map<String, Object?>;
    }

    test('文小星（兼职）默认参数：超课时、鸽子课比例按实际数值写出', () {
      final r = explain('official.wenxiaoxing-parttime.ttmrule', null);
      expect(r['source'], 'package');
      final text = r['text'] as String;
      expect(text, contains('当月正式课（不含鸽子课、试听课和转化奖励课）超过 50 小时的部分每小时加 10 元'));
      expect(text, contains('正式课鸽子课按正常上课金额（先取整到分）的 50% 计薪'));
      expect(text, contains('试听课鸽子课不计薪'));
      expect(text, contains('转化奖励课的鸽子课不计薪'));
      expect(text, isNot(contains('不计超课时奖励')));
    });

    test('参数改变时说明随之改变：关闭超课时、试听鸽子课 50%、全部课时', () {
      final off = explain('official.wenxiaoxing-parttime.ttmrule',
          {'overtimeEnabled': false, 'trialNoShowRate': 50})['text'] as String;
      expect(off, contains('不计超课时奖励'));
      expect(off, contains('试听课鸽子课按试听金额的 50% 计薪'));
      final all = explain('official.wenxiaoxing-parttime.ttmrule',
          parseJson('{"overtimeScope":"all_hours","monthlyQuota":40,"overtimePerHour":12.5}'))['text'] as String;
      expect(all, contains('超过 40 小时时，全部这些课时每小时加 12.5 元'));
    });

    test('年级表按机构年级顺序与名称逐行列出，未列出的年级按代号排在后面', () {
      final r = explain('official.grade-hourly.ttmrule', parseJson('''{"grades": {
          "senior_1": {"hourly": 135, "trial": 45, "rewardHours": 0},
          "junior_high": {"hourly": 80, "trial": 26.67, "rewardHours": 1.67},
          "zz": {"hourly": 1, "trial": 0, "rewardHours": 0}}}'''), {
        'grades': [
          {'key': 'junior_high', 'label': '初中'},
          {'key': 'senior_1', 'label': '高一'},
        ],
      });
      final lines = (r['lines'] as List<Object?>).cast<String>();
      final gradeLines = lines.where((l) => l.contains('元/小时')).toList();
      expect(gradeLines, [
        '初中：正式课 80 元/小时，试听课 26.67 元/节，新签转化奖励 1.67 小时。',
        '高一：正式课 135 元/小时，试听课 45 元/节，新签转化奖励 0 小时。',
        'zz：正式课 1 元/小时，试听课 0 元/节，新签转化奖励 0 小时。',
      ]);
      expect(lines, contains('试听课：有自定义时薪的学生按自定义时薪的 1/3，其他学生按年级试听价，与时长无关；试听价为 0 时不计薪。'));
    });

    test('睿学：逐档列出累计加价；没有档位时用 empty 文字', () {
      final r = explain('official.ruixue.ttmrule', null)['text'] as String;
      expect(r, contains('累计满 20 小时（含）后，每小时加 15 元'));
      expect(r, contains('累计满 40 小时（含）后，每小时加 5 元'));
      expect(r, contains('新签已转化 80 元，新签未转化 30 元，扩科已转化 50 元，扩科未转化 30 元'));
      final none = explain('official.ruixue.ttmrule', {'bonusTiers': <Object?>[], 'trialFlatEnabled': false})['text'] as String;
      expect(none, contains('没有累计加价档：正式课按年级时薪乘以课时。'));
      expect(none, contains('试听课按年级试听价'));
    });

    test('结果确定：参数顺序不同结果相同；参数不合法时报错', () {
      final a = explain('official.grade-hourly-overtime.ttmrule', {'monthlyQuota': 30, 'overtimePerHour': 8});
      final b = explain('official.grade-hourly-overtime.ttmrule', {'overtimePerHour': 8, 'monthlyQuota': 30});
      expect(canonicalJson(a), canonicalJson(b));
      final bad = parseJson(handleJsonRequest(canonicalJson({
        'op': 'explain',
        'package': File('$officialDir/official.grade-hourly.ttmrule').readAsStringSync(),
        'params': {'noShowRate': 120},
      }))) as Map<String, Object?>;
      expect((bad['error'] as Map<String, Object?>)['code'], 'E_PARAM_RANGE');
    });

    test('没有 explain 的规则包：逐项列出参数取值', () {
      final response = parseJson(handleJsonRequest(canonicalJson({
        'op': 'explain',
        'package': File('$samplesDir/capability-wenxiaoxing-parttime.ttmrule').readAsStringSync(),
      }))) as Map<String, Object?>;
      final r = response['result'] as Map<String, Object?>;
      expect(r['source'], 'generated');
      expect(r['text'], contains('鸽子课计薪比例：50'));
      expect(r['text'], contains('超课时奖励档位：'));
    });

    String pkg(String explain) =>
        '{"format":"ttm-salary-rule","language":1,"id":"user.t","name":"t","version":"1.0.0",'
        '"parameters":[{"key":"rate","type":"money","default":1},{"key":"tiers","type":"tiers","default":[]}],'
        '"session":{"regular":{"lineId":"regular","line":"正式课","amount":{"param":"rate"}}},"explain":$explain}';
    RuleError loadError(String explain) {
      try {
        RulePackage.load(pkg(explain));
      } on RuleError catch (e) {
        return e;
      }
      fail('应当报错');
    }

    test('模板的静态检查：未知占位符、花括号、读取框架数据、档位直接写进文字', () {
      expect(loadError('[{"text":"{nope}"}]').code, 'E_UNKNOWN_PARAM');
      expect(loadError('[{"text":"a { b"}]').code, 'E_SCHEMA');
      expect(loadError('[{"text":"x","when":{">":[{"var":"lesson.hours"},1]}}]').code, 'E_VAR_NOT_AVAILABLE');
      expect(loadError('[{"text":"{tiers}"}]').code, 'E_SCHEMA');
      expect(loadError('[{"text":"x","forEach":"rate"}]').code, 'E_SCHEMA');
      expect(loadError('[{"text":"{from}"}]').code, 'E_UNKNOWN_PARAM');
      expect(RulePackage.load(pkg('[{"text":"满 {from} 加 {rate}","forEach":"tiers","empty":"无档 {rate}"}]')).explain, hasLength(1));
    });

    test('explain 不影响金额算法摘要', () {
      final with_ = RulePackage.load(pkg('[{"text":"单价 {rate} 元"}]'));
      final without = RulePackage.load(pkg('[]'));
      expect(computationDigest(with_), computationDigest(without));
      expect(with_.digest, isNot(without.digest));
    });
  });
}

extension on RulePackage {
  bool get readsCustomRate => canonicalJson([value['session'], value['definitions']])
      .contains('student.customHourlyRate');
}
