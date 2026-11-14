import 'package:salary_rules/salary_rules.dart';
import 'package:salary_rules/src/values.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const String tierParams = '''[
  {"key":"overtime","type":"tiers","default":[{"from":60,"add":8},{"from":100,"add":12}]},
  {"key":"base","type":"tiers","default":[{"from":0,"value":3500},{"from":0.3,"value":4000}]},
  {"key":"gap","type":"tiers","default":[{"from":10,"to":20,"value":"A"},{"from":30,"value":"B"}]}
]''';

const String gradeParams = '''[
  {"key":"grades","type":"grade_columns","columns":[
    {"key":"hourly","type":"money"},{"key":"trial","type":"money"},{"key":"senior","type":"bool"},{"key":"billing","type":"text"}],
   "default":{"senior_1":{"hourly":90,"senior":true,"billing":"high"},"junior_high":{"hourly":80,"trial":26.67,"senior":false}}}
]''';

RecordList lessons(List<Map<String, Object?>> items) => RecordList('lessons', [
      for (final item in items)
        {
          'lesson.type': 'regular',
          'lesson.noShow': false,
          'student.customHourlyRate': null,
          ...item,
        },
    ]);

void main() {
  group('取值', () {
    test('var reads framework data, null stays null', () {
      expect(
          evalExpr('{"var":"lesson.hours"}', vars: {'lesson.hours': r('1.5')}),
          r('1.5'));
      expect(evalExpr('{"var":"student.customHourlyRate"}', vars: {}), isNull);
      expect(
          evalExpr('{"var":["lesson.type"]}', vars: {'lesson.type': 'trial'}),
          'trial');
    });

    test('param reads declared parameters and errors when unfilled', () {
      const params =
          '[{"key":"rate","type":"money"},{"key":"pct","type":"percent","default":50}]';
      expect(evalExpr('{"param":"pct"}', params: params), r('50'));
      expect(
          evalExpr('{"param":"rate"}', params: params, values: '{"rate":12.5}'),
          r('12.5'));
      expect(() => evalExpr('{"param":"rate"}', params: params),
          throwsRule('E_PARAM_MISSING'));
      expect(() => evalExpr('{"param":"nope"}', params: params),
          throwsRule('E_UNKNOWN_PARAM'));
    });

    test('unknown data path is rejected statically', () {
      expect(() => evalExpr('{"var":"lesson.price"}'),
          throwsRule('E_UNKNOWN_VAR'));
    });
  });

  group('算术', () {
    test('+ - * / min max', () {
      expect(evalExpr('{"+":[1,2,3.5]}'), r('6.5'));
      expect(evalExpr('{"-":[10,2.5]}'), r('7.5'));
      expect(evalExpr('{"-":[3]}'), r('-3'));
      expect(evalExpr('{"*":[90,{"/":[90,60]}]}'), r('135'));
      expect(evalExpr('{"/":[100,3]}'), Rational.fromInt(100, 3));
      expect(evalExpr('{"min":[3,1,2]}'), r('1'));
      expect(evalExpr('{"max":[3,1,2]}'), r('3'));
    });

    test(
        'intermediate values are not rounded; round_money rounds half away from zero',
        () {
      expect(evalExpr('{"*":[{"/":[100,3]},3]}'), r('100'));
      expect(evalExpr('{"round_money":{"/":[100,3]}}'), r('33.33'));
      expect(evalExpr('{"round_money":1.005}'), r('1.01'));
      expect(evalExpr('{"round_money":-1.005}'), r('-1.01'));
      expect(evalExpr('{"*":[{"round_money":{"/":[100,3]}},3]}'), r('99.99'));
    });

    test('division by zero fails at the divisor node', () {
      final e = errorOf(() => evalExpr('{"/":[1,{"-":[2,2]}]}'));
      expect(e.code, 'E_DIV_ZERO');
      expect(e.path, '/expr/~1/1');
      expect(e.aiText, contains('除数为 0'));
    });

    test('null and wrong types never become 0', () {
      final e = errorOf(
          () => evalExpr('{"+":[1,{"var":"student.customHourlyRate"}]}'));
      expect(e.code, 'E_NULL');
      expect(e.path, '/expr/+/1');
      expect(() => evalExpr('{"*":[2,"3"]}'), throwsRule('E_TYPE'));
    });

    test('overflow fails the calculation', () {
      expect(() => evalExpr('{"*":[100000000,100000000]}'),
          throwsRule('E_OVERFLOW'));
    });

    test('arity and syntax are checked statically', () {
      expect(() => evalExpr('{"/":[1]}'), throwsRule('E_ARITY'));
      expect(() => evalExpr('{"pow":[2,3]}'), throwsRule('E_UNKNOWN_OP'));
      expect(() => evalExpr('{"+":[1,null]}'), throwsRule('E_SYNTAX'));
      expect(() => evalExpr('{"+":[1,2],"-":[1]}'), throwsRule('E_SYNTAX'));
      expect(() => evalExpr('{"+":[1,[2]]}'), throwsRule('E_SYNTAX'));
    });
  });

  group('比较与逻辑', () {
    test('comparisons on numbers, text, dates and times', () {
      expect(evalExpr('{"==":[1.0,1]}'), isTrue);
      expect(evalExpr('{"!=":["a","b"]}'), isTrue);
      expect(evalExpr('{">=":[60,60]}'), isTrue);
      expect(evalExpr('{">":[60,60]}'), isFalse);
      expect(evalExpr('{"<":[59.99,60]}'), isTrue);
      expect(evalExpr('{"<=":["2026-11-01","2026-11-01"]}'), isTrue);
      expect(evalExpr('{"<":["09:30","10:00"]}'), isTrue);
      expect(() => evalExpr('{"<":["a","b"]}'), throwsRule('E_TYPE'));
      expect(() => evalExpr('{"==":[1,"1"]}'), throwsRule('E_TYPE'));
      expect(() => evalExpr('{"==":[{"var":"trial.kind"},"new_sign"]}'),
          throwsRule('E_NULL'));
    });

    test('and/or short-circuit, not, is_empty', () {
      const guarded =
          '{"and":[{"not":{"is_empty":{"var":"trial.kind"}}},{"==":[{"var":"trial.kind"},"expand"]}]}';
      expect(evalExpr(guarded), isFalse);
      expect(evalExpr(guarded, vars: {'trial.kind': 'expand'}), isTrue);
      expect(evalExpr('{"or":[true,{"var":"lesson.noShow"}]}'), isTrue);
      expect(() => evalExpr('{"or":[false,{"var":"lesson.noShow"}]}'),
          throwsRule('E_NULL'));
      expect(() => evalExpr('{"and":[true,1]}'), throwsRule('E_TYPE'));
      expect(
          evalExpr('{"is_empty":{"var":"student.customHourlyRate"}}'), isTrue);
      expect(
          evalExpr('{"is_empty":{"var":"student.customHourlyRate"}}',
              vars: {'student.customHourlyRate': Rational.zero}),
          isFalse);
      expect(evalExpr('{"is_empty":""}'), isTrue);
    });
  });

  group('条件', () {
    test('if supports multiple branches and only evaluates the chosen one', () {
      const expr =
          '{"if":[{"<":[{"var":"lesson.hours"},1]},"short",{"<":[{"var":"lesson.hours"},2]},"normal",{"var":"trial.kind"}]}';
      expect(evalExpr(expr, vars: {'lesson.hours': r('0.5')}), 'short');
      expect(evalExpr(expr, vars: {'lesson.hours': r('1.5')}), 'normal');
      expect(evalExpr(expr, vars: {'lesson.hours': r('3'), 'trial.kind': 'x'}),
          'x');
      expect(() => evalExpr('{"if":[true,1]}'), throwsRule('E_ARITY'));
    });

    test('case matches literals with optional default', () {
      const expr =
          '{"case":[{"var":"trial.kind"},"new_sign",80,"expand",50,0]}';
      expect(evalExpr(expr, vars: {'trial.kind': 'new_sign'}), r('80'));
      expect(evalExpr(expr, vars: {'trial.kind': 'expand'}), r('50'));
      expect(evalExpr(expr, vars: {'trial.kind': 'other'}), r('0'));
      expect(
          evalExpr(
              '{"case":[{"var":"lesson.weekday"},6,"sat",7,"sun","weekday"]}',
              vars: {'lesson.weekday': r('7')}),
          'sun');
      expect(
          evalExpr('{"case":[{"var":"trial.converted"},true,1,false,2]}',
              vars: {'trial.converted': false}),
          r('2'));
      expect(() => evalExpr('{"case":["x","a",1,"b",2]}'),
          throwsRule('E_NO_BRANCH'));
      expect(
          () => evalExpr('{"case":["x","a",1,"a",2]}'), throwsRule('E_SYNTAX'));
      expect(() => evalExpr(expr), throwsRule('E_NULL'));
    });
  });

  group('查表', () {
    test('lookup returns the cell or fails on missing rows and cells', () {
      expect(
          evalExpr('{"lookup":["grades","senior_1","hourly"]}',
              params: gradeParams),
          r('90'));
      expect(
          evalExpr('{"lookup":["grades","senior_1","billing"]}',
              params: gradeParams),
          'high');
      expect(
          evalExpr('{"lookup":["grades",{"var":"grade.key"},"senior"]}',
              params: gradeParams, vars: {'grade.key': 'junior_high'}),
          isFalse);
      final missingRow = errorOf(() => evalExpr(
          '{"lookup":["grades","senior_3","hourly"]}',
          params: gradeParams));
      expect(missingRow.code, 'E_LOOKUP_MISSING');
      expect(missingRow.message, contains('senior_3'));
      expect(
          () => evalExpr('{"lookup":["grades","senior_1","trial"]}',
              params: gradeParams),
          throwsRule('E_LOOKUP_MISSING'));
      expect(
          () => evalExpr('{"lookup":["grades","senior_1","price"]}',
              params: gradeParams),
          throwsRule('E_UNKNOWN_COLUMN'));
      expect(
          () => evalExpr('{"lookup":["nope","senior_1","hourly"]}',
              params: gradeParams),
          throwsRule('E_UNKNOWN_PARAM'));
    });
  });

  group('分档 tier_pick', () {
    test('from is inclusive, the next from closes the band, last band is open',
        () {
      Object? pick(String v) =>
          evalExpr('{"tier_pick":[$v,{"param":"base"}]}', params: tierParams);
      expect(pick('0'), r('3500'));
      expect(pick('0.29'), r('3500'));
      expect(pick('0.3'), r('4000'));
      expect(pick('1'), r('4000'));
      expect(() => pick('-0.1'), throwsRule('E_TIER_NO_MATCH'));
    });

    test('explicit to leaves a gap; field name is selectable', () {
      Object? pick(String v) =>
          evalExpr('{"tier_pick":[$v,{"param":"gap"}]}', params: tierParams);
      expect(pick('10'), 'A');
      expect(pick('19.99'), 'A');
      expect(() => pick('20'), throwsRule('E_TIER_NO_MATCH'));
      expect(pick('30'), 'B');
      expect(
          evalExpr('{"tier_pick":[65,{"param":"overtime"},"add"]}',
              params: tierParams),
          r('8'));
      expect(
          () => evalExpr('{"tier_pick":[65,{"param":"overtime"}]}',
              params: tierParams),
          throwsRule('E_TIER'));
    });

    test('literal tiers are validated: strictly increasing and non-overlapping',
        () {
      expect(
          evalExpr(
              '{"tier_pick":[5,[{"from":0,"value":1},{"from":5,"value":2}]]}'),
          r('2'));
      final e = errorOf(() => evalExpr(
          '{"tier_pick":[5,[{"from":100,"value":1},{"from":80,"value":2}]]}'));
      expect(e.code, 'E_TIER');
      expect(e.message, contains('门槛 80 必须大于第 1 档门槛 100'));
      expect(
          () => evalExpr(
              '{"tier_pick":[5,[{"from":0,"to":10,"value":1},{"from":5,"value":2}]]}'),
          throwsRule('E_TIER'));
      expect(() => evalExpr('{"tier_pick":[5,[{"from":0,"to":0,"value":1}]]}'),
          throwsRule('E_TIER'));
    });
  });

  group('累进 tiered', () {
    test(
        'excess_only stacks additive tiers: below / equal / above each threshold',
        () {
      Object? bonus(String hours) =>
          evalExpr('{"tiered":[$hours,{"param":"overtime"},"excess_only"]}',
              params: tierParams);
      const expected = {
        '59': '0', '60': '0', '61': '8', '99': '312', '100': '320',
        '101': '340', '120': '720', //
      };
      expected.forEach((hours, amount) =>
          expect(bonus(hours), r(amount), reason: '$hours 课时'));
    });

    test('excess_only with to only counts quantity inside each band', () {
      expect(
          evalExpr(
              '{"tiered":[15,[{"from":0,"to":10,"add":1},{"from":10,"add":2}],"excess_only"]}'),
          r('20'));
      expect(
          evalExpr(
              '{"tiered":[5,[{"from":0,"to":10,"add":1},{"from":10,"add":2}],"excess_only"]}'),
          r('5'));
    });

    test('all mode pays every unit once the tier is reached', () {
      expect(evalExpr('{"tiered":[99,[{"from":100,"add":5}],"all"]}'), r('0'));
      expect(
          evalExpr('{"tiered":[100,[{"from":100,"add":5}],"all"]}'), r('500'));
      expect(
          evalExpr(
              '{"tiered":[120,[{"from":60,"add":1},{"from":100,"add":2}],"all"]}'),
          r('360'));
      expect(
          evalExpr(
              '{"tiered":[15,[{"from":0,"to":10,"add":1},{"from":10,"add":2}],"all"]}'),
          r('30'));
      expect(() => evalExpr('{"tiered":[1,[{"from":0,"add":1}],"some"]}'),
          throwsRule('E_SYNTAX'));
    });
  });

  group('分段计价 segmented', () {
    const tiers = '[{"from":20,"add":15},{"from":40,"add":5}]';
    Object? seg(String start, String length, [String t = tiers]) =>
        evalExpr('{"segmented":[$start,$length,90,$t]}');

    test('splits only at thresholds strictly inside the interval', () {
      expect(seg('0', '50'), r('5000'));
      expect(seg('50', '10'), r('1100'));
      expect(seg('19', '1'), r('90'));
      expect(seg('20', '1'), r('105'));
      expect(seg('19.5', '1'), r('97.5'));
      expect(seg('39', '2'), r('215'));
      expect(seg('10', '0'), r('0'));
    });

    test('a tier with to ends its bonus', () {
      expect(evalExpr('{"segmented":[4,8,10,[{"from":5,"to":10,"add":3}]]}'),
          r('95'));
    });

    test('negative length and null start fail', () {
      expect(() => seg('0', '-1'), throwsRule('E_RANGE'));
      expect(
          () => evalExpr(
              '{"segmented":[{"var":"student.priorRegularHours"},1,90,$tiers]}'),
          throwsRule('E_NULL'));
    });
  });

  group('集合汇总', () {
    final data = {
      'period.lessons': lessons([
        {'lesson.id': 'a', 'lesson.hours': r('2'), 'grade.key': 'senior_1'},
        {
          'lesson.id': 'b',
          'lesson.hours': r('1.5'),
          'grade.key': 'junior_high'
        },
        {
          'lesson.id': 'c',
          'lesson.hours': r('3'),
          'grade.key': 'senior_1',
          'student.customHourlyRate': r('150')
        },
        {
          'lesson.id': 'd',
          'lesson.hours': r('1'),
          'grade.key': 'senior_1',
          'lesson.noShow': true
        },
      ]),
    };
    const counted =
        '{"and":[{"not":{"var":"item.lesson.noShow"}},{"is_empty":{"var":"item.student.customHourlyRate"}}]}';

    test('sum and count filter with item.*', () {
      expect(
          evalExpr(
              '{"sum":[{"var":"period.lessons"},$counted,{"var":"item.lesson.hours"}]}',
              vars: data),
          r('3.5'));
      expect(
          evalExpr(
              '{"sum":[{"var":"period.lessons"},true,{"var":"item.lesson.hours"}]}',
              vars: data),
          r('7.5'));
      expect(
          evalExpr('{"count":[{"var":"period.lessons"},$counted]}', vars: data),
          r('2'));
      expect(evalExpr('{"count":[{"var":"period.lessons"},false]}', vars: data),
          r('0'));
    });

    test('group_sum returns keys in stable order', () {
      final result = evalExpr(
          '{"group_sum":[{"var":"period.lessons"},{"var":"item.grade.key"},true,{"var":"item.lesson.hours"}]}',
          vars: data) as KeyedNumbers;
      expect([for (final e in result.entries) '${e.key}=${e.value}'],
          ['junior_high=1.5', 'senior_1=6']);
    });

    test(
        'item outside a collection and non-collections are rejected statically',
        () {
      expect(
          () => evalExpr('{"var":"item.lesson.hours"}'), throwsRule('E_SCOPE'));
      expect(() => evalExpr('{"sum":[{"var":"lesson.hours"},true,1]}'),
          throwsRule('E_TYPE'));
      expect(
          () => evalExpr(
              '{"sum":[{"var":"period.lessons"},true,{"var":"item.price"}]}',
              vars: data),
          throwsRule('E_UNKNOWN_VAR'));
    });

    test('sum fails on null values instead of skipping them', () {
      expect(
          () => evalExpr(
              '{"sum":[{"var":"period.lessons"},true,{"var":"item.lesson.rewardHours"}]}',
              vars: data),
          throwsRule('E_NULL'));
    });
  });

  group('课时分配 allocate', () {
    const groups =
        '{"group_sum":[{"var":"period.lessons"},{"var":"item.grade.key"},true,{"var":"item.lesson.hours"}]}';
    const bands = '[{"from":0,"to":50},{"from":50,"to":80},{"from":80}]';
    Map<String, Object?> data(Map<String, String> hours) => {
          'period.lessons': lessons([
            for (final e in hours.entries)
              {'lesson.hours': r(e.value), 'grade.key': e.key},
          ]),
        };

    test('fills cheapest groups first and splits across bands', () {
      final pieces = evalExpr(
        '{"allocate":[$groups,{"case":[{"var":"item.key"},"cheap",65,"mid",80,100]},$bands,'
        '{"case":[{"var":"item.band.index"},0,0,1,10,20]}]}',
        vars: data({'exp': '40', 'cheap': '30', 'mid': '20'}),
      ) as RecordList;
      expect([
        for (final p in pieces.items)
          '${p['key']}:${p['band.index']}:${p['quantity']}:${p['amount']}',
      ], [
        'cheap:0:30:0',
        'mid:0:20:0',
        'exp:1:30:300',
        'exp:2:10:200'
      ]);
    });

    test('ties in price are ordered by key', () {
      final pieces = evalExpr(
          '{"allocate":[$groups,1,[{"from":0,"to":10},{"from":10}],{"var":"item.band.index"}]}',
          vars: data({'b': '10', 'a': '10'})) as RecordList;
      expect([for (final p in pieces.items) '${p['key']}:${p['band.index']}'],
          ['a:0', 'b:1']);
    });

    test('quantities not covered by the bands fail', () {
      expect(
          () => evalExpr('{"allocate":[$groups,1,[{"from":50}],0]}',
              vars: data({'a': '60'})),
          throwsRule('E_ALLOCATE_UNCOVERED'));
      expect(
          () => evalExpr(
              '{"allocate":[{"var":"period.lessons"},1,[{"from":0}],0]}'),
          throwsRule('E_TYPE'));
    });
  });

  group('definitions / ref', () {
    test('ref reuses definitions and reports the reference chain', () {
      const defs =
          '{"rate":{"*":[{"var":"lesson.hours"},{"ref":"price"}]},"price":{"/":[90,{"var":"lesson.minutes"}]}}';
      expect(
          evalExpr('{"ref":"rate"}',
              definitions: defs,
              vars: {'lesson.hours': r('2'), 'lesson.minutes': r('120')}),
          r('1.5'));
      final e = errorOf(() => evalExpr('{"ref":"rate"}',
          definitions: defs,
          vars: {'lesson.hours': r('2'), 'lesson.minutes': Rational.zero}));
      expect(e.code, 'E_DIV_ZERO');
      expect(e.path, '/definitions/price/~1/1');
      expect(e.via, ['/expr', '/definitions/rate/*/1']);
      expect(e.aiText, contains('经由 /expr → /definitions/rate/*/1 引用'));
    });

    test('cycles and unknown references are rejected statically', () {
      final e = errorOf(() => evalExpr('{"ref":"a"}',
          definitions: '{"a":{"+":[1,{"ref":"b"}]},"b":{"ref":"a"}}'));
      expect(e.code, 'E_CYCLE');
      expect(e.message, contains('a → b → a'));
      expect(() => evalExpr('{"ref":"x"}'), throwsRule('E_UNKNOWN_REF'));
      expect(() => load('"definitions":{"self":{"ref":"self"}}'),
          throwsRule('E_CYCLE'));
    });
  });
}
