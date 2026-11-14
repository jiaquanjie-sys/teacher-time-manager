import 'calculator.dart';
import 'compiler.dart';
import 'dates.dart';
import 'errors.dart';
import 'expr.dart';
import 'json.dart';
import 'limits.dart';
import 'package.dart';
import 'rational.dart';
import 'trial.dart';
import 'values.dart';

/// 平台语义测试集的版本；场景或判定规则变化时提高。
const String semanticSuiteVersion = 'ttm-semantic-suite@2';

/// 某项检查因缺少数据被跳过的场景超过这个百分比时，结论不可靠，判为不通过。
const int maxSkippedPercent = 20;

/// 平台维护的语义检查（官方包与投稿包在自带测试之外必须通过）。
const Map<String, String> semanticChecks = {
  'deterministic': '结果确定：同一输入重复计算、课次或事件换顺序、权益分批处理，结果都相同',
  'non_negative_base': '普通（base）明细在常见输入下不出现负数',
  'no_runtime_faults': '常见输入下不出现除零、溢出、递归或超出步数预算',
  'session_monotonic_duration': '单节课：其他条件相同时，课时（或奖励课时）越长，金额不会变少',
  'no_show_not_above_normal': '鸽子课金额不超过同一节课正常上课的金额',
  'same_instant_consistency': '同一时刻的两节课与相隔一分钟的两节课，按相同先后顺序累计时金额相同',
  'period_partition': '期间首尾相接、不重叠不遗漏；期间第一天和最后一天计入，前一天和结束日不计入',
  'period_monotonic_hours': '期间合计（单节金额 − 被替代明细 + 期间明细）不会因为正式课课时增加而变少',
  'replace_no_double_pay':
      '替代按课计薪时，没有被替代、仍按课计薪的课不会再计入 mode 为 replace 的期间明细（不重复计薪；mode 为 add 的明细是另加的钱，不受此限）',
  'obligation_conservation': '延迟权益：已兑现数量 + 剩余数量 = 权益总量，且不出现负数',
};

/// 这些错误说明规则在合理输入下自身有缺陷；其他错误（缺少数据、查表缺项等）只表示
/// 该场景不适用，跳过。
const Set<String> _faultCodes = {
  'E_OVERFLOW', 'E_STEP_BUDGET', 'E_DIV_ZERO', 'E_INTERNAL', 'E_RECURSION', //
  'E_TIER_NO_MATCH', 'E_ALLOCATE_UNCOVERED',
};

const int _maxFailuresPerCheck = 5;

/// 运行平台语义测试集。参数依次取 [params]、规则包的 `semanticParams`、参数默认值。
///
/// 任何一项适用的检查有超过 [maxSkippedPercent]% 的场景因缺少数据被跳过（包括全部被跳过），
/// 该项判为 `inconclusive`，整体不通过，并列出跳过原因，提示补全 `semanticParams`。
Map<String, Object?> runSemanticSuite(RulePackage package,
    {Object? params, EngineLimits limits = const EngineLimits()}) {
  final SalaryRuleEngine engine;
  try {
    engine = SalaryRuleEngine(package,
        params: params ?? package.semanticParams, limits: limits);
  } on RuleError catch (e) {
    return {
      'version': semanticSuiteVersion,
      'passed': false,
      'checks': const <Object?>[],
      'errors': [
        RuleError('E_SEMANTIC_PARAMS', '平台语义测试无法使用这份参数：${e.message}',
                path: e.path)
            .toJson()
      ],
    };
  }
  return _Suite(engine).run();
}

class _Check {
  _Check(this.id);
  final String id;
  final List<RuleError> failures = [];
  int scenarios = 0;
  int skipped = 0;
  bool applicable = false;

  /// 跳过原因（错误码与说明）→ 次数。
  final Map<String, int> skipReasons = {};

  void fail(String message, {String path = ''}) {
    if (failures.length < _maxFailuresPerCheck) {
      failures.add(RuleError(
          'E_SEMANTIC', '平台语义测试「${semanticChecks[id]}」未通过：$message',
          path: path));
    }
  }

  void skip(RuleError e) {
    skipped++;
    final message = e.message.replaceFirst(RegExp(r'^(课次|事件)「[^」]*」：'), '');
    final key = '${e.code} $message';
    skipReasons[key] = (skipReasons[key] ?? 0) + 1;
  }

