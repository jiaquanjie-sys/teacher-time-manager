import 'coverage_recorder.dart';
import 'errors.dart';
import 'limits.dart';
import 'rational.dart';
import 'values.dart';

/// 一次计算单元的求值状态：可用数据、参数、步数预算和引用链。
class EvalContext {
  EvalContext({
    required this.vars,
    required this.params,
    required this.stepBudget,
    this.coverage,
  });

  /// 扁平数据路径 → 值（例如 `lesson.hours`、`field.student.renewed`）。
  Map<String, Object?> vars;
  final Map<String, Object?> params;
  final int stepBudget;
  final CoverageRecorder? coverage;
  int steps = 0;

  final List<Map<String, Object?>> items = [];
  final List<String> refStack = [];

  /// 首次读取时才计算的数据（鸽子课的参考金额），算出后写入 [vars]。
  final Map<String, Object? Function()> lazyVars = {};

  /// 实际读取过的数据与参数，用于最小输入快照与计算哈希。
  final Map<String, Object?> usedVars = {};
  final Set<String> usedParams = {};

  void step(Expr node) {
    steps++;
    if (steps > stepBudget) {
      throw fail(node, 'E_STEP_BUDGET',
          '计算步数超过上限 $stepBudget（含集合遍历），已中止。请减少集合汇总的嵌套或数据量');
    }
  }

  RuleError fail(Expr node, String code, String message) =>
      RuleError(code, message, path: node.path, via: List.of(refStack));
}

abstract class Expr {
  Expr(this.path, this.op, [this.children = const []])
      : height =
            1 + children.fold<int>(0, (m, c) => c.height > m ? c.height : m);

  /// 原始节点在规则包中的 JSON Pointer。
  final String path;
  final String op;
  final List<Expr> children;
  final int height;

  /// 静态已知的集合类型（`lessons`、`events`、`entries`、`pieces`），非集合为 null。
  String? get collectionKind => null;

  Object? evaluate(EvalContext ctx) {
    ctx.step(this);
    return eval(ctx);
  }

  Object? eval(EvalContext ctx);

  Rational number(EvalContext ctx, String role) {
    final value = evaluate(ctx);
    if (value == null) {
      throw ctx.fail(this, 'E_NULL', '$role是空值，空值不等于 0；请先用 is_empty 判断');
    }
    if (value is! Rational) {
      throw ctx.fail(this, 'E_TYPE', '$role应为数值，实际是${typeNameOf(value)}');
    }
    return value;
  }

  bool boolean(EvalContext ctx, String role) {
    final value = evaluate(ctx);
    if (value == null) {
      throw ctx.fail(this, 'E_NULL', '$role是空值，条件必须是 true 或 false');
    }
    if (value is! bool) {
      throw ctx.fail(this, 'E_TYPE', '$role应为布尔值，实际是${typeNameOf(value)}');
    }
    return value;
  }

  String text(EvalContext ctx, String role) {
    final value = evaluate(ctx);
    if (value == null) throw ctx.fail(this, 'E_NULL', '$role是空值');
    if (value is! String) {
      throw ctx.fail(this, 'E_TYPE', '$role应为文本，实际是${typeNameOf(value)}');
    }
    return value;
  }

  Tiers tiers(EvalContext ctx, String role) {
    final value = evaluate(ctx);
    if (value is! Tiers) {
      throw ctx.fail(this, 'E_TYPE', '$role应为档位表，实际是${typeNameOf(value)}');
    }
    return value;
  }
}

Rational checked(EvalContext ctx, Expr node, Rational value) {
  if (value.abs() >= maxMagnitude ||
      value.denominator.bitLength > maxDenominatorBits) {
    throw ctx.fail(node, 'E_OVERFLOW', '计算结果超出允许范围（绝对值须小于 10 的 15 次方且精度有限）');
  }
  return value;
}

