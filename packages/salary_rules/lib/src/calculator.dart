import 'compiler.dart' show normalAmountVar, regularAmountVar;
import 'coverage_recorder.dart';
import 'dates.dart';
import 'errors.dart';
import 'expr.dart';
import 'facts.dart';
import 'fixtures.dart';
import 'hashing.dart';
import 'json_access.dart';
import 'limits.dart';
import 'lines.dart';
import 'obligations.dart';
import 'package.dart';
import 'params.dart';
import 'period_definition.dart';
import 'rational.dart';
import 'values.dart';

const Map<String, String> _branchForType = {
  'regular': 'regular',
  'trial': 'trial',
  'conversion_reward': 'conversionReward',
};

const Map<String, String> _lessonTypeLabels = {
  'regular': '正式课',
  'trial': '试听课',
  'conversion_reward': '转化奖励课',
};

/// 规则引擎入口：一份规则包 + 一份参数快照。所有方法纯函数式、结果确定。
class SalaryRuleEngine {
  SalaryRuleEngine(this.package,
      {Object? params, this.limits = const EngineLimits(), this.coverage})
      : params = ResolvedParams.resolve(package.parameters, params, limits),
        facts = FactBuilder(package.fields);

  final RulePackage package;
  final ResolvedParams params;
  final EngineLimits limits;
  final FactBuilder facts;

  /// 只在运行规则包测试做覆盖检查时提供。
  final CoverageRecorder? coverage;

  EvalContext newContext(Map<String, Object?> vars) => EvalContext(
      vars: vars,
      params: params.values,
      stepBudget: limits.stepBudget,
      coverage: coverage);

  late final String paramsDigest = digestOf(params.snapshot);

  String _hash(String stage, Object? input) => calculationHash(
      stage: stage,
      packageDigest: package.digest,
      paramsDigest: paramsDigest,
      input: input);

  Map<String, Object?> _withHashes(String calc, Map<String, Object?> output) =>
      {
        ...output,
        'calculationHash': calc,
        'outputHash': outputHash(calc, output)
      };

  // ---------------------------------------------------------------- session

  /// 单节课：输入直接给出 `student.priorRegularHours*`（不做累计）。
  Map<String, Object?> session(Object? rawInput) {
    const path = '/input';
    final input = asObject(rawInput, path, '单节课输入');
    checkKeys(
        input,
        const {'lesson', 'student', 'grade', 'trial', 'institution'},
        path,
        '单节课输入');
    final lessonJson = asObject(input['lesson'], pointer(path, 'lesson'), '课次');
    final studentJson = input['student'] == null
        ? null
        : asObject(input['student'], pointer(path, 'student'), '学生');
    final vars = <String, Object?>{
      ...facts.lesson(lessonJson, pointer(path, 'lesson')),
      ...facts.student(studentJson, pointer(path, 'student')),
      ..._priors(studentJson, pointer(path, 'student')),
      ..._grade(input['grade'], lessonJson, studentJson, null,
          pointer(path, 'grade')),
      ...facts.trial(
          input['trial'] ?? lessonJson['trial'], pointer(path, 'trial')),
      ...facts.institution(input['institution'], pointer(path, 'institution')),
    };
    return _priceToJson(vars);
  }

  Map<String, Object?> _priors(Map<String, Object?>? student, String path) {
    final map = student ?? const <String, Object?>{};
    Rational? read(String key) {
      final v = optionalNumber(map, key, path, '学生');
      if (v != null && v.isNegative) {
        throw RuleError('E_INPUT', '$key 不能为负数', path: pointer(path, key));
      }
      return v;
    }

    return {
      'student.priorRegularHours': read('priorRegularHours'),
      'student.priorRegularHoursHere': read('priorRegularHoursHere'),
      'student.priorRegularHoursGroup': read('priorRegularHoursGroup'),
    };
  }

  Map<String, Object?> _grade(
      Object? gradeRaw,
      Map<String, Object?> lesson,
      Map<String, Object?>? student,
      Map<String, Object?>? labels,
      String path) {
    if (gradeRaw != null) {
      final g = asObject(gradeRaw, path, '年级');
      checkKeys(g, const {'key', 'label'}, path, '年级');
      return facts.grade(optionalString(g, 'key', path, '年级'),
          optionalString(g, 'label', path, '年级'));
    }
    final key = (lesson['gradeKey'] ?? student?['gradeKey']) as String?;
    final label = key == null ? null : labels?[key];
    return facts.grade(key, label is String ? label : null);
  }