  bool get inconclusive =>
      applicable &&
      skipped > 0 &&
      skipped * 100 > maxSkippedPercent * (scenarios + skipped);

  RuleError? inconclusiveError() {
    if (failures.isNotEmpty || !inconclusive) return null;
    final total = scenarios + skipped;
    final reasons = skipReasons.entries.toList()
      ..sort((a, b) => b.value != a.value
          ? b.value.compareTo(a.value)
          : a.key.compareTo(b.key));
    return RuleError(
        'E_SEMANTIC_COVERAGE',
        '平台语义测试「${semanticChecks[id]}」有 $skipped/$total 个场景'
            '（${skipped * 100 ~/ total}%）因缺少数据被跳过，超过上限 $maxSkippedPercent%，结论不可靠。'
            '请在 semanticParams 中提供完整、有代表性的参数（年级表每个年级的每一列、档位等都要填写）。'
            '跳过原因：${[
          for (final r in reasons.take(5)) '${r.key}（${r.value} 次）'
        ].join('；')}',
        path: '/semanticParams');
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'title': semanticChecks[id],
        'status': failures.isNotEmpty
            ? 'failed'
            : (inconclusive
                ? 'inconclusive'
                : (!applicable || scenarios == 0
                    ? 'not_applicable'
                    : 'passed')),
        'scenarios': scenarios,
        'skipped': skipped,
        'failures': [
          for (final f in failures) f.toJson(),
          if (inconclusiveError() case final e?) e.toJson(),
        ],
      };
}

class _Suite {
  _Suite(this.engine);

  final SalaryRuleEngine engine;
  late final RulePackage package = engine.package;
  final Map<String, _Check> checks = {
    for (final id in semanticChecks.keys) id: _Check(id),
  };

  late final List<String?> grades = _gradeKeys();
  late final Set<String> readVars = _readVars();
  late final bool readsPriorHours = readVars.any(priorHourVars.contains);

  late final String timezone = package.periodDefinition == null ||
          package.periodDefinition!.timezone == 'account_frozen'
      ? 'Asia/Shanghai'
      : package.periodDefinition!.timezone;

  Map<String, Object?> run() {
    checks['non_negative_base']!.applicable = true;
    checks['no_runtime_faults']!.applicable = true;
    _sessionScenarios();
    _batchScenarios();
    _periodPartition();
    _periodMonotonic();
    _replaceNoDoublePay();
    _obligationScenarios();
    final list = [for (final c in checks.values) c.toJson()];
    final errors = [
      for (final c in checks.values) ...[
        for (final f in c.failures) f.toJson(),
        if (c.inconclusiveError() case final e?) e.toJson(),
      ]
    ];
    return {
      'version': semanticSuiteVersion,
      'passed': errors.isEmpty,
      'checks': list,
      'errors': errors,
    };
  }

  /// 运行一个场景；规则自身缺陷记入对应检查，其他错误视为场景不适用。
  T? _attempt<T>(String checkId, String scenario, T Function() body) {
    final check = checks[checkId]!;
    try {
      final result = body();
      check.scenarios++;
      checks['non_negative_base']!.scenarios++;
      checks['no_runtime_faults']!.scenarios++;
      return result;
    } on RuleError catch (e) {
      if (e.code == 'E_NEGATIVE') {
        checks['non_negative_base']!
          ..applicable = true
          ..scenarios += 1
          ..fail('$scenario：${e.message}', path: e.path);
      } else if (_faultCodes.contains(e.code)) {
        checks['no_runtime_faults']!
          ..applicable = true
          ..scenarios += 1
          ..fail('$scenario：${e.code} ${e.message}', path: e.path);
      } else {
        check.skip(e);
        if (check.id != 'non_negative_base')
          checks['non_negative_base']!.skip(e);
        if (check.id != 'no_runtime_faults')
          checks['no_runtime_faults']!.skip(e);
      }
      return null;
    }
  }

  List<String?> _gradeKeys() {
    final keys = <String>{};
    for (final v in engine.params.values.values) {
      if (v is GradeTable) keys.addAll(v.rows.keys);
    }
    final sorted = keys.toList()..sort();
    return sorted.isEmpty ? const [null] : sorted.take(4).toList();
  }

