import 'calculator.dart';
import 'errors.dart';
import 'json_access.dart';
import 'rational.dart';

const Set<String> trialStages = {
  'session', 'sessions', 'period', 'periodFor', 'obligations', 'month', //
};

/// 试算（第四道把关）：用任意数据或某个月的真实课次计算，金额与正式计算完全相同。
///
/// `{"stage": "session" | "sessions" | "period" | "periodFor" | "obligations", "input": ...}`
/// 直接调用对应阶段；`"month"` 把一个月（或一个期间）的全部课次先按单节课累计计价，
/// 再把每节课的明细作为已确认金额交给期间阶段，扣除被期间替代的单节明细后给出合计，
/// 用来与机构实发工资对照。
Map<String, Object?> runTrial(SalaryRuleEngine engine, Object? raw) {
  const path = '/input';
  final request = asObject(raw, path, '试算请求');
  checkKeys(request, const {'stage', 'input'}, path, '试算请求');
  final stage = requireString(request, 'stage', path, '试算请求');
  final input = request['input'];
  switch (stage) {
    case 'session':
      return {'stage': stage, 'result': engine.session(input)};
    case 'sessions':
      return {'stage': stage, 'result': engine.sessions(input)};
    case 'period':
      return {'stage': stage, 'result': engine.period(input)};
    case 'periodFor':
      return {'stage': stage, 'result': engine.periodFor(input)};
    case 'obligations':
      return {'stage': stage, 'result': engine.obligations(input)};
    case 'month':
      return {'stage': stage, ...monthTrial(engine, input)};
  }
  throw RuleError('E_REQUEST', '试算阶段「$stage」不支持；可选：${trialStages.join('、')}',
      path: pointer(path, 'stage'));
}

/// 一个期间的合计 = 期间内各节课的单节金额 − 被期间替代的单节明细 + 期间明细。
Map<String, Object?> monthTrial(SalaryRuleEngine engine, Object? raw) {
  const path = '/input/input';
  final input = asObject(raw, path, '月度试算输入');
  checkKeys(
      input,
      const {
        'period', 'timezone', 'lessons', 'students', 'grades', 'institution', //
        'fields', 'events', 'group',
      },
      path,
      '月度试算输入');
  final package = engine.package;
  final lessons = input['lessons'] == null
      ? const <Object?>[]
      : asArray(input['lessons'], pointer(path, 'lessons'), '课次列表');

  Map<String, Object?>? sessions;
  final perLesson = <String, Map<String, Object?>>{};
  if (package.sessionBranches.isNotEmpty) {
    sessions = engine.sessions({
      'lessons': lessons,
      if (input['students'] != null) 'students': input['students'],
      if (input['grades'] != null) 'grades': input['grades'],
      if (input['institution'] != null) 'institution': input['institution'],
    });
    for (final l in sessions['lessons'] as List<Object?>) {
      final lesson = l as Map<String, Object?>;
      perLesson[lesson['lessonId'] as String] =
          lesson['amounts'] as Map<String, Object?>;
    }
  }

  Map<String, Object?>? period;
  Set<String>? inWindow;
  final replaced = <String, List<String>>{};
  if (package.period != null) {
    final priced = [
      for (final raw in lessons)
        if (raw is Map<String, Object?> && raw['price'] != false)
          {
            ...raw,
            'lines': {
              for (final e
                  in (perLesson[raw['id']] ?? const <String, Object?>{})
                      .entries)
                e.key: Rational.tryParseDecimal(e.value as String),
            },
          },
    ];
    period = engine.period({
      for (final e in input.entries)
        if (e.key != 'lessons') e.key: e.value,
      package.scope == 'group' ? 'groupLessons' : 'lessons': priced,
    });
    final excluded = {
      for (final id in period['excludedLessonIds'] as List<Object?>)
        id as String
    };
    inWindow = {
      for (final l in priced)
        if (!excluded.contains(l['id'])) l['id'] as String
    };
    for (final r in period['replaced'] as List<Object?>) {
      final item = r as Map<String, Object?>;
      replaced[item['lessonId'] as String] = [
        for (final id in item['lineIds'] as List<Object?>) id as String
      ];
    }
  } else if (package.periodDefinition != null && input['period'] != null) {
    final periodJson = asObject(input['period'], pointer(path, 'period'), '期间');
    final window = engine.periodFor({
      ...periodJson,
      'timezone': requireString(input, 'timezone', path, '月度试算输入'),
    });
    final start = window['start'] as String;
    final end = window['end'] as String;
    inWindow = {
      for (final l in lessons)
        if (l is Map<String, Object?> &&
            l['date'] is String &&
            (l['date'] as String).compareTo(start) >= 0 &&
            (l['date'] as String).compareTo(end) < 0)
          l['id'] as String
    };
  }

  var lessonTotal = Rational.zero;
  var replacedTotal = Rational.zero;
  var counted = 0;
  final ids = perLesson.keys.toList()..sort();
  for (final id in ids) {
    if (inWindow != null && !inWindow.contains(id)) continue;
    counted++;
    final amounts = perLesson[id]!;
    for (final e in amounts.entries) {
      final amount = Rational.tryParseDecimal(e.value as String)!;
      lessonTotal += amount;
      if (replaced[id]?.contains(e.key) ?? false) replacedTotal += amount;
    }
  }
  final periodTotal = period == null
      ? Rational.zero
      : Rational.tryParseDecimal(period['total'] as String)!;
  final total = lessonTotal - replacedTotal + periodTotal;
  return {
    'sessions': sessions,
    'period': period,
    'summary': {
      'lessonCount': counted,
      'perLessonTotal': lessonTotal.toFixed(2),
      'replacedTotal': replacedTotal.toFixed(2),
      'periodTotal': periodTotal.toFixed(2),
      'total': total.toFixed(2),
      'totalFen': total.toCents().toInt(),
    },
  };
}