class LiteralExpr extends Expr {
  LiteralExpr(String path, this.value) : super(path, 'literal');
  final Object? value;
  @override
  Object? eval(EvalContext ctx) => value;
}

class VarExpr extends Expr {
  VarExpr(String path, this.name, {required this.isItem, this.kind})
      : super(path, 'var');

  /// 对 `item.` 路径保存去掉前缀后的部分。
  final String name;
  final bool isItem;
  final String? kind;

  @override
  String? get collectionKind => kind;

  @override
  Object? eval(EvalContext ctx) {
    if (isItem) {
      if (ctx.items.isEmpty) {
        throw ctx.fail(this, 'E_SCOPE', 'item.$name 只能在集合汇总的条件或取值中使用');
      }
      return ctx.items.last[name];
    }
    final lazy = ctx.lazyVars.remove(name);
    if (lazy != null) {
      final computed = lazy();
      ctx.vars[name] = computed;
    }
    final value = ctx.vars[name];
    ctx.usedVars[name] = value;
    return value;
  }
}

class ParamExpr extends Expr {
  ParamExpr(String path, this.key) : super(path, 'param');
  final String key;
  @override
  Object? eval(EvalContext ctx) {
    ctx.usedParams.add(key);
    if (!ctx.params.containsKey(key)) {
      throw ctx.fail(this, 'E_PARAM_MISSING', '参数「$key」未填写，也没有默认值');
    }
    return ctx.params[key];
  }
}

class RefExpr extends Expr {
  RefExpr(String path, this.name, this.body) : super(path, 'ref', [body]);
  final String name;
  final Expr body;

  @override
  String? get collectionKind => body.collectionKind;

  @override
  Object? eval(EvalContext ctx) {
    ctx.refStack.add(path);
    try {
      return body.evaluate(ctx);
    } finally {
      ctx.refStack.removeLast();
    }
  }
}

class ArithExpr extends Expr {
  ArithExpr(String path, String op, this.args) : super(path, op, args);
  final List<Expr> args;

  @override
  Object? eval(EvalContext ctx) {
    final first = args[0].number(ctx, '「$op」的第 1 个参数');
    if (op == '-' && args.length == 1) return checked(ctx, this, -first);
    var acc = first;
    for (var i = 1; i < args.length; i++) {
      final v = args[i].number(ctx, '「$op」的第 ${i + 1} 个参数');
      switch (op) {
        case '+':
          acc = acc + v;
        case '-':
          acc = acc - v;
        case '*':
          acc = acc * v;
        case '/':
          if (v.isZero) {
            throw ctx.fail(args[i], 'E_DIV_ZERO', '除数为 0（在「/」运算中），请先判断除数是否为 0');
          }
          acc = acc / v;
        case 'min':
          acc = Rational.min(acc, v);
        case 'max':
          acc = Rational.max(acc, v);
      }
      checked(ctx, this, acc);
    }
    return checked(ctx, this, acc);
  }
}

class RoundMoneyExpr extends Expr {
  RoundMoneyExpr(String path, this.arg) : super(path, 'round_money', [arg]);
  final Expr arg;
  @override
  Object? eval(EvalContext ctx) =>
      arg.number(ctx, 'round_money 的参数').roundHalfAwayFromZero(2);
}

final RegExp _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final RegExp _timePattern = RegExp(r'^\d{2}:\d{2}$');

class CompareExpr extends Expr {
  CompareExpr(String path, String op, this.left, this.right)
      : super(path, op, [left, right]);
  final Expr left;
  final Expr right;