  Map<String, Object?> _priceToJson(Map<String, Object?> vars) {
    final ctx = newContext(vars);
    final priced = _price(ctx, vars);
    final usedInputs = {
      'data': {
        for (final e in ctx.usedVars.entries) e.key: valueToJson(e.value),
      },
      'params': {
        for (final k in ctx.usedParams)
          if (params.snapshot.containsKey(k)) k: params.snapshot[k],
      },
    };
    final output = <String, Object?>{
      'lessonId': vars['lesson.id'],
      'branch': priced.branch,
      ...summarizeLines(priced.lines),
      'usedInputs': usedInputs,
    };
    return _withHashes(_hash('session', usedInputs), output);
  }

  ({String branch, List<LineResult> lines}) _price(
      EvalContext ctx, Map<String, Object?> vars) {
    final type = vars['lesson.type'] as String;
    final noShow = vars['lesson.noShow'] == true;
    final typeBranch = _branchForType[type]!;
    final branchName = noShow ? 'noShow' : typeBranch;
    // 分支选择本身依赖课型与鸽子课标记，必须进入最小输入，否则不同分支可能得到相同的计算哈希。
    ctx.usedVars['lesson.type'] = type;
    ctx.usedVars['lesson.noShow'] = noShow;
    final branch = package.sessionBranches[branchName];
    coverage?.sessionBranches.add(branchName);
    if (branch == null) {
      // 规则包没有声明鸽子课怎么计价：任何课型的鸽子课都不产生薪资。
      if (noShow) return (branch: branchName, lines: const []);
      throw RuleError('E_NO_BRANCH',
          '规则包没有声明${sessionBranchLabels[branchName]}（session.$branchName），无法为${_lessonTypeLabels[type]}计价',
          path: '/session');
    }
    if (noShow) {
      ctx.vars = {...vars};
      ctx.lazyVars[normalAmountVar] =
          () => _amountAsAttended(ctx, vars, typeBranch);
      ctx.lazyVars[regularAmountVar] =
          () => _amountAsAttended(ctx, vars, 'regular');
    }
    final lines = <LineResult>[];
    for (final line in branch.lines) {
      final result = evaluateLine(line, ctx);
      if (result != null) lines.add(result);
    }
    ctx.usedVars['lesson.noShow'] = noShow;
    return (branch: branchName, lines: lines);
  }

  /// 鸽子课的参考金额：在同一规则修订下以 `lesson.noShow=false` 运行 [branchName]，
  /// 各明细取整到分后相加。该分支未声明时为空值（读取后参与运算即报错）。
  Rational? _amountAsAttended(
      EvalContext ctx, Map<String, Object?> vars, String branchName) {
    final branch = package.sessionBranches[branchName];
    if (branch == null) return null;
    final saved = ctx.vars;
    ctx.vars = {...vars, 'lesson.noShow': false};
    try {
      var amount = Rational.zero;
      for (final line in branch.lines) {
        final result = evaluateLine(line, ctx);
        if (result != null) amount += result.amount;
      }
      return amount;
    } finally {
      ctx.vars = saved;
    }
  }

  // --------------------------------------------------------------- sessions

