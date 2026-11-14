import 'errors.dart';
import 'expr.dart';
import 'limits.dart';
import 'params.dart';
import 'rational.dart';

/// 单节课阶段的框架数据（方案 6.1）。
const Set<String> lessonDataVars = {
  'lesson.id', 'lesson.type', 'lesson.noShow', 'lesson.minutes', //
  'lesson.hours', 'lesson.date', 'lesson.weekday', 'lesson.startTime',
  'lesson.timezone', 'lesson.utc', 'lesson.rewardHours', 'lesson.institutionId',
  'grade.key', 'grade.label', 'student.id', 'student.customHourlyRate',
  'trial.kind', 'trial.converted',
};

const Set<String> priorHourVars = {
  'student.priorRegularHours', 'student.priorRegularHoursHere', //
  'student.priorRegularHoursGroup',
};

const Set<String> sessionVars = {
  ...lessonDataVars,
  ...priorHourVars,
  'institution.id'
};

const Set<String> eventVars = {'event.id', 'event.type', 'event.date'};

const Set<String> obligationStateVars = {
  'obligation.id', 'obligation.unit', 'obligation.total', //
  'obligation.remaining', 'obligation.createdDate', 'obligation.triggerCount',
  'obligation.redeemedCount',
};

const Set<String> periodVars = {
  'period.key', 'period.start', 'period.end', 'period.type', //
  'period.timezone', 'period.lessons', 'period.groupLessons', 'period.events',
  'month.key', 'month.lessons', 'institution.id', 'group.id',
};

/// 鸽子课分支可读的参考金额：本课型自己的分支 / 正式课分支在 `lesson.noShow=false` 下的金额。
const String normalAmountVar = 'normalAmount';
const String regularAmountVar = 'regularAmount';
const Set<String> referenceAmountVars = {normalAmountVar, regularAmountVar};

final Set<String> allKnownVars = {
  ...sessionVars, ...eventVars, ...obligationStateVars, ...periodVars, //
  ...referenceAmountVars,
};

const Map<String, String> collectionVars = {
  'period.lessons': 'lessons',
  'month.lessons': 'lessons',
  'period.groupLessons': 'lessons',
  'period.events': 'events',
};

/// 规则语言 1 的积木白名单（方案 5.2）。
const Set<String> ruleOps = {
  'var', 'param', 'field', 'ref', '+', '-', '*', '/', 'min', 'max', //
  'round_money', '==', '!=', '>', '>=', '<', '<=', 'and', 'or', 'not',
  'is_empty', 'if', 'case', 'lookup', 'tier_pick', 'tiered', 'segmented',
  'sum', 'count', 'group_sum', 'allocate',
};

const Set<String> eventItemFields = {
  'id', 'type', 'date', 'studentId', 'obligationId', 'units', //
};

/// 某个阶段允许读取的数据范围。
class VarScope {
  const VarScope(this.label, this.vars,
      {this.fieldOwners = const {}, this.allowReferenceAmounts = false});

  final String label;
  final Set<String> vars;
  final Set<String> fieldOwners;

  /// 只有鸽子课分支可以读 normalAmount / regularAmount；用来计算它们的课型分支
  /// 都不能读，因此不会递归。
  final bool allowReferenceAmounts;

  void validate(Requirements reqs) {
    for (final r in reqs.vars) {
      if (referenceAmountVars.contains(r.name)) {
        if (!allowReferenceAmounts) {
          throw RuleError('E_RECURSION',
              '${r.name} 只能在鸽子课（noShow）分支中使用；$label读取它会形成递归或无意义的引用',
              path: r.path, via: r.via);
        }
        continue;
      }
      if (r.name.startsWith('field.')) {
        final owner = r.name.split('.')[1];
        if (!fieldOwners.contains(owner)) {
          throw RuleError('E_VAR_NOT_AVAILABLE',
              '$label不能读取 $owner 上的自定义字段（可用：${fieldOwners.join('、')}）',
              path: r.path, via: r.via);
        }
        continue;
      }
      if (!vars.contains(r.name)) {
        throw RuleError('E_VAR_NOT_AVAILABLE', '「${r.name}」不能在$label中使用',
            path: r.path, via: r.via);
      }
    }
    for (final r in reqs.freeItems) {
      throw RuleError('E_SCOPE', 'item.${r.name} 只能在集合汇总的条件或取值中使用',
          path: r.path, via: r.via);
    }
  }
}

class Requirement {
  const Requirement(this.name, this.path, this.via);
  final String name;
  final String path;
  final List<String> via;
}