  @override
  Object? eval(EvalContext ctx) {
    final a = left.evaluate(ctx);
    final b = right.evaluate(ctx);
    if (a == null || b == null) {
      throw ctx.fail(a == null ? left : right, 'E_NULL',
          '「$op」比较的${a == null ? '左' : '右'}边是空值；空值不能直接比较，请先用 is_empty 判断');
    }
    if (op == '==' || op == '!=') {
      final sameType = (a is Rational && b is Rational) ||
          (a is String && b is String) ||
          (a is bool && b is bool);
      if (!sameType) {
        throw ctx.fail(
            this, 'E_TYPE', '「$op」两边类型不同：${typeNameOf(a)} 与 ${typeNameOf(b)}');
      }
      final equal = a == b;
      return op == '==' ? equal : !equal;
    }
    int order;
    if (a is Rational && b is Rational) {
      order = a.compareTo(b);
    } else if (a is String &&
        b is String &&
        ((_datePattern.hasMatch(a) && _datePattern.hasMatch(b)) ||
            (_timePattern.hasMatch(a) && _timePattern.hasMatch(b)))) {
      order = a.compareTo(b);
    } else {
      throw ctx.fail(this, 'E_TYPE',
          '「$op」只能比较两个数值、两个日期或两个时间，实际是${typeNameOf(a)}与${typeNameOf(b)}');
    }
    switch (op) {
      case '>':
        return order > 0;
      case '>=':
        return order >= 0;
      case '<':
        return order < 0;
      default:
        return order <= 0;
    }
  }
}

class LogicExpr extends Expr {
  LogicExpr(String path, String op, this.args) : super(path, op, args);
  final List<Expr> args;
  @override
  Object? eval(EvalContext ctx) {
    final isAnd = op == 'and';
    for (var i = 0; i < args.length; i++) {
      final v = args[i].boolean(ctx, '「$op」的第 ${i + 1} 个条件');
      if (isAnd && !v) return false;
      if (!isAnd && v) return true;
    }
    return isAnd;
  }
}

class NotExpr extends Expr {
  NotExpr(String path, this.arg) : super(path, 'not', [arg]);
  final Expr arg;
  @override
  Object? eval(EvalContext ctx) => !arg.boolean(ctx, 'not 的参数');
}

class IsEmptyExpr extends Expr {
  IsEmptyExpr(String path, this.arg) : super(path, 'is_empty', [arg]);
  final Expr arg;
  @override
  Object? eval(EvalContext ctx) {
    final v = arg.evaluate(ctx);
    final empty = v == null ||
        (v is String && v.isEmpty) ||
        (v is RecordList && v.items.isEmpty) ||
        (v is KeyedNumbers && v.entries.isEmpty);
    ctx.coverage?.outcome(path, empty);
    return empty;
  }
}

class IfExpr extends Expr {
  IfExpr(String path, this.conditions, this.values, this.otherwise)
      : super(path, 'if', [...conditions, ...values, otherwise]);
  final List<Expr> conditions;
  final List<Expr> values;
  final Expr otherwise;

  @override
  String? get collectionKind {
    final kinds = {
      ...values.map((v) => v.collectionKind),
      otherwise.collectionKind
    };
    return kinds.length == 1 ? kinds.single : null;
  }

  @override
  Object? eval(EvalContext ctx) {
    for (var i = 0; i < conditions.length; i++) {
      if (conditions[i].boolean(ctx, 'if 的第 ${i + 1} 个条件')) {
        ctx.coverage?.branch(path, i);
        return values[i].evaluate(ctx);
      }
    }
    ctx.coverage?.branch(path, conditions.length);
    return otherwise.evaluate(ctx);
  }
}

class CaseExpr extends Expr {
  CaseExpr(String path, this.subject, this.matches, this.values, this.otherwise)
      : super(path, 'case',
            [subject, ...values, if (otherwise != null) otherwise]);
  final Expr subject;
  final List<Object> matches;
  final List<Expr> values;
  final Expr? otherwise;

  @override
  Object? eval(EvalContext ctx) {
    final v = subject.evaluate(ctx);
    if (v == null) {
      throw ctx.fail(subject, 'E_NULL', 'case 的匹配对象是空值；请先用 is_empty 判断');
    }
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final sameType = (m is String && v is String) ||
          (m is Rational && v is Rational) ||
          (m is bool && v is bool);
      if (sameType && m == v) {
        ctx.coverage?.branch(path, i);
        return values[i].evaluate(ctx);
      }
    }
    final fallback = otherwise;
    if (fallback == null) {
      throw ctx.fail(
          this, 'E_NO_BRANCH', 'case 没有与 ${describeValue(v)} 匹配的分支，也没有默认分支');
    }
    ctx.coverage?.branch(path, matches.length);
    return fallback.evaluate(ctx);
  }
}