  /// 一批课次：按全序计价键排序后逐条累计学生正式课课时，同一时刻也依次计入（D30）。
  /// 输入视为该学生从头开始的完整历史；只传部分窗口时须在 `students.<id>.base` 给出起始累计。
  Map<String, Object?> sessions(Object? rawInput) {
    const path = '/input';
    final input = asObject(rawInput, path, '批量课次输入');
    checkKeys(input, const {'lessons', 'students', 'grades', 'institution'},
        path, '批量课次输入');
    final lessons = expandLessons(
        input['lessons'], pointer(path, 'lessons'), package, limits);
    final students = input['students'] == null
        ? const <String, Object?>{}
        : asObject(input['students'], pointer(path, 'students'), 'students');
    final grades = input['grades'] == null
        ? null
        : asObject(input['grades'], pointer(path, 'grades'), 'grades');
    final institutionVars =
        facts.institution(input['institution'], pointer(path, 'institution'));
    final defaultInstitution = institutionVars['institution.id'] as String?;

    final entries = <_BatchLesson>[];
    final ids = <String>{};
    for (var i = 0; i < lessons.length; i++) {
      final lPath = pointer(pointer(path, 'lessons'), i);
      final json = asObject(lessons[i], lPath, '课次');
      final id = requireString(json, 'id', lPath, '课次');
      if (!ids.add(id)) {
        throw RuleError('E_INPUT', '课次 id「$id」重复', path: pointer(lPath, 'id'));
      }
      final studentId = requireString(json, 'studentId', lPath, '课次');
      final studentJson = students[studentId] == null
          ? null
          : asObject(students[studentId],
              pointer(pointer(path, 'students'), studentId), '学生');
      entries.add(_BatchLesson(
        id: id,
        path: lPath,
        json: json,
        studentId: studentId,
        studentJson: studentJson,
        key: pricingKeyOf(json, lPath),
        price: optionalBool(json, 'price', lPath, '课次') ?? true,
      ));
    }
    entries.sort((a, b) => a.key.compareTo(b.key));
    for (var i = 1; i < entries.length; i++) {
      if (entries[i].key.compareTo(entries[i - 1].key) == 0) {
        throw RuleError('E_INPUT',
            '课次「${entries[i].id}」与「${entries[i - 1].id}」的计价键完全相同，无法确定先后',
            path: entries[i].path);
      }
    }
    final recorder = coverage;
    if (recorder != null) {
      final instants = <String>{};
      for (final e in entries) {
        final utc = e.key.utc;
        if (!instants.add('${e.studentId}|${utc.epochSecond}|${utc.nanos}')) {
          recorder.sameInstant = true;
        }
      }
    }

    final all = <String, Rational>{};
    final here = <String, Rational>{};
    final group = <String, Rational>{};
    final results = <Map<String, Object?>>[];
    for (final entry in entries) {
      final base = _base(entry.studentJson, entry.path);
      final lessonVars = facts.lesson(entry.json, entry.path);
      final institutionId =
          (lessonVars['lesson.institutionId'] as String?) ?? defaultInstitution;
      final groupId = entry.json['groupId'] as String?;
      final hereKey =
          institutionId == null ? null : '${entry.studentId}|$institutionId';
      final groupKey = institutionId == null && groupId == null
          ? null
          : '${entry.studentId}|${groupId == null ? 'i:$institutionId' : 'g:$groupId'}';
      final priorAll = (all[entry.studentId] ?? base.all);
      final priorHere = hereKey == null
          ? null
          : (here[hereKey] ??
              base.institutions[institutionId] ??
              Rational.zero);
      final priorGroup = groupKey == null
          ? null
          : (group[groupKey] ??
              (groupId == null
                  ? base.institutions[institutionId]
                  : base.groups[groupId]) ??
              Rational.zero);
      if (entry.price) {
        final vars = <String, Object?>{
          ...lessonVars,
          'lesson.institutionId': institutionId,
          ...facts.student(entry.studentJson, pointer(path, 'students'),
              id: entry.studentId),
          'student.priorRegularHours': priorAll,
          'student.priorRegularHoursHere': priorHere,
          'student.priorRegularHoursGroup': priorGroup,
          ..._grade(entry.json['grade'], entry.json, entry.studentJson, grades,
              pointer(entry.path, 'grade')),
          ...facts.trial(entry.json['trial'], pointer(entry.path, 'trial')),
          ...institutionVars,
        };
        try {
          results.add({
            ..._priceToJson(vars),
            'pricingKey': entry.key.toJson(),
          });
        } on RuleError catch (e) {
          throw RuleError(e.code, '课次「${entry.id}」：${e.message}',
              path: e.path, via: e.via);
        }
      }
      if (lessonVars['lesson.type'] == 'regular' &&
          lessonVars['lesson.noShow'] != true) {
        final hours = lessonVars['lesson.hours'] as Rational?;
        if (hours == null) {
          throw RuleError('E_INPUT', '正式课「${entry.id}」缺少时长，无法累计学生课时',
              path: entry.path);
        }
        all[entry.studentId] = priorAll + hours;
        if (hereKey != null) here[hereKey] = priorHere! + hours;
        if (groupKey != null) group[groupKey] = priorGroup! + hours;
      }
    }
    final output = <String, Object?>{
      'lessons': results,
      'byLesson': {
        for (final r in results) r['lessonId'] as String: r['amounts']
      },
    };
    return _withHashes(_hash('sessions', input), output);
  }