class Requirements {
  final List<Requirement> vars = [];
  final List<Requirement> freeItems = [];
}

class CompiledExpr {
  const CompiledExpr(this.expr, this.reqs);
  final Expr expr;
  final Requirements reqs;
}

class _Definition {
  _Definition(this.expr, this.reqs);
  final Expr expr;
  final Requirements reqs;
}

class _Frame {
  _Frame(this.reqs, this.items, this.via);
  final Requirements reqs;
  final List<String> items;
  final List<String> via;
}

/// 把 JSON 表达式编译成 [Expr]，同时做运算白名单、引用、循环、作用域和上限检查。
class Compiler {
  Compiler({
    required this.params,
    required this.fields,
    required this.definitions,
    required this.limits,
  });

  final Map<String, ParamDecl> params;

  /// 键为 `owner.key`。
  final Map<String, FieldDecl> fields;
  final Map<String, Object?> definitions;
  final EngineLimits limits;

  int nodeCount = 0;

  /// `item.lines.<lineId>` 引用，加载完所有阶段后统一核对 lineId 是否存在。
  final List<Requirement> lineRefs = [];

  final Map<String, _Definition> _compiled = {};
  final List<String> _visiting = [];

  /// 已编译的全部定义（定义名 → 表达式），供覆盖检查与中文回译遍历。
  Map<String, Expr> get compiledDefinitions =>
      {for (final e in _compiled.entries) e.key: e.value.expr};

  /// [itemKind] 不为空时，表达式在该类集合项的作用域内编译（例如替代声明的 `when`）。
  CompiledExpr compile(Object? raw, String path, {String? itemKind}) {
    final reqs = Requirements();
    final expr = _compile(raw, path,
        _Frame(reqs, itemKind == null ? const [] : [itemKind], const []));
    _checkHeight(expr, path);
    return CompiledExpr(expr, reqs);
  }

  /// 编译所有定义，即使没有被引用（保证静态检查覆盖整份规则包）。
  void compileAllDefinitions() {
    for (final name in definitions.keys) {
      _definition(name, pointer('/definitions', name));
    }
  }

  void _checkHeight(Expr expr, String path) {
    if (expr.height > limits.maxDepth) {
      throw RuleError('E_LIMIT_DEPTH',
          '表达式嵌套 ${expr.height} 层（含 ref 展开），超过上限 ${limits.maxDepth} 层',
          path: path);
    }
  }

  void _countNode(String path) {
    nodeCount++;
    if (nodeCount > limits.maxNodes) {
      throw RuleError('E_LIMIT_NODES', '表达式节点超过上限 ${limits.maxNodes} 个',
          path: path);
    }
  }

  _Definition _definition(String name, String sitePath) {
    final done = _compiled[name];
    if (done != null) return done;
    if (!definitions.containsKey(name)) {
      throw RuleError('E_UNKNOWN_REF', 'definitions 中没有「$name」',
          path: sitePath);
    }
    if (_visiting.contains(name)) {
      final chain = [..._visiting.sublist(_visiting.indexOf(name)), name];
      throw RuleError('E_CYCLE', 'definitions 存在循环引用：${chain.join(' → ')}',
          path: sitePath);
    }
    _visiting.add(name);
    try {
      final path = pointer('/definitions', name);
      final reqs = Requirements();
      final expr =
          _compile(definitions[name], path, _Frame(reqs, const [], const []));
      _checkHeight(expr, path);
      return _compiled[name] = _Definition(expr, reqs);
    } finally {
      _visiting.removeLast();
    }
  }

  RuleError _err(String code, String message, String path) =>
      RuleError(code, message, path: path);