class LookupExpr extends Expr {
  LookupExpr(String path, this.table, this.key, this.column)
      : super(path, 'lookup', [key, column]);
  final String table;
  final Expr key;
  final Expr column;

  @override
  Object? eval(EvalContext ctx) {
    ctx.usedParams.add(table);
    if (!ctx.params.containsKey(table)) {
      throw ctx.fail(this, 'E_PARAM_MISSING', '参数「$table」未填写，也没有默认值');
    }
    final value = ctx.params[table];
    if (value is! GradeTable) {
      throw ctx.fail(this, 'E_TYPE', '参数「$table」不是年级表');
    }
    final k = key.text(ctx, 'lookup 的年级代号');
    final col = column.text(ctx, 'lookup 的列名');
    final row = value.rows[k];
    if (row == null) {
      throw ctx.fail(this, 'E_LOOKUP_MISSING', '年级表「$table」中没有年级「$k」');
    }
    final cell = row[col];
    if (cell == null) {
      throw ctx.fail(
          this, 'E_LOOKUP_MISSING', '年级表「$table」中年级「$k」的「$col」列没有填写');
    }
    return cell;
  }
}

class TierPickExpr extends Expr {
  TierPickExpr(String path, this.value, this.tierArg, this.field)
      : super(path, 'tier_pick', [value, tierArg]);
  final Expr value;
  final Expr tierArg;
  final String field;

  @override
  Object? eval(EvalContext ctx) {
    final v = value.number(ctx, 'tier_pick 的数值');
    final tiers = tierArg.tiers(ctx, 'tier_pick 的档位');
    ctx.coverage?.tiers(path, v, tiers);
    for (var i = 0; i < tiers.tiers.length; i++) {
      final tier = tiers.tiers[i];
      final end = tiers.bandEnd(i);
      if (v >= tier.from && (end == null || v < end)) {
        if (!tier.fields.containsKey(field) || tier.fields[field] == null) {
          throw ctx.fail(this, 'E_TIER', '第 ${i + 1} 档缺少「$field」');
        }
        return tier.fields[field];
      }
    }
    throw ctx.fail(
        this, 'E_TIER_NO_MATCH', '数值 ${v.toCanonicalString()} 不在任何档位内');
  }
}

Rational _tierAdd(EvalContext ctx, Expr node, Tier tier) {
  final add = tier.fields['add'];
  if (add is! Rational) {
    throw ctx.fail(node, 'E_TIER', '第 ${tier.index + 1} 档缺少数值「add」');
  }
  return add;
}

class TieredExpr extends Expr {
  TieredExpr(String path, this.value, this.tierArg, this.excessOnly)
      : super(path, 'tiered', [value, tierArg]);
  final Expr value;
  final Expr tierArg;
  final bool excessOnly;

  @override
  Object? eval(EvalContext ctx) {
    final v = value.number(ctx, 'tiered 的数值');
    final tiers = tierArg.tiers(ctx, 'tiered 的档位');
    ctx.coverage?.tiers(path, v, tiers);
    var total = Rational.zero;
    for (final tier in tiers.tiers) {
      final add = _tierAdd(ctx, this, tier);
      if (excessOnly) {
        final top = tier.to == null ? v : Rational.min(v, tier.to!);
        if (top > tier.from) total += (top - tier.from) * add;
      } else if (v >= tier.from && (tier.to == null || v < tier.to!)) {
        total += v * add;
      }
      checked(ctx, this, total);
    }
    return total;
  }
}