  _Base _base(Map<String, Object?>? student, String path) {
    final raw = student?['base'];
    if (raw == null) return _Base(Rational.zero, const {}, const {});
    final map = asObject(raw, pointer(path, 'base'), '起始累计课时');
    checkKeys(map, const {'all', 'institutions', 'groups'},
        pointer(path, 'base'), '起始累计课时');
    final basePath = pointer(path, 'base');
    Map<String, Rational> numbers(String key) {
      final m = map[key] == null
          ? const <String, Object?>{}
          : asObject(map[key], pointer(basePath, key), key);
      final result = <String, Rational>{};
      for (final e in m.entries) {
        final v = e.value;
        if (v is! Rational || v.isNegative) {
          throw RuleError('E_INPUT', '起始累计课时必须是非负数字',
              path: pointer(pointer(basePath, key), e.key));
        }
        result[e.key] = v;
      }
      return result;
    }

    final all = optionalNumber(map, 'all', basePath, '起始累计课时') ?? Rational.zero;
    if (all.isNegative) {
      throw RuleError('E_INPUT', '起始累计课时必须是非负数字',
          path: pointer(basePath, 'all'));
    }
    return _Base(all, numbers('institutions'), numbers('groups'));
  }

  // ----------------------------------------------------------------- period

  Map<String, Object?> period(Object? rawInput) {
    const path = '/input';
    final stage = package.period;
    if (stage == null) {
      throw RuleError('E_NO_STAGE', '规则包没有期间阶段（period 或 monthly）',
          path: '/period');
    }
    final input = asObject(rawInput, path, '期间输入');
    checkKeys(
        input,
        const {
          'period', 'timezone', 'lessons', 'groupLessons', 'events',
          'students', //
          'grades', 'institution', 'group', 'fields',
        },
        path,
        '期间输入');
    final def = stage.definition;
    final timezone = requireString(input, 'timezone', path, '期间输入');
    if (!ianaZonePattern.hasMatch(timezone)) {
      throw RuleError('E_DATE', '期间时区「$timezone」不是有效的 IANA 时区名',
          path: pointer(path, 'timezone'));
    }
    if (def.timezone != 'account_frozen' && def.timezone != timezone) {
      throw RuleError(
          'E_TIMEZONE', '规则要求期间时区为 ${def.timezone}，输入的期间时区是 $timezone',
          path: pointer(path, 'timezone'));
    }
    final periodJson = asObject(input['period'], pointer(path, 'period'), '期间');
    checkKeys(periodJson, const {'key', 'date'}, pointer(path, 'period'), '期间');
    final window = def.resolve(
        key: optionalString(periodJson, 'key', pointer(path, 'period'), '期间'),
        date: optionalString(periodJson, 'date', pointer(path, 'period'), '期间'),
        timezone: timezone,
        path: pointer(path, 'period'));

    final collectionKey = package.scope == 'group' ? 'groupLessons' : 'lessons';
    final otherKey = package.scope == 'group' ? 'lessons' : 'groupLessons';
    if (input[otherKey] != null) {
      throw RuleError('E_INPUT',
          '${package.scope == 'group' ? '计薪组级' : '机构级'}规则只读取 $collectionKey，不能提供 $otherKey',
          path: pointer(path, otherKey));
    }
    final students = input['students'] == null
        ? const <String, Object?>{}
        : asObject(input['students'], pointer(path, 'students'), 'students');
    final grades = input['grades'] == null
        ? null
        : asObject(input['grades'], pointer(path, 'grades'), 'grades');
    final rawLessons = expandLessons(
        input[collectionKey], pointer(path, collectionKey), package, limits);
    final items = <Map<String, Object?>>[];
    final excluded = <String>[];
    final includedDates = <LocalDate>[];
    final ids = <String>{};
    for (var i = 0; i < rawLessons.length; i++) {
      final lPath = pointer(pointer(path, collectionKey), i);
      final json = asObject(rawLessons[i], lPath, '课次');
      final id = requireString(json, 'id', lPath, '课次');
      if (!ids.add(id))
        throw RuleError('E_INPUT', '课次 id「$id」重复', path: pointer(lPath, 'id'));
      final lessonVars = facts.lesson(json, lPath);
      final dateText = lessonVars['lesson.date'] as String?;
      if (dateText == null) {
        throw RuleError('E_DATE', '课次「$id」缺少冻结的本地日期 date，无法判断所属期间',
            path: lPath);
      }
      final lessonZone = lessonVars['lesson.timezone'] as String?;
      if (def.timezone != 'account_frozen' &&
          lessonZone != null &&
          lessonZone != def.timezone) {
        throw RuleError('E_TIMEZONE',
            '课次「$id」冻结的时区是 $lessonZone，规则要求按 ${def.timezone} 归期；引擎不做时区换算',
            path: pointer(lPath, 'timezone'));
      }
      final date = LocalDate.parse(dateText, pointer(lPath, 'date'));
      if (!window.contains(date)) {
        excluded.add(id);
        continue;
      }
      includedDates.add(date);
      final studentId = json['studentId'] as String?;
      final inlineStudent = json['student'];
      final studentJson = inlineStudent != null
          ? asObject(inlineStudent, pointer(lPath, 'student'), '学生')
          : (studentId != null && students[studentId] != null
              ? asObject(students[studentId],
                  pointer(pointer(path, 'students'), studentId), '学生')
              : null);
      items.add({
        ...lessonVars,
        ...facts.student(studentJson, pointer(lPath, 'student'), id: studentId),
        ..._grade(
            json['grade'], json, studentJson, grades, pointer(lPath, 'grade')),
        ...facts.trial(json['trial'], pointer(lPath, 'trial')),
        ..._confirmedLines(json['lines'], pointer(lPath, 'lines')),
      });
    }
    items.sort((a, b) =>
        (a['lesson.id'] as String).compareTo(b['lesson.id'] as String));

    final events =
        _periodEvents(input['events'], pointer(path, 'events'), window);
    final lessonList = RecordList('lessons', items);
    final institutionVars =
        facts.institution(input['institution'], pointer(path, 'institution'));
    final vars = <String, Object?>{
      'period.key': window.key,
      'period.start': window.start.toString(),
      'period.end': window.end.toString(),
      'period.type': window.type,
      'period.timezone': window.timezone,
      'period.events': events,
      if (package.scope == 'group')
        'period.groupLessons': lessonList
      else
        'period.lessons': lessonList,
      if (window.type == 'calendar_month') 'month.key': window.key,
      if (window.type == 'calendar_month' && package.scope == 'institution')
        'month.lessons': lessonList,
      ...institutionVars,
      'group.id': input['group'] == null
          ? null
          : requireString(
              asObject(input['group'], pointer(path, 'group'), '计薪组'),
              'id',
              pointer(path, 'group'),
              '计薪组'),
      ...facts.ownerFields('period', input['fields'], pointer(path, 'fields')),
    };
    final ctx = newContext(vars);
    coverage?.period(window, includedDates, excluded.length);

    final replaced = <Map<String, Object?>>[];
    if (stage.replaces.isNotEmpty) {
      for (final item in items) {
        final lineIds = <String>[];
        ctx.items.add(item);
        try {
          for (final rule in stage.replaces) {
            ctx.step(rule.when.expr);
            final applies = rule.when.expr.boolean(ctx, '替代声明的 when 条件');
            coverage?.outcome(rule.when.expr.path, applies);
            if (applies) {
              for (final id in rule.sessionLineIds) {
                if (!lineIds.contains(id)) lineIds.add(id);
              }
            }
          }
        } finally {
          ctx.items.removeLast();
        }
        if (lineIds.isNotEmpty)
          replaced.add({'lessonId': item['lesson.id'], 'lineIds': lineIds});
      }
    }

    final lines = <LineResult>[];
    for (final line in stage.lines) {
      final result = evaluateLine(line, ctx);
      if (result != null) lines.add(result);
    }
    final summary = summarizeLines(lines);
    final lockOn = def.closeDelayDays == null
        ? null
        : window.end.addDays(def.closeDelayDays!).toString();
    summary['lines'] = [
      for (final l in summary['lines'] as List<Object?>)
        {
          ...(l as Map<String, Object?>),
          if (l['settlement'] == 'lock_on_period_end') 'lockOnOrAfter': lockOn,
        },
    ];
    final output = <String, Object?>{
      'period': window.toJson(),
      'lessonCount': items.length,
      'excludedLessonIds': excluded,
      'replaced': replaced,
      ...summary,
    };
    return _withHashes(_hash('period', input), output);
  }