  Expr _compile(Object? raw, String path, _Frame f) {
    _countNode(path);
    if (raw is Rational || raw is String || raw is bool) {
      return LiteralExpr(path, raw);
    }
    if (raw == null) {
      throw _err('E_SYNTAX', '表达式中不能直接写 null；空值只能来自框架数据，并用 is_empty 判断', path);
    }
    if (raw is List) {
      throw _err('E_SYNTAX', '数组不能单独作为表达式，只能作为运算的参数列表或档位表', path);
    }
    final map = raw as Map<String, Object?>;
    if (map.length != 1) {
      throw _err('E_SYNTAX', '每个运算对象必须恰好有一个键（运算名），实际有 ${map.length} 个', path);
    }
    final op = map.keys.single;
    final opPath = pointer(path, op);
    if (!ruleOps.contains(op)) {
      throw _err('E_UNKNOWN_OP', '不支持的运算「$op」；只能使用规则语言白名单中的积木', opPath);
    }
    final rawArgs = map[op];
    final args = rawArgs is List<Object?> ? rawArgs : <Object?>[rawArgs];
    String argPath(int i) => rawArgs is List ? pointer(opPath, i) : opPath;
    Expr sub(int i, [_Frame? frame]) =>
        _compile(args[i], argPath(i), frame ?? f);

    void arity(bool ok, String expected) {
      if (!ok) {
        throw _err(
            'E_ARITY', '「$op」需要$expected，实际有 ${args.length} 个参数', opPath);
      }
    }

    switch (op) {
      case 'var':
        arity(args.length == 1 && args[0] is String, '1 个文本参数（数据路径）');
        return _var(args[0] as String, path, f);
      case 'param':
        arity(args.length == 1 && args[0] is String, '1 个文本参数（参数键）');
        final key = args[0] as String;
        if (!params.containsKey(key)) {
          throw _err('E_UNKNOWN_PARAM', '规则包没有声明参数「$key」', path);
        }
        return ParamExpr(path, key);
      case 'field':
        arity(args.length == 1 && args[0] is String, '1 个文本参数（字段路径）');
        return _field(args[0] as String, path, f);
      case 'ref':
        arity(args.length == 1 && args[0] is String, '1 个文本参数（定义名）');
        return _ref(args[0] as String, path, f);
      case '+':
      case '*':
        arity(args.length >= 2, '至少 2 个参数');
        return ArithExpr(
            path, op, [for (var i = 0; i < args.length; i++) sub(i)]);
      case '-':
        arity(args.length == 1 || args.length == 2, '1 个（取负）或 2 个参数');
        return ArithExpr(
            path, op, [for (var i = 0; i < args.length; i++) sub(i)]);
      case '/':
        arity(args.length == 2, '2 个参数');
        return ArithExpr(path, op, [sub(0), sub(1)]);
      case 'min':
      case 'max':
        arity(args.isNotEmpty, '至少 1 个参数');
        return ArithExpr(
            path, op, [for (var i = 0; i < args.length; i++) sub(i)]);
      case 'round_money':
        arity(args.length == 1, '1 个参数');
        return RoundMoneyExpr(path, sub(0));
      case '==':
      case '!=':
      case '>':
      case '>=':
      case '<':
      case '<=':
        arity(args.length == 2, '2 个参数');
        return CompareExpr(path, op, sub(0), sub(1));
      case 'and':
      case 'or':
        arity(args.length >= 2, '至少 2 个参数');
        return LogicExpr(
            path, op, [for (var i = 0; i < args.length; i++) sub(i)]);
      case 'not':
        arity(args.length == 1, '1 个参数');
        return NotExpr(path, sub(0));
      case 'is_empty':
        arity(args.length == 1, '1 个参数');
        return IsEmptyExpr(path, sub(0));
      case 'if':
        arity(
            args.length >= 3 && args.length.isOdd, '奇数个参数（条件、结果……、否则），至少 3 个');
        final conditions = <Expr>[];
        final values = <Expr>[];
        for (var i = 0; i + 1 < args.length; i += 2) {
          conditions.add(sub(i));
          values.add(sub(i + 1));
        }
        return IfExpr(path, conditions, values, sub(args.length - 1));
      case 'case':
        arity(args.length >= 3, '匹配对象加至少一组「匹配值, 结果」');
        return _case(args, path, argPath, f);
      case 'lookup':
        arity(args.length == 3, '3 个参数（年级表参数名、年级代号、列名）');
        return _lookup(args, path, argPath, f);
      case 'tier_pick':
        arity(args.length == 2 || args.length == 3, '2 或 3 个参数（数值、档位、取值字段）');
        var field = 'value';
        if (args.length == 3) {
          if (args[2] is! String) {
            throw _err(
                'E_SYNTAX', 'tier_pick 的第 3 个参数必须是文本（档位中的字段名）', argPath(2));
          }
          field = args[2] as String;
        }
        return TierPickExpr(
            path, sub(0), _tiers(args[1], argPath(1), f), field);
      case 'tiered':
        arity(args.length == 3, '3 个参数（数值、档位、方式）');
        final mode = args[2];
        if (mode != 'excess_only' && mode != 'all') {
          throw _err('E_SYNTAX', 'tiered 的方式只能是 excess_only（仅超出部分）或 all（全部数量）',
              argPath(2));
        }
        return TieredExpr(path, sub(0), _tiers(args[1], argPath(1), f),
            mode == 'excess_only');
      case 'segmented':
        arity(args.length == 4, '4 个参数（起点、长度、基础单价、档位）');
        return SegmentedExpr(
            path, sub(0), sub(1), sub(2), _tiers(args[3], argPath(3), f));
      case 'sum':
        arity(args.length == 3, '3 个参数（集合、条件、取值）');
        final collection = sub(0);
        final inner = _itemFrame(f, collection, op, argPath(0));
        return SumExpr(path, collection, sub(1, inner), sub(2, inner));
      case 'count':
        arity(args.length == 2, '2 个参数（集合、条件）');
        final collection = sub(0);
        final inner = _itemFrame(f, collection, op, argPath(0));
        return CountExpr(path, collection, sub(1, inner));
      case 'group_sum':
        arity(args.length == 4, '4 个参数（集合、分组键、条件、取值）');
        final collection = sub(0);
        final inner = _itemFrame(f, collection, op, argPath(0));
        return GroupSumExpr(
            path, collection, sub(1, inner), sub(2, inner), sub(3, inner));
      case 'allocate':
        arity(args.length == 4, '4 个参数（各组数量、排序单价、区间表、区间单价）');
        final groups = sub(0);
        if (groups.collectionKind != 'entries') {
          throw _err(
              'E_TYPE', 'allocate 的第 1 个参数必须是 group_sum 的结果', argPath(0));
        }
        final price = sub(1, _Frame(f.reqs, [...f.items, 'groups'], f.via));
        final bands = _tiers(args[2], argPath(2), f);
        final rate = sub(3, _Frame(f.reqs, [...f.items, 'pieceRate'], f.via));
        return AllocateExpr(path, groups, price, bands, rate);
    }
    throw _err('E_UNKNOWN_OP', '不支持的运算「$op」；只能使用规则语言白名单中的积木', opPath);
  }