class SegmentedExpr extends Expr {
  SegmentedExpr(String path, this.start, this.length, this.base, this.tierArg)
      : super(path, 'segmented', [start, length, base, tierArg]);
  final Expr start;
  final Expr length;
  final Expr base;
  final Expr tierArg;

  @override
  Object? eval(EvalContext ctx) {
    final from = start.number(ctx, 'segmented 的起点');
    final len = length.number(ctx, 'segmented 的长度');
    final rate = base.number(ctx, 'segmented 的基础单价');
    final tiers = tierArg.tiers(ctx, 'segmented 的档位');
    if (len.isNegative) {
      throw ctx.fail(length, 'E_RANGE', 'segmented 的长度不能为负数');
    }
    ctx.coverage?.tiers(path, from, tiers);
    final to = from + len;
    final points = <Rational>{from, to};
    for (final tier in tiers.tiers) {
      for (final p in [tier.from, if (tier.to != null) tier.to!]) {
        if (p > from && p < to) points.add(p);
      }
    }
    final sorted = points.toList()..sort();
    var total = Rational.zero;
    for (var i = 0; i + 1 < sorted.length; i++) {
      final a = sorted[i];
      var unit = rate;
      for (final tier in tiers.tiers) {
        if (a >= tier.from && (tier.to == null || a < tier.to!)) {
          unit += _tierAdd(ctx, this, tier);
        }
      }
      total = checked(ctx, this, total + unit * (sorted[i + 1] - a));
    }
    return total;
  }
}

List<Map<String, Object?>> _records(EvalContext ctx, Expr node, Object? value) {
  if (value is RecordList) return value.items;
  if (value is KeyedNumbers) return value.asRecords().items;
  throw ctx.fail(node, 'E_TYPE', '这里需要集合，实际是${typeNameOf(value)}');
}

abstract class CollectionExpr extends Expr {
  CollectionExpr(super.path, super.op, super.children);

  /// 依次把每一项绑定为 `item` 并执行 [visit]；每项额外消耗 1 步预算。
  void forEachItem(EvalContext ctx, Expr collection, void Function() visit) {
    final items = _records(ctx, collection, collection.evaluate(ctx));
    for (final item in items) {
      ctx.step(this);
      ctx.items.add(item);
      try {
        visit();
      } finally {
        ctx.items.removeLast();
      }
    }
  }
}

class SumExpr extends CollectionExpr {
  SumExpr(String path, this.collection, this.condition, this.value)
      : super(path, 'sum', [collection, condition, value]);
  final Expr collection;
  final Expr condition;
  final Expr value;

  @override
  Object? eval(EvalContext ctx) {
    var total = Rational.zero;
    forEachItem(ctx, collection, () {
      if (condition.boolean(ctx, 'sum 的筛选条件')) {
        total = checked(ctx, this, total + value.number(ctx, 'sum 的取值'));
      }
    });
    return total;
  }
}

class CountExpr extends CollectionExpr {
  CountExpr(String path, this.collection, this.condition)
      : super(path, 'count', [collection, condition]);
  final Expr collection;
  final Expr condition;

  @override
  Object? eval(EvalContext ctx) {
    var count = 0;
    forEachItem(ctx, collection, () {
      if (condition.boolean(ctx, 'count 的筛选条件')) count++;
    });
    return Rational.fromInt(count);
  }
}

class GroupSumExpr extends CollectionExpr {
  GroupSumExpr(
      String path, this.collection, this.key, this.condition, this.value)
      : super(path, 'group_sum', [collection, key, condition, value]);
  final Expr collection;
  final Expr key;
  final Expr condition;
  final Expr value;

  @override
  String? get collectionKind => 'entries';