  /// 服务器已确认的单节明细金额（`lineId → 金额`），在集合项中以 `item.lines.<lineId>` 读取。
  Map<String, Object?> _confirmedLines(Object? raw, String path) {
    if (raw == null) return const {};
    final result = <String, Object?>{};
    for (final e in asObject(raw, path, '单节明细').entries) {
      if (e.value is! Rational) {
        throw RuleError('E_INPUT', '单节明细金额必须是数字', path: pointer(path, e.key));
      }
      result['lines.${e.key}'] = e.value;
    }
    return result;
  }

  RecordList _periodEvents(Object? raw, String path, PeriodWindow window) {
    if (raw == null) return const RecordList('events', []);
    final list = asArray(raw, path, 'events');
    final items = <Map<String, Object?>>[];
    for (var i = 0; i < list.length; i++) {
      final ePath = pointer(path, i);
      final map = asObject(list[i], ePath, '业务事件');
      checkKeys(map, eventItemKeys, ePath, '业务事件');
      final date = LocalDate.parse(
          requireString(map, 'date', ePath, '业务事件'), pointer(ePath, 'date'));
      if (!window.contains(date)) continue;
      items.add({
        'id': requireString(map, 'id', ePath, '业务事件'),
        'type': requireString(map, 'type', ePath, '业务事件'),
        'date': date.toString(),
        'studentId': optionalString(map, 'studentId', ePath, '业务事件'),
        'obligationId': optionalString(map, 'obligationId', ePath, '业务事件'),
        'units': optionalNumber(map, 'units', ePath, '业务事件'),
      });
    }
    items.sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
    return RecordList('events', items);
  }