  _Frame _itemFrame(_Frame f, Expr collection, String op, String path) {
    final kind = collection.collectionKind;
    if (kind == null) {
      throw _err(
          'E_TYPE',
          '$op 的第 1 个参数必须是集合（period.lessons、period.groupLessons、period.events、group_sum 或 allocate 的结果）',
          path);
    }
    return _Frame(f.reqs, [...f.items, kind], f.via);
  }

  Expr _var(String name, String path, _Frame f) {
    if (name.startsWith('item.')) {
      final suffix = name.substring(5);
      _useItem(suffix, path, f);
      return VarExpr(path, suffix, isItem: true);
    }
    if (!allKnownVars.contains(name)) {
      throw _err('E_UNKNOWN_VAR', '没有名为「$name」的框架数据；请查看官方数据清单', path);
    }
    f.reqs.vars.add(Requirement(name, path, f.via));
    return VarExpr(path, name, isItem: false, kind: collectionVars[name]);
  }

  Expr _field(String name, String path, _Frame f) {
    final isItem = name.startsWith('item.');
    final rest = isItem ? name.substring(5) : name;
    final dot = rest.indexOf('.');
    final owner = dot < 0 ? rest : rest.substring(0, dot);
    final key = dot < 0 ? '' : rest.substring(dot + 1);
    if (!FieldDecl.owners.contains(owner) || key.isEmpty) {
      throw _err(
          'E_UNKNOWN_FIELD',
          '字段路径「$name」应写成 <owner>.<字段key>，owner 为 student、lesson、institution 或 period',
          path);
    }
    if (!fields.containsKey('$owner.$key')) {
      throw _err(
          'E_UNKNOWN_FIELD', '规则包没有在 customFields 中声明 $owner 字段「$key」', path);
    }
    final varName = 'field.$owner.$key';
    if (isItem) {
      _useItem(varName, path, f);
      return VarExpr(path, varName, isItem: true);
    }
    f.reqs.vars.add(Requirement(varName, path, f.via));
    return VarExpr(path, varName, isItem: false);
  }

  void _useItem(String suffix, String path, _Frame f) {
    if (f.items.isEmpty) {
      f.reqs.freeItems.add(Requirement(suffix, path, f.via));
      return;
    }
    _checkItem(f.items.last, suffix, path, f.via);
  }

