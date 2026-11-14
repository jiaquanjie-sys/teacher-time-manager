import 'compiler.dart';
import 'errors.dart';
import 'expr.dart';
import 'json_access.dart';
import 'limits.dart';
import 'rational.dart';
import 'values.dart';

const Set<String> lineKinds = {'base', 'adjustment', 'deduction', 'reversal'};
const Set<String> settlementModes = {
  'realtime',
  'lock_on_settle',
  'lock_on_period_end'
};

/// 期间明细与按课计薪的关系：`replace` 是替代被替代单节明细的金额，`add` 在按课计薪之外另加。
const Set<String> lineModes = {'add', 'replace'};

final RegExp lineIdPattern = RegExp(r'^[A-Za-z][A-Za-z0-9_.\-]{0,63}$');

/// 一条明细的声明。`lineId` 是版本内稳定唯一的身份；`line` 只是显示文字。
class LineDecl {
  LineDecl({
    required this.lineId,
    required this.label,
    required this.kind,
    required this.amount,
    required this.path,
    this.when,
    this.reasonText,
    this.reason,
    this.detail,
    this.settlement,
    this.mode,
  });

  /// 期间明细声明的 `mode`；未写时为 null（按 `add` 处理）。
  final String? mode;

  String get effectiveMode => mode ?? 'add';

  final String lineId;
  final String label;
  final String kind;
  final CompiledExpr amount;
  final String path;
  final CompiledExpr? when;
  final String? reasonText;
  final CompiledExpr? reason;
  final CompiledExpr? detail;
  final String? settlement;

  Iterable<CompiledExpr> get expressions => [
        amount,
        if (when != null) when!,
        if (reason != null) reason!,
        if (detail != null) detail!
      ];

  static LineDecl parse(
      Map<String, Object?> map, String path, Compiler compiler,
      {required bool period,
      Set<String> extraKeys = const {},
      bool monthAlias = false}) {
    const what = '明细声明';
    checkKeys(
        map,
        {
          'lineId', 'line', 'amount', 'kind', 'when', 'reason', 'detail', //
          if (period) ...{'settlement', 'mode'},
          ...extraKeys,
        },
        path,
        what);
    final lineId = requireString(map, 'lineId', path, what);
    if (!lineIdPattern.hasMatch(lineId)) {
      throw RuleError(
          'E_SCHEMA', 'lineId「$lineId」只能由字母开头，包含字母、数字、下划线、点或连字符，最长 64 个字符',
          path: pointer(path, 'lineId'));
    }
    final label = requireString(map, 'line', path, what);
    final kind = optionalString(map, 'kind', path, what) ?? 'base';
    if (!lineKinds.contains(kind)) {
      throw RuleError('E_SCHEMA', '明细类型「$kind」不支持；可选：${lineKinds.join('、')}',
          path: pointer(path, 'kind'));
    }
    if (!map.containsKey('amount')) {
      throw RuleError('E_SCHEMA', '明细「$label」缺少 amount', path: path);
    }
    String? settlement;
    String? mode;
    if (period) {
      mode = optionalString(map, 'mode', path, what);
      if (mode != null && !lineModes.contains(mode)) {
        throw RuleError('E_SCHEMA', 'mode 只能是 replace（替代按课计薪）或 add（在按课计薪之外另加）',
            path: pointer(path, 'mode'));
      }
      settlement = requireString(map, 'settlement', path, what);
      if (monthAlias && settlement == 'lock_on_month_end')
        settlement = 'lock_on_period_end';
      if (!settlementModes.contains(settlement)) {
        throw RuleError(
            'E_SCHEMA', '结算方式「$settlement」不支持；可选：${settlementModes.join('、')}',
            path: pointer(path, 'settlement'));
      }
    }
    final rawReason = map['reason'];
    String? reasonText;
    CompiledExpr? reason;
    if (rawReason is String) {
      reasonText = rawReason;
    } else if (rawReason != null) {
      reason = compiler.compile(rawReason, pointer(path, 'reason'));
    }
    if (kind != 'base' && rawReason == null) {
      throw RuleError('E_SCHEMA', '「$kind」类型的明细允许负数，必须写明 reason（原因）',
          path: path);
    }
    return LineDecl(
      lineId: lineId,
      label: label,
      kind: kind,
      amount: compiler.compile(map['amount'], pointer(path, 'amount')),
      path: path,
      when: map.containsKey('when')
          ? compiler.compile(map['when'], pointer(path, 'when'))
          : null,
      reasonText: reasonText,
      reason: reason,
      detail: map.containsKey('detail')
          ? compiler.compile(map['detail'], pointer(path, 'detail'))
          : null,
      settlement: settlement,
      mode: mode,
    );
  }

  void validate(VarScope scope) {
    for (final e in expressions) {
      scope.validate(e.reqs);
    }
  }
}

class LineResult {
  LineResult(this.decl, this.amount, {this.reason, this.detail});

  final LineDecl decl;

  /// 已按「四舍五入、远离零」舍入到分。
  final Rational amount;
  final String? reason;
  final Object? detail;

  Map<String, Object?> toJson() => {
        'lineId': decl.lineId,
        'line': decl.label,
        'kind': decl.kind,
        'amount': amount.toFixed(2),
        'amountFen': amount.toCents().toInt(),
        if (reason != null) 'reason': reason,
        if (decl.settlement != null) 'settlement': decl.settlement,
        if (detail != null) 'detail': valueToJson(detail),
      };
}

/// 计算一条明细；`when` 为 false 时返回 null（不输出这条明细，而不是输出 0）。
LineResult? evaluateLine(LineDecl decl, EvalContext ctx) {
  final when = decl.when;
  if (when != null) {
    final shown = when.expr.boolean(ctx, '明细「${decl.label}」的 when 条件');
    ctx.coverage?.outcome(when.expr.path, shown);
    if (!shown) return null;
  }
  final exact = decl.amount.expr.number(ctx, '明细「${decl.label}」的金额');
  if (exact.isNegative && decl.kind == 'base') {
    throw ctx.fail(
        decl.amount.expr,
        'E_NEGATIVE',
        '明细「${decl.label}」金额为 ${exact.toCanonicalString()}；普通明细不能为负数，'
            '只有 kind 为 adjustment、deduction 或 reversal 的明细允许负数');
  }
  final rounded = exact.roundHalfAwayFromZero(2);
  if (rounded.abs() >= maxLineAmount) {
    throw ctx.fail(decl.amount.expr, 'E_OVERFLOW', '明细「${decl.label}」金额超出允许范围');
  }
  final reason =
      decl.reasonText ?? decl.reason?.expr.text(ctx, '明细「${decl.label}」的原因');
  final detail = decl.detail?.expr.evaluate(ctx);
  return LineResult(decl, rounded, reason: reason, detail: detail);
}

Map<String, Object?> summarizeLines(List<LineResult> lines) {
  var total = Rational.zero;
  for (final l in lines) {
    total += l.amount;
  }
  return {
    'lines': [for (final l in lines) l.toJson()],
    'amounts': {for (final l in lines) l.decl.lineId: l.amount.toFixed(2)},
    'total': total.toFixed(2),
    'totalFen': total.toCents().toInt(),
  };
}