  Iterable<Expr> _roots() sync* {
    yield* package.definitions.values;
    for (final b in package.sessionBranches.values) {
      for (final l in b.lines) {
        yield* l.expressions.map((c) => c.expr);
      }
    }
    for (final t in package.obligations) {
      for (final c in [t.when, t.value, t.triggerWhen, t.cancelWhen]) {
        if (c != null) yield c.expr;
      }
    }
    final period = package.period;
    if (period != null) {
      for (final r in period.replaces) {
        yield r.when.expr;
      }
      for (final l in period.lines) {
        yield* l.expressions.map((c) => c.expr);
      }
    }
  }

  Iterable<Expr> _all() sync* {
    final stack = [..._roots()];
    while (stack.isNotEmpty) {
      final e = stack.removeLast();
      yield e;
      if (e is! RefExpr) stack.addAll(e.children);
    }
  }

  Set<String> _readVars() => {
        for (final e in _all())
          if (e is VarExpr && !e.isItem) e.name,
      };

  // ------------------------------------------------------------ 单节课场景

  String _scenario(Object? input) => '场景输入 ${canonicalJson(input)}';

  Map<String, Object?> _sessionInput(
      {required String type,
      required String? grade,
      required Rational? rate,
      required Rational prior,
      String? trialKind,
      bool? converted,
      required int minutes,
      Rational? rewardHours,
      bool noShow = false}) {
    return {
      'lesson': {
        'id': 'semantic-lesson',
        'type': type,
        'noShow': noShow,
        'minutes': Rational.fromInt(minutes),
        if (rewardHours != null) 'rewardHours': rewardHours,
        'date': '2026-11-02',
        'utc': '2026-11-02T02:00:00Z',
        'timezone': timezone,
      },
      'student': {
        'id': 'semantic-student',
        if (rate != null) 'customHourlyRate': rate,
        'priorRegularHours': prior,
        'priorRegularHoursHere': prior,
        'priorRegularHoursGroup': prior,
      },
      if (grade != null) 'grade': {'key': grade},
      if (trialKind != null)
        'trial': {'kind': trialKind, 'converted': converted},
      'institution': {'id': 'semantic-institution'},
    };
  }