  void _checkItem(String kind, String suffix, String path, List<String> via) {
    RuleError bad(String allowed) =>
        RuleError('E_UNKNOWN_VAR', '集合项没有字段「item.$suffix」；此处可用：$allowed',
            path: path, via: via);
    switch (kind) {
      case 'lessons':
        if (lessonDataVars.contains(suffix)) return;
        if (suffix.startsWith('lines.') && suffix.length > 6) {
          lineRefs.add(Requirement(suffix.substring(6), path, via));
          return;
        }
        if (suffix.startsWith('field.student.') ||
            suffix.startsWith('field.lesson.')) {
          return;
        }
        throw bad(
            '${lessonDataVars.map((v) => 'item.$v').join('、')}、item.lines.<lineId>');
      case 'events':
        if (eventItemFields.contains(suffix)) return;
        throw bad(eventItemFields.map((v) => 'item.$v').join('、'));
      case 'entries':
      case 'groups':
        if (suffix == 'key' || suffix == 'value') return;
        throw bad('item.key、item.value');
      case 'pieces':
      case 'pieceRate':
        const base = {'key', 'quantity', 'from', 'to'};
        if (base.contains(suffix) || suffix.startsWith('band.')) return;
        if (kind == 'pieces' && (suffix == 'rate' || suffix == 'amount'))
          return;
        throw bad(kind == 'pieces'
            ? 'item.key、item.quantity、item.from、item.to、item.rate、item.amount、item.band.*'
            : 'item.key、item.quantity、item.from、item.to、item.band.*');
    }
  }

  Expr _ref(String name, String path, _Frame f) {
    final def = _definition(name, path);
    final via = [...f.via, path];
    for (final r in def.reqs.vars) {
      f.reqs.vars.add(Requirement(r.name, r.path, [...via, ...r.via]));
    }
    for (final r in def.reqs.freeItems) {
      if (f.items.isEmpty) {
        f.reqs.freeItems.add(Requirement(r.name, r.path, [...via, ...r.via]));
      } else {
        _checkItem(f.items.last, r.name, r.path, [...via, ...r.via]);
      }
    }
    return RefExpr(path, name, def.expr);
  }

  Expr _case(
      List<Object?> args, String path, String Function(int) argPath, _Frame f) {
    final subject = _compile(args[0], argPath(0), f);
    final rest = args.length - 1;
    final hasDefault = rest.isOdd;
    final pairs = rest ~/ 2;
    final matches = <Object>[];
    final values = <Expr>[];
    for (var i = 0; i < pairs; i++) {
      final m = args[1 + i * 2];
      if (m is! String && m is! Rational && m is! bool) {
        throw _err('E_SYNTAX', 'case 的匹配值必须是文本、数字或布尔字面量', argPath(1 + i * 2));
      }
      final duplicate = matches.any((x) =>
          ((x is String && m is String) ||
              (x is Rational && m is Rational) ||
              (x is bool && m is bool)) &&
          x == m);
      if (duplicate) {
        throw _err('E_SYNTAX', 'case 的匹配值重复', argPath(1 + i * 2));
      }
      _countNode(argPath(1 + i * 2));
      matches.add(m!);
      values.add(_compile(args[2 + i * 2], argPath(2 + i * 2), f));
    }
    final otherwise = hasDefault
        ? _compile(args[args.length - 1], argPath(args.length - 1), f)
        : null;
    return CaseExpr(path, subject, matches, values, otherwise);
  }

  Expr _lookup(
      List<Object?> args, String path, String Function(int) argPath, _Frame f) {
    final table = args[0];
    if (table is! String) {
      throw _err('E_SYNTAX', 'lookup 的第 1 个参数必须是年级表参数名（文本）', argPath(0));
    }
    final decl = params[table];
    if (decl == null) {
      throw _err('E_UNKNOWN_PARAM', '规则包没有声明参数「$table」', argPath(0));
    }
    if (decl.type != 'grade_columns') {
      throw _err(
          'E_TYPE', '参数「$table」不是 grade_columns 年级表，不能用于 lookup', argPath(0));
    }
    _countNode(argPath(0));
    final column = args[2];
    if (column is String && !decl.columns.containsKey(column)) {
      throw _err(
          'E_UNKNOWN_COLUMN',
          '年级表「$table」没有列「$column」；已声明：${decl.columns.keys.join('、')}',
          argPath(2));
    }
    return LookupExpr(path, table, _compile(args[1], argPath(1), f),
        _compile(column, argPath(2), f));
  }

  Expr _tiers(Object? raw, String path, _Frame f) {
    if (raw is List) {
      _countNode(path);
      return TiersLiteralExpr(path, parseTiers(raw, path, limits));
    }
    final expr = _compile(raw, path, f);
    if (expr is ParamExpr && params[expr.key]!.type != 'tiers') {
      throw _err('E_TYPE', '参数「${expr.key}」不是档位表（tiers）', path);
    }
    return expr;
  }
}