  static const Set<String> eventItemKeys = {
    'id',
    'type',
    'date',
    'studentId',
    'obligationId',
    'units'
  };

  // ------------------------------------------------------------ obligations

  Map<String, Object?> obligations(Object? rawInput) {
    final output = ObligationProcessor(this).run(rawInput);
    return _withHashes(_hash('obligations', rawInput), output);
  }

  /// 只确定期间（不计算金额），供框架判断课次归属。
  Map<String, Object?> periodFor(Object? rawInput) {
    final def = package.periodDefinition;
    if (def == null) {
      throw RuleError('E_NO_STAGE', '规则包没有 periodDefinition',
          path: '/periodDefinition');
    }
    final input = asObject(rawInput, '/input', '期间输入');
    checkKeys(input, const {'key', 'date', 'timezone'}, '/input', '期间输入');
    final window = def.resolve(
        key: optionalString(input, 'key', '/input', '期间输入'),
        date: optionalString(input, 'date', '/input', '期间输入'),
        timezone: requireString(input, 'timezone', '/input', '期间输入'),
        path: '/input');
    return {
      ...window.toJson(),
      if (def.closeDelayDays != null)
        'lockOnOrAfter': window.end.addDays(def.closeDelayDays!).toString(),
    };
  }
}

class _BatchLesson {
  _BatchLesson({
    required this.id,
    required this.path,
    required this.json,
    required this.studentId,
    required this.studentJson,
    required this.key,
    required this.price,
  });

  final String id;
  final String path;
  final Map<String, Object?> json;
  final String studentId;
  final Map<String, Object?>? studentJson;
  final PricingKey key;
  final bool price;
}

class _Base {
  _Base(this.all, this.institutions, this.groups);
  final Rational all;
  final Map<String, Rational> institutions;
  final Map<String, Rational> groups;
}

/// 课次或事件的全序计价键：显式 `pricingKey`，或由 `utc` + `id`（逻辑时钟记 0）组成。
PricingKey pricingKeyOf(Map<String, Object?> json, String path) {
  final raw = json['pricingKey'];
  if (raw != null) {
    final map = asObject(raw, pointer(path, 'pricingKey'), '计价键');
    checkKeys(
        map, const {'utc', 'clock', 'id'}, pointer(path, 'pricingKey'), '计价键');
    final kPath = pointer(path, 'pricingKey');
    return PricingKey(
      UtcInstant.parse(
          requireString(map, 'utc', kPath, '计价键'), pointer(kPath, 'utc')),
      optionalInt(map, 'clock', kPath, '计价键') ?? 0,
      requireString(map, 'id', kPath, '计价键'),
    );
  }
  final utc = json['utc'];
  final id = json['id'];
  if (utc is! String || id is! String) {
    throw RuleError('E_INPUT', '缺少计价键：需要 pricingKey，或同时提供 utc 与 id',
        path: path);
  }
  return PricingKey(UtcInstant.parse(utc, pointer(path, 'utc')), 0, id);
}