  @override
  Object? eval(EvalContext ctx) {
    final sums = <String, Rational>{};
    forEachItem(ctx, collection, () {
      if (!condition.boolean(ctx, 'group_sum 的筛选条件')) return;
      final k = key.text(ctx, 'group_sum 的分组键');
      final v = value.number(ctx, 'group_sum 的取值');
      sums[k] = checked(ctx, this, (sums[k] ?? Rational.zero) + v);
    });
    final keys = sums.keys.toList()..sort();
    return KeyedNumbers([for (final k in keys) MapEntry(k, sums[k]!)]);
  }
}

class AllocateExpr extends Expr {
  AllocateExpr(String path, this.groups, this.price, this.bands, this.rate)
      : super(path, 'allocate', [groups, price, bands, rate]);
  final Expr groups;
  final Expr price;
  final Expr bands;
  final Expr rate;

  @override
  String? get collectionKind => 'pieces';

  @override
  Object? eval(EvalContext ctx) {
    final entries = _records(ctx, groups, groups.evaluate(ctx));
    final tiers = bands.tiers(ctx, 'allocate 的区间表');
    final priced = <({String key, Rational quantity, Rational price})>[];
    for (final entry in entries) {
      ctx.step(this);
      final key = entry['key'];
      final quantity = entry['value'];
      if (key is! String || quantity is! Rational) {
        throw ctx.fail(groups, 'E_TYPE', 'allocate 的分组必须是「文本键 → 数值」');
      }
      if (quantity.isNegative) {
        throw ctx.fail(groups, 'E_RANGE', 'allocate 的分组「$key」数量为负数');
      }
      ctx.items.add({'key': key, 'value': quantity});
      try {
        priced.add((
          key: key,
          quantity: quantity,
          price: price.number(ctx, 'allocate 的排序单价'),
        ));
      } finally {
        ctx.items.removeLast();
      }
    }
    priced.sort((a, b) {
      final byPrice = a.price.compareTo(b.price);
      return byPrice != 0 ? byPrice : a.key.compareTo(b.key);
    });
    final coverage = ctx.coverage;
    if (coverage != null) {
      coverage.tiers(path,
          priced.fold(Rational.zero, (sum, g) => sum + g.quantity), tiers);
    }

    final pieces = <Map<String, Object?>>[];
    var cursor = Rational.zero;
    for (final group in priced) {
      if (group.quantity.isZero) continue;
      final segStart = cursor;
      final segEnd = cursor + group.quantity;
      var covered = Rational.zero;
      for (var i = 0; i < tiers.tiers.length; i++) {
        final band = tiers.tiers[i];
        final bandEnd = tiers.bandEnd(i);
        final lo = Rational.max(segStart, band.from);
        final hi = bandEnd == null ? segEnd : Rational.min(segEnd, bandEnd);
        if (hi <= lo) continue;
        ctx.step(this);
        final quantity = hi - lo;
        covered += quantity;
        final piece = <String, Object?>{
          'key': group.key,
          'quantity': quantity,
          'from': lo,
          'to': hi,
          'band.index': Rational.fromInt(i),
          'band.from': band.from,
          'band.to': bandEnd,
          for (final f in band.fields.entries) 'band.${f.key}': f.value,
        };
        ctx.items.add(piece);
        final unit = () {
          try {
            return rate.number(ctx, 'allocate 的区间单价');
          } finally {
            ctx.items.removeLast();
          }
        }();
        piece['rate'] = unit;
        piece['amount'] = checked(ctx, this, quantity * unit);
        pieces.add(piece);
      }
      if (covered != group.quantity) {
        throw ctx.fail(
            bands,
            'E_ALLOCATE_UNCOVERED',
            '分组「${group.key}」从 ${segStart.toCanonicalString()} 到 '
                '${segEnd.toCanonicalString()} 的数量没有被区间表完整覆盖；区间表应从 0 起连续覆盖全部数量');
      }
      cursor = segEnd;
    }
    return RecordList('pieces', pieces);
  }
}

class TiersLiteralExpr extends Expr {
  TiersLiteralExpr(String path, this.value) : super(path, 'tiers');
  final Tiers value;
  @override
  Object? eval(EvalContext ctx) => value;
}