  void _sessionScenarios() {
    final branches = package.sessionBranches;
    if (branches.isEmpty) return;
    final types = [
      if (branches.containsKey('regular')) 'regular',
      if (branches.containsKey('trial')) 'trial',
      if (branches.containsKey('conversionReward')) 'conversion_reward',
    ];
    final hasNoShow = branches.containsKey('noShow');
    checks['session_monotonic_duration']!.applicable = types.isNotEmpty;
    checks['no_show_not_above_normal']!.applicable = hasNoShow;
    checks['deterministic']!.applicable = true;
    final rates = [null, Rational.zero, Rational.fromInt(100)];
    final priors = readsPriorHours
        ? [Rational.zero, Rational.fromInt(20), Rational.fromInt(100)]
        : [Rational.zero];
    var repeated = false;
    for (final type in types) {
      final trials = type == 'trial'
          ? const [
              ('new_sign', true),
              ('new_sign', false),
              ('expand', true),
              ('expand', false)
            ]
          : const [(null, null)];
      for (final grade in grades) {
        for (final rate in rates) {
          for (final prior in priors) {
            for (final (kind, converted) in trials) {
              Rational? previous;
              var previousLabel = '';
              for (var step = 1; step <= 4; step++) {
                final input = _sessionInput(
                    type: type,
                    grade: grade,
                    rate: rate,
                    prior: prior,
                    trialKind: kind,
                    converted: converted,
                    minutes: type == 'conversion_reward' ? 60 : 30 * step,
                    rewardHours: type == 'conversion_reward'
                        ? Rational.fromInt(step, 2)
                        : null);
                final result = _attempt('session_monotonic_duration',
                    _scenario(input), () => engine.session(input));
                if (result == null) continue;
                final total = _amount(result['total']);
                if (!repeated) {
                  repeated = true;
                  final again = _attempt('deterministic', _scenario(input),
                      () => engine.session(input));
                  if (again != null &&
                      canonicalJson(again) != canonicalJson(result)) {
                    checks['deterministic']!
                        .fail('同一输入两次计算结果不同；${_scenario(input)}');
                  }
                }
                if (previous != null && total < previous) {
                  checks['session_monotonic_duration']!.fail(
                      '时长更长的课金额反而更少：$previousLabel 为 ${previous.toCanonicalString()} 元，'
                      '${_scenario(input)} 为 ${total.toCanonicalString()} 元');
                }
                previous = total;
                previousLabel = _scenario(input);
                if (hasNoShow) {
                  final noShowInput = _sessionInput(
                      type: type,
                      grade: grade,
                      rate: rate,
                      prior: prior,
                      trialKind: kind,
                      converted: converted,
                      minutes: type == 'conversion_reward' ? 60 : 30 * step,
                      rewardHours: type == 'conversion_reward'
                          ? Rational.fromInt(step, 2)
                          : null,
                      noShow: true);
                  final noShow = _attempt(
                      'no_show_not_above_normal',
                      _scenario(noShowInput),
                      () => engine.session(noShowInput));
                  if (noShow != null && _amount(noShow['total']) > total) {
                    checks['no_show_not_above_normal']!.fail(
                        '鸽子课 ${_amount(noShow['total']).toCanonicalString()} 元高于正常上课的 '
                        '${total.toCanonicalString()} 元；${_scenario(noShowInput)}');
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  Rational _amount(Object? text) => Rational.tryParseDecimal(text as String)!;

  // -------------------------------------------------------------- 批量场景

  Map<String, Object?> _batchLesson(String id, String student, String utc) => {
        'id': id,
        'studentId': student,
        'type': 'regular',
        'minutes': Rational.fromInt(90),
        'date': utc.substring(0, 10),
        'utc': utc,
      };

  void _batchScenarios() {
    if (!package.sessionBranches.containsKey('regular')) return;
    final grade = grades.first;
    final students = {
      for (final s in const ['s1', 's2'])
        s: {if (grade != null) 'gradeKey': grade},
    };
    final lessons = [
      for (var day = 2; day <= 5; day++) ...[
        _batchLesson('a$day', 's1', '2026-11-0${day}T02:00:00Z'),
        _batchLesson('b$day', 's2', '2026-11-0${day}T03:00:00Z'),
      ],
      _batchLesson('a6', 's1', '2026-11-06T02:00:00Z'),
      _batchLesson('a7', 's1', '2026-11-06T02:00:00Z'),
    ];
    Map<String, Object?> input(List<Map<String, Object?>> list) =>
        {'lessons': list, 'students': students};
    final ordered = _attempt('deterministic', '批量课次（10 节，两名学生）',
        () => engine.sessions(input(lessons)));
    if (ordered == null) return;
    final reversed = _attempt('deterministic', '批量课次倒序',
        () => engine.sessions(input(lessons.reversed.toList())));
    if (reversed != null &&
        canonicalJson(ordered['byLesson']) !=
            canonicalJson(reversed['byLesson'])) {
      checks['deterministic']!.fail('课次换顺序后单节金额不同：'
          '原顺序 ${canonicalJson(ordered['byLesson'])}，倒序 ${canonicalJson(reversed['byLesson'])}');
    }
    if (readVars.contains('lesson.utc')) return;
    final check = checks['same_instant_consistency']!..applicable = true;
    final shifted = [
      for (final l in lessons)
        l['id'] == 'a7' ? {...l, 'utc': '2026-11-06T02:01:00Z'} : l,
    ];
    final later = _attempt('same_instant_consistency', '同一时刻改为相隔一分钟',
        () => engine.sessions(input(shifted)));
    if (later != null &&
        canonicalJson(ordered['byLesson']) !=
            canonicalJson(later['byLesson'])) {
      check.fail('学生 s1 的课 a6、a7 同在 2026-11-06T02:00:00Z 开始时，单节金额为 '
          '${canonicalJson(ordered['byLesson'])}；把 a7 推后一分钟（先后顺序不变）后为 '
          '${canonicalJson(later['byLesson'])}');
    }
  }

  // -------------------------------------------------------------- 期间场景

  Map<String, Object?> _window(String date) =>
      engine.periodFor({'date': date, 'timezone': timezone});

  void _periodPartition() {
    final def = package.periodDefinition;
    if (def == null) return;
    final check = checks['period_partition']!..applicable = true;
    var day = const LocalDate(2026, 1, 1);
    final last = const LocalDate(2028, 12, 31);
    while (!(last < day)) {
      final date = day.toString();
      final problem = _attempt('period_partition', '日期 $date', () {
        final w = _window(date);
        final start = LocalDate.tryParse(w['start'] as String)!;
        final end = LocalDate.tryParse(w['end'] as String)!;
        final range = '[${w['start']}, ${w['end']})';
        if (day < start || !(day < end)) return '日期 $date 不在它所属的期间 $range 内';
        if (def.type == 'rolling_days') {
          return end != day.addDays(1) || start != day.addDays(1 - def.days!)
              ? '滚动期间 $date 的窗口应为截至当天的最近 ${def.days} 天，实际 $range'
              : null;
        }
        final next = _window(end.toString());
        final previous = _window(start.addDays(-1).toString());
        return next['start'] != w['end'] || previous['end'] != w['start']
            ? '期间 $range 与相邻期间 [${previous['start']}, ${previous['end']})、'
                '[${next['start']}, ${next['end']}) 没有首尾相接'
            : null;
      });
      if (problem != null) check.fail(problem);
      day = day.addDays(day.day >= 26 ? 1 : 5);
    }
    if (package.period == null) return;
    final w = _window('2026-11-15');
    final start = LocalDate.tryParse(w['start'] as String)!;
    final end = LocalDate.tryParse(w['end'] as String)!;
    final lessons = [
      for (final (id, date) in [
        ('before', start.addDays(-1)),
        ('first', start),
        ('last', end.addDays(-1)),
        ('after', end),
      ])
        {
          'id': id,
          'studentId': 's1',
          'type': 'regular',
          'minutes': Rational.fromInt(60),
          'date': date.toString(),
          'utc': '${date}T02:00:00Z',
          if (grades.first != null) 'gradeKey': grades.first,
        },
    ];
    final input = {
      'period': {'key': w['key']},
      'timezone': timezone,
      'lessons': lessons,
    };
    final result =
        _attempt('period_partition', '期间边界', () => monthTrial(engine, input));
    if (result == null) return;
    final period = result['period'] as Map<String, Object?>;
    final excluded = [
      for (final id in period['excludedLessonIds'] as List<Object?>)
        id as String
    ]..sort();
    if (period['lessonCount'] != 2 ||
        canonicalJson(excluded) != canonicalJson(['after', 'before'])) {
      check.fail('期间 ${w['key']} 应计入第一天和最后一天的课、排除前一天和结束日的课，'
          '实际计入 ${period['lessonCount']} 节，排除 ${canonicalJson(excluded)}');
    }
  }

  List<Rational> _thresholds() {
    final values = <Rational>{};
    void add(Tiers tiers) {
      for (final t in tiers.tiers) {
        values.add(t.from);
        if (t.to != null) values.add(t.to!);
      }
    }

    for (final v in engine.params.values.values) {
      if (v is Tiers) add(v);
    }
    for (final e in _all()) {
      if (e is TiersLiteralExpr) add(e.value);
    }
    final grid = <Rational>{Rational.zero, Rational.one};
    for (final t in values) {
      for (final d in [-1, 0, 1]) {
        final p = t + Rational.fromInt(d);
        if (!p.isNegative && p < Rational.fromInt(1000)) grid.add(p);
      }
    }
    final top = grid.reduce((a, b) => a > b ? a : b);
    grid.add(top + Rational.fromInt(10));
    return (grid.toList()..sort()).take(16).toList();
  }

  List<Map<String, Object?>> _monthLessons(
      Rational hours, LocalDate start, int days, String? grade,
      {String prefix = 'm'}) {
    final scaled = hours * Rational.fromInt(60);
    var minutes = (scaled.numerator + scaled.denominator - BigInt.one) ~/
        scaled.denominator;
    final lessons = <Map<String, Object?>>[];
    var i = 0;
    while (minutes > BigInt.zero) {
      final chunk = minutes > BigInt.from(180) ? BigInt.from(180) : minutes;
      final date = start.addDays(i % days);
      lessons.add({
        'id': '$prefix${(i + 1).toString().padLeft(4, '0')}',
        'studentId': 's1',
        'type': 'regular',
        'minutes': Rational(chunk),
        'date': date.toString(),
        'utc': '${date}T02:00:00Z',
        if (grade != null) 'gradeKey': grade,
      });
      minutes -= chunk;
      i++;
    }
    return lessons;
  }

  void _periodMonotonic() {
    if (package.period == null) return;
    final check = checks['period_monotonic_hours']!..applicable = true;
    final w = _window('2026-11-15');
    final start = LocalDate.tryParse(w['start'] as String)!;
    final end = LocalDate.tryParse(w['end'] as String)!;
    final days = end.epochDay - start.epochDay;
    final grid = _thresholds();
    for (final grade in grades.take(2)) {
      Rational? previous;
      Rational? previousHours;
      for (final hours in grid) {
        final input = {
          'period': {'key': w['key']},
          'timezone': timezone,
          'lessons': _monthLessons(hours, start, days, grade),
        };
        final result = _attempt(
            'period_monotonic_hours',
            '期间 ${w['key']} 正式课 ${hours.toCanonicalString()} 小时',
            () => monthTrial(engine, input));
        if (result == null) continue;
        final total =
            _amount((result['summary'] as Map<String, Object?>)['total']);
        if (previous != null && total < previous) {
          check.fail(
              '${grade == null ? '' : '年级 $grade、'}期间正式课 ${previousHours!.toCanonicalString()} 小时'
              '合计 ${previous.toCanonicalString()} 元，增加到 ${hours.toCanonicalString()} 小时后'
              '合计反而为 ${total.toCanonicalString()} 元（每节课最多 3 小时、全部为同一学生、无自定义时薪）');
        }
        previous = total;
        previousHours = hours;
      }
    }
  }

  void _replaceNoDoublePay() {
    final stage = package.period;
    if (stage == null || stage.replaces.isEmpty) return;
    final check = checks['replace_no_double_pay']!..applicable = true;
    // 只有 mode 为 replace 的期间明细替代按课计薪；mode 为 add 的明细是另加的钱，
    // 本来就可以统计已按课计薪的课。
    final replacementLines = {
      for (final l in stage.lines)
        if (l.effectiveMode == 'replace') l.lineId,
    };
    final w = _window('2026-11-15');
    final start = LocalDate.tryParse(w['start'] as String)!;
    final grade = grades.first;
    Map<String, Object?> lesson(String id, int day,
            {String type = 'regular',
            bool noShow = false,
            String student = 's1'}) =>
        {
          'id': id,
          'studentId': student,
          'type': type,
          'noShow': noShow,
          'minutes': Rational.fromInt(90),
          'date': start.addDays(day).toString(),
          'utc': '${start.addDays(day)}T02:00:00Z',
          if (grade != null) 'gradeKey': grade,
          if (type == 'trial')
            'trial': {'kind': 'new_sign', 'converted': false},
        };
    final lessons = [
      lesson('r1', 0),
      lesson('r2', 1),
      lesson('custom', 2, student: 's2'),
      lesson('noshow', 3, noShow: true),
      if (package.sessionBranches.containsKey('trial'))
        lesson('trial', 4, type: 'trial'),
    ];
    final students = {
      's2': {'customHourlyRate': Rational.fromInt(100)},
    };
    Map<String, Object?> input(List<Map<String, Object?>> list) => {
          'period': {'key': w['key']},
          'timezone': timezone,
          'lessons': list,
          'students': students,
        };
    Rational replacementTotal(Map<String, Object?> trial) {
      var total = Rational.zero;
      final period = trial['period'] as Map<String, Object?>;
      for (final l in period['lines'] as List<Object?>) {
        final line = l as Map<String, Object?>;
        if (replacementLines.contains(line['lineId']))
          total += _amount(line['amount']);
      }
      return total;
    }

    final all = _attempt('replace_no_double_pay', '替代按课计薪的混合课次',
        () => monthTrial(engine, input(lessons)));
    if (all == null) return;
    final base = replacementTotal(all);
    final sessions = all['sessions'] as Map<String, Object?>?;
    final byLesson =
        (sessions?['byLesson'] as Map<String, Object?>?) ?? const {};
    final period = all['period'] as Map<String, Object?>;
    final replaced = {
      for (final r in period['replaced'] as List<Object?>)
        (r as Map<String, Object?>)['lessonId']: {
          for (final id in r['lineIds'] as List<Object?>) id,
        },
    };
    for (final l in lessons) {
      final id = l['id'] as String;
      final amounts = (byLesson[id] as Map<String, Object?>?) ?? const {};
      var kept = Rational.zero;
      for (final e in amounts.entries) {
        if (!(replaced[id]?.contains(e.key) ?? false)) kept += _amount(e.value);
      }
      if (kept > Rational.zero) {
        final without = _attempt(
            'replace_no_double_pay',
            '去掉课次 $id',
            () => monthTrial(
                engine, input([...lessons.where((x) => x['id'] != id)])));
        if (without == null) continue;
        final other = replacementTotal(without);
        if (other != base) {
          check.fail(
              '课次「$id」仍按课计薪 ${kept.toCanonicalString()} 元，同时也计入了 mode 为 replace 的期间明细'
              '（${replacementLines.join('、')}）：去掉这节课后这些明细合计由 ${base.toCanonicalString()} 元'
              '变为 ${other.toCanonicalString()} 元。替代声明的 when 应覆盖这些明细统计的全部课次；'
              '如果这条明细本来就是在按课计薪之外另加的钱，请把它的 mode 改为 add');
        }
      }
    }
  }

  // -------------------------------------------------------------- 延迟权益

  void _obligationScenarios() {
    if (package.obligations.isEmpty) return;
    final check = checks['obligation_conservation']!..applicable = true;
    checks['deterministic']!.applicable = true;
    final grade = grades.first;
    Map<String, Object?> lessonEvent(int day) {
      final date = '2026-11-${day.toString().padLeft(2, '0')}';
      return {
        'id': 'l$day',
        'type': 'lesson_completed',
        'utc': '${date}T02:00:00Z',
        'date': date,
        'studentId': 's1',
        'institutionId': 'semantic-institution',
        if (grade != null) 'grade': {'key': grade},
        'lesson': {
          'id': 'l$day',
          'type': 'regular',
          'minutes': Rational.fromInt(120)
        },
      };
    }

    final events = <Map<String, Object?>>[
      {
        'id': 'conv',
        'type': 'trial_converted',
        'utc': '2026-11-01T02:00:00Z',
        'date': '2026-11-01',
        'studentId': 's1',
        'institutionId': 'semantic-institution',
        if (grade != null) 'grade': {'key': grade},
        'trial': {'kind': 'new_sign', 'converted': true},
        'lesson': {
          'id': 't1',
          'type': 'trial',
          'minutes': Rational.fromInt(40)
        },
      },
      for (var day = 2; day <= 8; day++) lessonEvent(day),
    ];
    final whole = _attempt('obligation_conservation', '试听转化后连续 7 节正式课',
        () => engine.obligations({'events': events}));
    if (whole == null) return;
    for (final o in whole['obligations'] as List<Object?>) {
      final state = o as Map<String, Object?>;
      final total = state['total'] as Rational;
      var redeemed = Rational.zero;
      for (final r in whole['redemptions'] as List<Object?>) {
        final item = r as Map<String, Object?>;
        if (item['obligationId'] == state['id']) {
          final units = item['units'] as Rational;
          if (units.isNegative) check.fail('权益「${state['id']}」出现负的兑现数量 $units');
          redeemed += units;
        }
      }
      final remaining = state['remaining'] as Rational;
      if (remaining.isNegative || redeemed + remaining != total) {
        check.fail('权益「${state['id']}」总量 ${total.toCanonicalString()}，'
            '已兑现 ${redeemed.toCanonicalString()}，剩余 ${remaining.toCanonicalString()}，不守恒');
      }
    }
    final first = _attempt('deterministic', '权益分批处理（前 4 个事件）',
        () => engine.obligations({'events': events.take(4).toList()}));
    if (first == null) return;
    final second = _attempt(
        'deterministic',
        '权益分批处理（其余事件）',
        () => engine.obligations({
              'events': events.skip(4).toList(),
              'obligations': first['obligations'],
            }));
    if (second == null) return;
    final count = (first['redemptions'] as List<Object?>).length +
        (second['redemptions'] as List<Object?>).length;
    if (canonicalJson(second['byId']) != canonicalJson(whole['byId']) ||
        count != (whole['redemptions'] as List<Object?>).length) {
      checks['deterministic']!.fail('同一批事件一次处理与分两次处理（带上第一次输出的权益快照）结果不同：'
          '一次处理 ${canonicalJson(whole['byId'])}，分两次 ${canonicalJson(second['byId'])}');
    }
  }
}
