import 'package:salary_rules/salary_rules.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const String hourly = '[{"key":"rate","type":"money","default":100}]';

Map<String, Object?> session(SalaryRuleEngine engine, String input) =>
    engine.session(j(input));

void main() {
  group('单节课阶段', () {
    test('lesson.hours is minutes/60 exactly and lines round once to cents',
        () {
      final engine = engineFor(regularOnly(
          '{"*":[{"param":"rate"},{"var":"lesson.hours"}]}',
          extra:
              '"parameters":[{"key":"rate","type":"money","default":33.33}]'));
      final result =
          session(engine, '{"lesson":{"type":"regular","minutes":50}}');
      expect(amountOf(result, 'regular'), '27.78');
      expect(result['totalFen'], 2778);
    });

    test('lesson weekday is derived from the frozen local date', () {
      final engine =
          engineFor(regularOnly('{"*":[{"var":"lesson.weekday"},1]}'));
      expect(
          amountOf(
              session(engine,
                  '{"lesson":{"type":"regular","minutes":60,"date":"2026-11-03"}}'),
              'regular'),
          '2.00');
      expect(
          () => session(engine,
              '{"lesson":{"type":"regular","minutes":60,"date":"2026-02-29"}}'),
          throwsRule('E_DATE'));
    });

    test('branch missing for the lesson type fails instead of paying 0', () {
      final engine = engineFor(regularOnly('1'));
      expect(() => session(engine, '{"lesson":{"type":"trial","minutes":40}}'),
          throwsRule('E_NO_BRANCH'));
    });

    test('negative amounts only on adjustment / deduction / reversal lines',
        () {
      expect(
          () => session(engineFor(regularOnly('{"-":[1,2]}')),
              '{"lesson":{"type":"regular","minutes":60}}'),
          throwsRule('E_NEGATIVE'));
      final engine = engineFor('"session":{"regular":{"lines":['
          '{"lineId":"base","line":"正式课","amount":10},'
          '{"lineId":"fix","line":"调整","kind":"adjustment","reason":"补差","amount":-1.005}]}}');
      final result =
          session(engine, '{"lesson":{"type":"regular","minutes":60}}');
      expect(result['amounts'], {'base': '10.00', 'fix': '-1.01'});
      expect(result['total'], '8.99');
      expect((result['lines'] as List<Object?>).last,
          containsPair('reason', '补差'));
      expect(
          () => load(
              '"session":{"regular":{"lineId":"fix","line":"调整","kind":"deduction","amount":-1}}'),
          throwsRule('E_SCHEMA'));
    });

    test('when=false omits the line rather than outputting 0', () {
      final engine = engineFor('"session":{"regular":{"lines":['
          '{"lineId":"base","line":"正式课","amount":10},'
          '{"lineId":"night","line":"夜间补贴","when":{">=":[{"var":"lesson.startTime"},"20:00"]},"amount":5}]}}');
      expect(
          session(engine,
                  '{"lesson":{"type":"regular","minutes":60,"startTime":"19:00"}}')[
              'amounts'],
          {'base': '10.00'});
      expect(
          session(engine,
                  '{"lesson":{"type":"regular","minutes":60,"startTime":"20:00"}}')[
              'amounts'],
          {'base': '10.00', 'night': '5.00'});
    });

    test(
        'regularAmount is only readable in the noShow branch (recursion rejected)',
        () {
      expect(() => load(regularOnly('{"var":"regularAmount"}')),
          throwsRule('E_RECURSION'));
      final viaDefinition = errorOf(() => load(regularOnly('{"ref":"full"}',
          extra: '"definitions":{"full":{"*":[{"var":"regularAmount"},2]}}')));
      expect(viaDefinition.code, 'E_RECURSION');
      expect(viaDefinition.path, '/definitions/full/*/0');
      expect(viaDefinition.via, ['/session/regular/amount']);
      expect(
          () => load(
              '"session":{"trial":{"lineId":"t","line":"试听课","amount":{"var":"normalAmount"}}}'),
          throwsRule('E_RECURSION'));
      expect(
          () => load(
              '"session":{"conversionReward":{"lineId":"c","line":"奖励课","amount":{"var":"regularAmount"}}}'),
          throwsRule('E_RECURSION'));
      expect(
          load('"session":{"noShow":{"lineId":"n","line":"鸽子课","amount":0}}')
              .sessionBranches
              .keys,
          ['noShow']);
    });

    group('鸽子课（任何课型）', () {
      const branches =
          '"regular":{"lineId":"regular","line":"正式课","amount":{"*":[100,{"var":"lesson.hours"}]}},'
          '"trial":{"lineId":"trial","line":"试听课","amount":30}';
      Map<String, Object?> noShow(String body, String type) => session(
          engineFor('"session":{$body}'),
          '{"lesson":{"type":"$type","minutes":90,"noShow":true}}');

      test('without a noShow branch a no-show lesson produces no salary', () {
        for (final type in ['regular', 'trial', 'conversion_reward']) {
          final result = noShow(branches, type);
          expect(result['branch'], 'noShow');
          expect(result['lines'], isEmpty);
          expect(result['total'], '0.00');
          expect(result['totalFen'], 0);
        }
      });

      test(
          'normalAmount is the lesson type own branch, regularAmount the regular branch',
          () {
        const body = '$branches,"noShow":{"lines":['
            '{"lineId":"normal","line":"按本课型","amount":{"var":"normalAmount"}},'
            '{"lineId":"regular_ref","line":"按正式课","amount":{"var":"regularAmount"}}]}';
        expect(noShow(body, 'regular')['amounts'],
            {'normal': '150.00', 'regular_ref': '150.00'});
        expect(noShow(body, 'trial')['amounts'],
            {'normal': '30.00', 'regular_ref': '150.00'});
      });

      test('the noShow branch varies by lesson type with an ordinary case', () {
        const body =
            '$branches,"noShow":{"lineId":"no_show","line":"鸽子课","amount":'
            '{"case":[{"var":"lesson.type"},"trial",0,"regular",{"*":[{"var":"normalAmount"},0.5]},'
            '{"*":[{"var":"normalAmount"},0.2]}]}}';
        expect(amountOf(noShow(body, 'regular'), 'no_show'), '75.00');
        expect(amountOf(noShow(body, 'trial'), 'no_show'), '0.00');
        final reward = errorOf(() => noShow(body, 'conversion_reward'));
        expect(reward.code, 'E_NULL');
        expect(reward.path, '/session/noShow/amount/case/5/*/0');
      });

      test('a missing own branch only fails when normalAmount is actually used',
          () {
        const guarded =
            '$branches,"noShow":{"lineId":"no_show","line":"鸽子课","amount":'
            '{"if":[{"is_empty":{"var":"normalAmount"}},5,{"var":"normalAmount"}]}}';
        expect(
            amountOf(noShow(guarded, 'conversion_reward'), 'no_show'), '5.00');
        expect(amountOf(noShow(guarded, 'trial'), 'no_show'), '30.00');
        const constant =
            '$branches,"noShow":{"lineId":"no_show","line":"鸽子课","amount":8}';
        expect(
            amountOf(noShow(constant, 'conversion_reward'), 'no_show'), '8.00');
        final noRegular = errorOf(() => noShow(
            '"trial":{"lineId":"trial","line":"试听课","amount":30},'
                '"noShow":{"lineId":"n","line":"鸽子课","amount":{"var":"regularAmount"}}',
            'trial'));
        expect(noRegular.code, 'E_NULL');
      });

      test('no-show lessons never count towards prior regular hours', () {
        final engine =
            engineFor('"session":{"regular":{"lineId":"regular","line":"正式课",'
                '"amount":{"var":"student.priorRegularHours"}}}');
        final result = engine.sessions(j('{"students":{"s":{}},"lessons":['
            '{"id":"a","studentId":"s","type":"regular","minutes":120,"noShow":true,"utc":"2026-11-01T00:00:00Z"},'
            '{"id":"b","studentId":"s","type":"trial","minutes":120,"noShow":true,"utc":"2026-11-02T00:00:00Z"},'
            '{"id":"c","studentId":"s","type":"regular","minutes":60,"utc":"2026-11-03T00:00:00Z"}]}'));
        expect(result['byLesson'], {
          'a': <String, Object?>{},
          'b': <String, Object?>{},
          'c': {'regular': '0.00'},
        });
      });
    });

    test(
        'noShow computes regularAmount with the regular branch under noShow=false',
        () {
      final engine = engineFor('"session":{'
          '"regular":{"lineId":"regular","line":"正式课","amount":{"if":[{"var":"lesson.noShow"},999,{"*":[60.03,{"var":"lesson.hours"}]}]}},'
          '"noShow":{"lineId":"no_show","line":"鸽子课","amount":{"/":[{"var":"regularAmount"},2]}}}');
      final result = session(
          engine, '{"lesson":{"type":"regular","minutes":10,"noShow":true}}');
      expect(amountOf(result, 'no_show'), '5.01');
      expect(((result['usedInputs'] as Map)['data'] as Map)['lesson.noShow'],
          isTrue);
    });

    test('data not available in a stage is rejected statically', () {
      expect(() => load(regularOnly('{"var":"period.key"}')),
          throwsRule('E_VAR_NOT_AVAILABLE'));
      expect(
          () => load(
              '"monthly":[{"lineId":"m","line":"月度","settlement":"realtime","amount":{"var":"lesson.hours"}}]'),
          throwsRule('E_VAR_NOT_AVAILABLE'));
      expect(
          () => load(
              '"periodDefinition":{"type":"calendar_quarter","timezone":"account_frozen"},'
              '"period":{"lines":[{"lineId":"m","line":"季度","settlement":"realtime","amount":{"count":[{"var":"month.lessons"},true]}}]}'),
          throwsRule('E_VAR_NOT_AVAILABLE'));
      expect(
          () => load(
              '"monthly":[{"lineId":"m","line":"月度","settlement":"realtime","amount":{"count":[{"var":"period.groupLessons"},true]}}]'),
          throwsRule('E_VAR_NOT_AVAILABLE'));
      expect(() => load(regularOnly('{"var":"item.lesson.hours"}')),
          throwsRule('E_SCOPE'));
    });

    test('one custom field key belongs to one owner type (its ID has no owner)', () {
      expect(
          () => engineFor(regularOnly('10',
              extra: '"customFields":[{"key":"level","owner":"student","type":"text"},'
                  '{"key":"level","owner":"lesson","type":"text"}]')),
          throwsA(isA<RuleError>()
              .having((e) => e.code, 'code', 'E_FIELD_OWNER_CONFLICT')
              .having((e) => e.path, 'path', '/customFields/1/key')
              .having((e) => e.aiText, 'aiText', allOf(contains('student'), contains('lesson'), contains('level')))));
    });

    test('custom fields are namespaced and typed', () {
      final engine = engineFor(regularOnly(
          '{"if":[{"field":"student.vip"},20,10]}',
          extra:
              '"customFields":[{"key":"vip","owner":"student","type":"bool"}]'));
      expect(
          amountOf(
              session(engine,
                  '{"lesson":{"type":"regular","minutes":60},"student":{"fields":{"vip":true}}}'),
              'regular'),
          '20.00');
      expect(
          amountOf(
              session(engine,
                  '{"lesson":{"type":"regular","minutes":60},"student":{"fields":{"test.pkg:vip:1":false,"other.pkg:vip:1":true}}}'),
              'regular'),
          '10.00');
      expect(
          () => session(engine,
              '{"lesson":{"type":"regular","minutes":60},"student":{"fields":{"vip":"yes"}}}'),
          throwsRule('E_PARAM_TYPE'));
      expect(
          () => session(engine,
              '{"lesson":{"type":"regular","minutes":60},"student":{"fields":{"vip2":true}}}'),
          throwsRule('E_UNKNOWN_FIELD'));
      expect(
          () => session(engine, '{"lesson":{"type":"regular","minutes":60}}'),
          throwsRule('E_NULL'));
      expect(() => load(regularOnly('{"field":"student.nope"}')),
          throwsRule('E_UNKNOWN_FIELD'));
    });
  });

  group('参数', () {
    test('values beyond declared precision or range are rejected', () {
      const body =
          '"parameters":[{"key":"rate","type":"money"},{"key":"pct","type":"percent"},'
          '{"key":"ratio","type":"number","scale":2}],"session":{"regular":{"lineId":"r","line":"r","amount":1}}';
      expect(() => engineFor(body, params: '{"rate":1.234}'),
          throwsRule('E_PARAM_PRECISION'));
      expect(() => engineFor(body, params: '{"pct":101}'),
          throwsRule('E_PARAM_RANGE'));
      expect(() => engineFor(body, params: '{"ratio":0.125}'),
          throwsRule('E_PARAM_PRECISION'));
      expect(() => engineFor(body, params: '{"other":1}'),
          throwsRule('E_PARAM_UNKNOWN'));
      expect(() => engineFor(body, params: '{"rate":"80"}'),
          throwsRule('E_PARAM_TYPE'));
      expect(
          engineFor(body, params: '{"rate":26.670,"pct":0}')
              .params
              .values['rate'],
          r('26.67'));
    });

    test('defaults are validated when the package loads', () {
      expect(
          () => load(
              '"parameters":[{"key":"rate","type":"money","default":1.001}]'),
          throwsRule('E_PARAM_PRECISION'));
      expect(
          () => load(
              '"parameters":[{"key":"t","type":"tiers","default":[{"from":1},{"from":1}]}]'),
          throwsRule('E_TIER'));
    });
  });

  group('静态检查', () {
    test('lineId must be unique across all stages', () {
      expect(
          () => load(
              '"session":{"regular":{"lineId":"x","line":"a","amount":1},"trial":{"lineId":"x","line":"b","amount":1}}'),
          throwsRule('E_DUPLICATE_LINE'));
      expect(
          () => load(
              '"session":{"regular":{"lineId":"x","line":"a","amount":1}},'
              '"monthly":[{"lineId":"x","line":"b","settlement":"realtime","amount":1}]'),
          throwsRule('E_DUPLICATE_LINE'));
    });

    test('item.lines and replaces must reference existing session lineIds', () {
      expect(
          () => load(
              '"session":{"regular":{"lineId":"regular","line":"a","amount":1}},'
              '"monthly":[{"lineId":"m","line":"b","settlement":"realtime","amount":{"sum":[{"var":"month.lessons"},true,{"var":"item.lines.nope"}]}}]'),
          throwsRule('E_UNKNOWN_LINE'));
      expect(
          () => load(
              '"session":{"regular":{"lineId":"regular","line":"a","amount":1}},'
              '"monthly":[{"lineId":"m","line":"b","mode":"replace","replaces":{"when":true,"sessionLineIds":["nope"]},"settlement":"realtime","amount":1}]'),
          throwsRule('E_UNKNOWN_LINE'));
    });

    test('format, language, version and unknown keys', () {
      expect(() => RulePackage.load('{"format":"x"}'), throwsRule('E_SCHEMA'));
      expect(
          () => RulePackage.load(
              '{"format":"ttm-salary-rule","language":2,"id":"a","name":"a","version":"1.0.0"}'),
          throwsRule('E_LANGUAGE'));
      expect(
          () => RulePackage.load(
              '{"format":"ttm-salary-rule","language":1,"id":"a","name":"a","version":"1.0"}'),
          throwsRule('E_SCHEMA'));
      expect(() => load('"sesion":{}'), throwsRule('E_SCHEMA'));
      expect(
          () => load(
              '"session":{"regular":{"lineId":"r","line":"r","amount":1,"note":"x"}}'),
          throwsRule('E_SCHEMA'));
    });

    test('lock_on_period_end requires closeDelayDays (0..31)', () {
      expect(
          () => load(
              '"monthly":[{"lineId":"m","line":"月","settlement":"lock_on_period_end","amount":1}]'),
          throwsRule('E_SCHEMA'));
      expect(
          () => load(
              '"periodDefinition":{"type":"calendar_month","timezone":"account_frozen","closeDelayDays":32},'
              '"monthly":[{"lineId":"m","line":"月","settlement":"lock_on_period_end","amount":1}]'),
          throwsRule('E_SCHEMA'));
      final package = load(
          '"periodDefinition":{"type":"calendar_month","timezone":"account_frozen","closeDelayDays":0},'
          '"monthly":[{"lineId":"m","line":"月","settlement":"lock_on_month_end","amount":1}]');
      expect(package.period!.lines.single.settlement, 'lock_on_period_end');
    });

    test('obligations must declare every lifecycle policy', () {
      const base =
          '"session":{"conversionReward":{"lineId":"cr","line":"奖励","amount":1}},"obligations":[{'
          '"id":"o","on":"trial_converted","value":1,"unit":"hours","trigger":"immediate","redeemAs":"conversionReward",'
          '"pricingVersion":"origin","expiry":"never","onSourceDeleted":"cancel","onStudentMoved":"keep",'
          '"onRuleUpgrade":"keep","onExpired":"forfeit"';
      final error = errorOf(() => load('$base}]'));
      expect(error.code, 'E_OBLIGATION_POLICY');
      expect(error.message, contains('onSettled'));
      expect(load('$base,"onSettled":"keep"}]').obligations.single.immediate,
          isTrue);
      expect(() => load('$base,"onSettled":"keep","installments":3}]'),
          throwsRule('E_SCHEMA'));
      expect(
          () => load(
              '${base.replaceFirst('"trigger":"immediate"', '"trigger":{"event":"lesson_completed"}')},"onSettled":"keep"}]'),
          throwsRule('E_OBLIGATION_POLICY'));
    });

    test('redemption settlement: per_lesson or with_period, default with_period', () {
      const base =
          '"session":{"conversionReward":{"lineId":"cr","line":"奖励","amount":1}},"obligations":[{'
          '"id":"o","on":"trial_converted","value":1,"unit":"hours","trigger":"immediate","redeemAs":"conversionReward",'
          '"pricingVersion":"origin","expiry":"never","onSourceDeleted":"cancel","onStudentMoved":"keep",'
          '"onRuleUpgrade":"keep","onExpired":"forfeit","onSettled":"keep"';
      expect(load('$base}]').obligations.single.settlement, 'with_period');
      final perLesson = load('$base,"settlement":"per_lesson"}]');
      expect(perLesson.obligations.single.settlement, 'per_lesson');
      expect(describePackage(perLesson)['obligationSettlement'], {'o': 'per_lesson'});
      expect(describePackage(load('$base}]'))['obligationSettlement'], {'o': 'with_period'});
      expect(translatePackage(perLesson).join('\n'), contains('兑现金额像单节课一样由老师单独结算（per_lesson）'));
      expect(translatePackage(load('$base}]')).join('\n'), contains('随所在期间锁定或结算（with_period）'));
      final bad = errorOf(() => load('$base,"settlement":"lock_on_settle"}]'));
      expect([bad.code, bad.path], ['E_SCHEMA', '/obligations/0/settlement']);
      expect(bad.message, allOf(contains('per_lesson'), contains('with_period'), contains('不写时为 with_period')));
      // 结算方式属于金额算法（与期间明细的 settlement 相同），改它会改变算法摘要。
      expect(computationDigest(perLesson), isNot(computationDigest(load('$base}]'))));

      const shorthand = '"session":{"conversionReward":{"lineId":"cr","line":"奖励","amount":1}},'
          '"conversionReward":{"timing":"next_regular","pricingVersion":"origin","hours":1';
      expect(load('$shorthand}').obligations.single.settlement, 'with_period');
      expect(load('$shorthand,"settlement":"per_lesson"}').obligations.single.settlement, 'per_lesson');
      final badShorthand = errorOf(() => load('$shorthand,"settlement":"realtime"}'));
      expect([badShorthand.code, badShorthand.path], ['E_SCHEMA', '/conversionReward/settlement']);
    });
  });

  group('延迟权益', () {
    const body =
        '"session":{"conversionReward":{"lineId":"cr","line":"奖励","amount":1}},"obligations":[{'
        '"id":"cash","on":"lesson_completed","when":{">=":[{"var":"lesson.minutes"},120]},"value":5,"unit":"money",'
        '"trigger":"immediate","redeemAs":"conversionReward","pricingVersion":"current","expiry":"never",'
        '"onSourceDeleted":"cancel","onStudentMoved":"keep","onRuleUpgrade":"cancel","onExpired":"forfeit","onSettled":"keep"}]';

    test('immediate obligations are created and redeemed on the same event',
        () {
      final result = engineFor(body).obligations(j('{"events":['
          '{"id":"l1","type":"lesson_completed","utc":"2026-11-02T02:00:00Z","date":"2026-11-02","revisionId":"r9","studentId":"s1","lesson":{"type":"regular","minutes":120}},'
          '{"id":"l2","type":"lesson_completed","utc":"2026-11-03T02:00:00Z","date":"2026-11-03","studentId":"s1","lesson":{"type":"regular","minutes":60}}]}'));
      expect((result['byId'] as Map)['cash:l1'],
          containsPair('status', 'fulfilled'));
      expect((result['byId'] as Map).containsKey('cash:l2'), isFalse);
      expect((result['redemptions'] as List).single,
          containsPair('pricingRevisionId', 'r9'));
    });

    test('rule upgrade policy cancels active obligations; asOf expires by date',
        () {
      final engine = engineFor(body
          .replaceFirst('"trigger":"immediate"',
              '"trigger":{"event":"lesson_completed"},"maxPerEvent":1')
          .replaceFirst('"expiry":"never"', '"expiry":{"afterDays":10}'));
      final upgraded = engine.obligations(j('{"events":['
          '{"id":"l1","type":"lesson_completed","utc":"2026-11-02T02:00:00Z","date":"2026-11-02","studentId":"s1","lesson":{"type":"regular","minutes":120}},'
          '{"id":"up","type":"rule_upgrade","utc":"2026-11-03T02:00:00Z","date":"2026-11-03"}]}'));
      expect((upgraded['byId'] as Map)['cash:l1'],
          containsPair('status', 'cancelled'));
      final expired = engine.obligations(j('{"events":['
          '{"id":"l1","type":"lesson_completed","utc":"2026-11-02T02:00:00Z","date":"2026-11-02","studentId":"s1","lesson":{"type":"regular","minutes":120}}],'
          '"asOf":"2026-11-12"}'));
      expect((expired['byId'] as Map)['cash:l1'],
          containsPair('status', 'expired'));
      final notYet = engine.obligations(j('{"events":['
          '{"id":"l1","type":"lesson_completed","utc":"2026-11-02T02:00:00Z","date":"2026-11-02","studentId":"s1","lesson":{"type":"regular","minutes":120}}],'
          '"asOf":"2026-11-11"}'));
      expect(
          (notYet['byId'] as Map)['cash:l1'], containsPair('status', 'active'));
    });

    group('兑现课计价资料', () {
      String reward(String pricingVersion) =>
          '"parameters":[{"key":"grades","type":"grade_columns","columns":[{"key":"hourly","type":"money"}],'
          '"default":{"senior_1":{"hourly":90},"senior_2":{"hourly":100}}}],'
          '"session":{"conversionReward":{"lineId":"cr","line":"转化奖励","amount":{"*":[{"if":['
          '{"is_empty":{"var":"student.customHourlyRate"}},{"lookup":["grades",{"var":"grade.key"},"hourly"]},'
          '{"var":"student.customHourlyRate"}]},{"var":"lesson.rewardHours"}]}}},'
          '"conversionReward":{"timing":"next_regular","pricingVersion":"$pricingVersion","hours":2}';

      /// 转化时为高一、无自定义时薪；兑现时学生资料已变成 [later]。
      String price(String pricingVersion, String later) {
        final engine = engineFor(reward(pricingVersion));
        final result = engine.obligations(j('{"events":['
            '{"id":"conv","type":"trial_converted","utc":"2026-11-01T02:00:00Z","date":"2026-11-01","revisionId":"r1",'
            '"studentId":"s1","grade":{"key":"senior_1","label":"高一"},"student":{"customHourlyRate":null},"trial":{"kind":"new_sign"}},'
            '{"id":"l1","type":"lesson_completed","utc":"2026-12-01T02:00:00Z","date":"2026-12-01","revisionId":"r2",'
            '"studentId":"s1",$later,"lesson":{"type":"regular","minutes":60}}]}'));
        final redemption = (result['redemptions'] as List<Object?>).single
            as Map<String, Object?>;
        expect(redemption['pricingRevisionId'],
            pricingVersion == 'origin' ? 'r1' : 'r2');
        final context = redemption['pricingContext'] as Map<String, Object?>;
        final lesson = engine.session({
          'lesson': {
            'type': 'conversion_reward',
            'rewardHours': redemption['units']
          },
          ...context,
        });
        return amountOf(lesson, 'cr');
      }

      const promoted = '"grade":{"key":"senior_2"}';
      const customRate =
          '"grade":{"key":"senior_1"},"student":{"customHourlyRate":120}';

      test('origin uses the creation-time snapshot of student data', () {
        expect(price('origin', promoted), '180.00');
        expect(price('origin', customRate), '180.00');
      });

      test('current uses the student data at redemption time', () {
        expect(price('current', promoted), '200.00');
        expect(price('current', customRate), '240.00');
      });

      test('the snapshot travels with the obligation state', () {
        final engine = engineFor(reward('origin'));
        final created = engine.obligations(j(
            '{"events":[{"id":"conv","type":"trial_converted",'
            '"utc":"2026-11-01T02:00:00Z","date":"2026-11-01","studentId":"s1",'
            '"student":{"gradeKey":"senior_1","customHourlyRate":95},"trial":{"kind":"new_sign"}}]}'));
        final state = (created['obligations'] as List<Object?>).single
            as Map<String, Object?>;
        expect(
            canonicalJson(state['pricingContext']),
            '{"grade":{"key":"senior_1","label":null},"institution":{"fields":{},"id":null},'
            '"student":{"customHourlyRate":95,"fields":{},"id":"s1"}}');
        final redeemed = engine.obligations({
          'obligations': [state],
          'events': j(
              '[{"id":"l1","type":"lesson_completed","utc":"2026-11-02T02:00:00Z","date":"2026-11-02",'
              '"studentId":"s1","grade":{"key":"senior_2"},"lesson":{"type":"regular","minutes":60}}]'),
        });
        final redemption = (redeemed['redemptions'] as List<Object?>).single
            as Map<String, Object?>;
        expect(
            ((redemption['pricingContext'] as Map)['student']
                as Map)['customHourlyRate'],
            r('95'));
        final withoutSnapshot = Map.of(state)..remove('pricingContext');
        expect(
            () => engine.obligations({
                  'obligations': [withoutSnapshot],
                  'events': j(
                      '[{"id":"l1","type":"lesson_completed","utc":"2026-11-02T02:00:00Z",'
                      '"date":"2026-11-02","studentId":"s1","lesson":{"type":"regular","minutes":60}}]'),
                }),
            throwsRule('E_OBLIGATION_SNAPSHOT'));
      });
    });

    test('existing obligations from another revision are refused', () {
      expect(
          () => engineFor(body).obligations(j(
              '{"obligations":[{"id":"x","templateId":"other","sourceEventId":"e",'
              '"created":{"utc":"2026-11-01T00:00:00Z","clock":0,"id":"e"},"createdDate":"2026-11-01","unit":"hours",'
              '"total":1,"remaining":1,"status":"active"}]}')),
          throwsRule('E_OBLIGATION_TEMPLATE'));
    });
  });

  group('期间', () {
    PeriodWindow resolve(String def, {String? key, String? date}) =>
        PeriodDefinition.parse(j(def), '/periodDefinition')
            .resolve(key: key, date: date, timezone: 'Asia/Shanghai');

    test('calendar month and quarter are half-open', () {
      final month = resolve(
          '{"type":"calendar_month","timezone":"account_frozen"}',
          date: '2028-02-29');
      expect([month.key, '${month.start}', '${month.end}'],
          ['2028-02', '2028-02-01', '2028-03-01']);
      final quarter = resolve(
          '{"type":"calendar_quarter","timezone":"account_frozen"}',
          key: '2026-Q1');
      expect(
          ['${quarter.start}', '${quarter.end}'], ['2026-01-01', '2026-04-01']);
      expect(
          () => resolve('{"type":"calendar_month","timezone":"account_frozen"}',
              key: '2026-13'),
          throwsRule('E_PERIOD'));
    });

    test('calendar week honours the declared week start', () {
      final monday = resolve(
          '{"type":"calendar_week","timezone":"account_frozen","weekStart":"monday"}',
          date: '2026-11-08');
      expect([monday.key, '${monday.start}', '${monday.end}'],
          ['W2026-11-02', '2026-11-02', '2026-11-09']);
      final sunday = resolve(
          '{"type":"calendar_week","timezone":"account_frozen","weekStart":"sunday"}',
          date: '2026-11-08');
      expect(
          ['${sunday.start}', '${sunday.end}'], ['2026-11-08', '2026-11-15']);
      expect(
          () => resolve(
              '{"type":"calendar_week","timezone":"account_frozen","weekStart":"monday"}',
              key: 'W2026-11-03'),
          throwsRule('E_PERIOD'));
      final byDefault = resolve(
          '{"type":"calendar_week","timezone":"account_frozen"}',
          date: '2026-11-08');
      expect(['${byDefault.start}', '${byDefault.end}'],
          ['2026-11-02', '2026-11-09']);
      expect(
          PeriodDefinition.parse(
                  j('{"type":"calendar_week","timezone":"account_frozen"}'), '')
              .toJson()['weekStart'],
          'monday');
      expect(
          () => PeriodDefinition.parse(
              j('{"type":"calendar_week","timezone":"account_frozen","weekStart":"mon"}'),
              ''),
          throwsRule('E_SCHEMA'));
    });

    test('fixed cycle opens on the declared day of month', () {
      const def =
          '{"type":"fixed_cycle","timezone":"account_frozen","startDay":26}';
      final before = resolve(def, date: '2026-11-25');
      expect([before.key, '${before.start}', '${before.end}'],
          ['C2026-10-26', '2026-10-26', '2026-11-26']);
      final on = resolve(def, date: '2026-11-26');
      expect(['${on.start}', '${on.end}'], ['2026-11-26', '2026-12-26']);
      final january = resolve(def, date: '2027-01-03');
      expect('${january.start}', '2026-12-26');
      expect(
          () => PeriodDefinition.parse(
              j('{"type":"fixed_cycle","timezone":"account_frozen","startDay":32}'),
              ''),
          throwsRule('E_SCHEMA'));
      expect(
          () => PeriodDefinition.parse(
              j('{"type":"fixed_cycle","timezone":"account_frozen","startDay":0}'),
              ''),
          throwsRule('E_SCHEMA'));
    });

    test('fixed cycle day 29–31 clamps to the last day of shorter months', () {
      List<String> window(int day, String date) {
        final w = resolve(
            '{"type":"fixed_cycle","timezone":"account_frozen","startDay":$day}',
            date: date);
        return [w.key, '${w.start}', '${w.end}'];
      }

      expect(window(31, '2027-02-27'),
          ['C2027-01-31', '2027-01-31', '2027-02-28']);
      expect(window(31, '2027-02-28'),
          ['C2027-02-28', '2027-02-28', '2027-03-31']);
      expect(window(31, '2028-02-28'),
          ['C2028-01-31', '2028-01-31', '2028-02-29']);
      expect(window(31, '2028-02-29'),
          ['C2028-02-29', '2028-02-29', '2028-03-31']);
      expect(window(31, '2027-04-30'),
          ['C2027-04-30', '2027-04-30', '2027-05-31']);
      expect(window(31, '2027-04-29'),
          ['C2027-03-31', '2027-03-31', '2027-04-30']);
      expect(window(30, '2027-03-01'),
          ['C2027-02-28', '2027-02-28', '2027-03-30']);
      expect(window(29, '2027-02-28'),
          ['C2027-02-28', '2027-02-28', '2027-03-29']);
      expect(window(29, '2028-02-29'),
          ['C2028-02-29', '2028-02-29', '2028-03-29']);
      expect(
          resolve('{"type":"fixed_cycle","timezone":"account_frozen","startDay":31}',
                  key: 'C2027-02-28')
              .key,
          'C2027-02-28');
      expect(
          () => resolve(
              '{"type":"fixed_cycle","timezone":"account_frozen","startDay":31}',
              key: 'C2027-02-27'),
          throwsRule('E_PERIOD'));
    });

    test('fixed cycles stay contiguous and half-open for every start day', () {
      for (var day = 1; day <= 31; day++) {
        final def = PeriodDefinition.parse(
            j('{"type":"fixed_cycle","timezone":"account_frozen","startDay":$day}'),
            '');
        var date = LocalDate.parse('2026-12-01', '');
        PeriodWindow? previous;
        while (date < LocalDate.parse('2029-01-01', '')) {
          final w = def.resolve(date: '$date', timezone: 'Asia/Shanghai');
          expect(w.contains(date), isTrue, reason: 'startDay $day, $date');
          expect(w.start < w.end, isTrue);
          if (previous != null && previous.key != w.key) {
            expect(w.start, previous.end,
                reason: 'startDay $day, $date 前后周期之间不得有空隙或重叠');
          }
          previous = w;
          date = date.addDays(1);
        }
      }
    });

    test('rolling days ends on the given date inclusive', () {
      final window = resolve(
          '{"type":"rolling_days","timezone":"account_frozen","days":7}',
          date: '2026-11-15');
      expect([window.key, '${window.start}', '${window.end}'],
          ['R7:2026-11-15', '2026-11-09', '2026-11-16']);
      expect(
          resolve('{"type":"rolling_days","timezone":"account_frozen","days":7}',
                  key: 'R7:2026-11-15')
              .key,
          'R7:2026-11-15');
    });

    test('dates are pure calendar arithmetic', () {
      expect(LocalDate.parse('2026-11-03', '').isoWeekday, 2);
      expect(LocalDate.parse('1970-01-01', '').epochDay, 0);
      expect(
          LocalDate.fromEpochDay(LocalDate.parse('2028-02-29', '').epochDay)
              .toString(),
          '2028-02-29');
      expect(LocalDate.tryParse('2026-02-29'), isNull);
      expect(LocalDate.parse('2026-01-31', '').addMonths(1).toString(),
          '2026-02-28');
    });
  });
}
