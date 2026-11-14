import 'compiler.dart';
import 'coverage_recorder.dart';
import 'errors.dart';
import 'expr.dart';
import 'lines.dart';
import 'package.dart';
import 'rational.dart';
import 'values.dart';

/// 一项覆盖要求及其满足情况。
class CoverageItem {
  CoverageItem(this.kind, this.path, this.description, this.missing);

  final String kind;
  final String path;
  final String description;
  final List<String> missing;

  bool get covered => missing.isEmpty;

  RuleError toError() => RuleError(
      'E_COVERAGE',
      '测试覆盖不足：$description，缺少以下情况的测试样例：${missing.join('、')}。'
          '请在 tests 中补充能走到这些情况的测试（写明 expect 预期金额）',
      path: path);

  Map<String, Object?> toJson() => {
        'kind': kind,
        'path': path,
        'description': description,
        'covered': covered,
        'missing': missing,
      };
}

const Map<String, String> _relationLabels = {
  'below': '低于',
  'equal': '恰好等于',
  'above': '高于',
};

/// 根据规则包结构列出覆盖要求，再与测试运行时的记录 [hits] 对照（第二道把关）。
///
/// 要求：每个 `if` / `case` 的每个分支；每个 `is_empty` 的为空与不为空；明细、替代声明、
/// 权益创建条件 `when` 的成立与不成立；每个档位边界的低于、等于、高于（边界不大于 0，
/// 或连续区间语义的第一档下界，不要求「低于」）；每个单节课分支；期间阶段及其边界；
/// 每个延迟权益的创建、兑现、部分兑现（分多期时）、到期（声明了期限时）；读取学生累计
/// 课时的规则包还要有同一时刻多节课的批量测试。
List<CoverageItem> coverageItems(RulePackage package, CoverageRecorder hits) {
  final items = <CoverageItem>[];
  final seen = <String>{};

  void outcomeItem(String kind, String path, String description,
      String trueLabel, String falseLabel) {
    final got = hits.outcomes[path] ?? const <bool>{};
    items.add(CoverageItem(kind, path, description, [
      if (!got.contains(true)) trueLabel,
      if (!got.contains(false)) falseLabel,
    ]));
  }

  void walk(Expr e) {
    if (!seen.add('${e.op}@${e.path}')) return;
    switch (e) {
      case IfExpr():
        final got = hits.branches[e.path] ?? const <int>{};
        items.add(CoverageItem('branch', e.path, '条件分支（if）', [
          for (var i = 0; i <= e.conditions.length; i++)
            if (!got.contains(i))
              i < e.conditions.length ? '第 ${i + 1} 个条件成立' : '所有条件都不成立（否则分支）',
        ]));
      case CaseExpr():
        final got = hits.branches[e.path] ?? const <int>{};
        items.add(CoverageItem('case', e.path, '按值匹配（case）', [
          for (var i = 0; i < e.matches.length; i++)
            if (!got.contains(i)) '匹配 ${_literal(e.matches[i])}',
          if (e.otherwise != null && !got.contains(e.matches.length))
            '默认分支（都不匹配）',
        ]));
      case IsEmptyExpr():
        outcomeItem('empty', e.path, '空值判断（is_empty）', '值为空', '值不为空');
      case TieredExpr() || TierPickExpr() || SegmentedExpr() || AllocateExpr():
        items.add(_tierItem(e, package, hits));
      default:
        break;
    }
    if (e is RefExpr) return;
    for (final c in e.children) {
      walk(c);
    }
  }

  void walkLine(LineDecl line) {
    for (final e in line.expressions) {
      walk(e.expr);
    }
    final when = line.when;
    if (when != null) {
      outcomeItem('when', when.expr.path, '明细「${line.label}」的输出条件（when）',
          '条件成立（输出该明细）', '条件不成立（不输出该明细）');
    }
  }

  final names = package.definitions.keys.toList()..sort();
  for (final name in names) {
    walk(package.definitions[name]!);
  }
  for (final branch in sessionBranchLabels.keys) {
    final b = package.sessionBranches[branch];
    if (b == null) continue;
    items.add(CoverageItem(
        'stage',
        pointer('/session', branch),
        '单节课${sessionBranchLabels[branch]}',
        [if (!hits.sessionBranches.contains(branch)) '至少一条走到该分支的测试']));
    for (final line in b.lines) {
      walkLine(line);
    }
  }
  for (final t in package.obligations) {
    for (final e in [t.when, t.value, t.triggerWhen, t.cancelWhen]) {
      if (e != null) walk(e.expr);
    }
    final when = t.when;
    if (when != null) {
      outcomeItem('when', when.expr.path, '权益「${t.id}」的创建条件（when）',
          '条件成立（创建权益）', '条件不成立（不创建）');
    }
    final got = hits.obligationActions[t.id] ?? const <String>{};
    items.add(CoverageItem('obligation', t.path, '延迟权益「${t.id}」', [
      if (!got.contains('created')) '创建权益',
      if (!got.contains('redeemed')) '兑现权益',
      if (t.installments > 1 && !got.contains('partial'))
        '部分兑现（分 ${t.installments} 期中的中途一期）',
      if (t.expiryDays != null && !got.contains('expired'))
        '到期作废（${t.expiryDays} 天后仍有剩余）',
    ]));
  }
  final period = package.period;
  if (period != null) {
    final path = package.value.containsKey('monthly') ? '/monthly' : '/period';
    items.add(CoverageItem('period', path, '期间阶段', [
      if (hits.periodRuns == 0) '至少一条期间（period 或 month）测试',
      if (!hits.periodBoundaryIncluded) '课次恰好落在期间第一天或最后一天（应计入）',
      if (!hits.periodBoundaryExcluded) '课次落在期间之外（应被排除）',
    ]));
    for (final rule in period.replaces) {
      walk(rule.when.expr);
      outcomeItem('when', rule.when.expr.path, '替代按课计薪的条件（when）',
          '条件成立（该课被期间金额替代）', '条件不成立（该课仍按课计薪）');
    }
    for (final line in period.lines) {
      walkLine(line);
    }
  }
  if (_readsPriorHours(package)) {
    items.add(CoverageItem(
        'sameInstant',
        '/tests',
        '规则读取学生累计课时（student.priorRegularHours…），同一时刻的多节课也要依次累计（D30）',
        [if (!hits.sameInstant) '一条 sessions 批量测试，其中同一学生有两节课的 UTC 开始时间完全相同']));
  }
  return items;
}

/// 要求的边界取规则包自己的档位（字面量或参数默认值）；参数没有默认值时，
/// 取测试实际用到的全部边界。
CoverageItem _tierItem(Expr e, RulePackage package, CoverageRecorder hits) {
  final (label, tierArg) = switch (e) {
    TieredExpr() => ('累进档位（tiered）', e.tierArg),
    TierPickExpr() => ('分档取值（tier_pick）', e.tierArg),
    SegmentedExpr() => ('分段计价（segmented，按区间起点）', e.tierArg),
    AllocateExpr() => ('课时分配（allocate，按各组总数量）', e.bands),
    _ => ('档位', e),
  };
  final continuous = e is TierPickExpr || e is AllocateExpr;
  final relations = hits.tierRelations[e.path];
  if (relations == null) {
    return CoverageItem('tier', e.path, label, ['至少一条执行到该档位计算的测试']);
  }
  Tiers? reference;
  if (tierArg is TiersLiteralExpr) reference = tierArg.value;
  if (tierArg is ParamExpr) {
    final v = package.parameters[tierArg.key]?.defaultValue;
    if (v is Tiers) reference = v;
  }
  final bounds = <({Rational value, bool firstFrom})>[];
  if (reference != null) {
    for (final t in reference.tiers) {
      bounds.add((value: t.from, firstFrom: t.index == 0));
      if (t.to != null) bounds.add((value: t.to!, firstFrom: false));
    }
  } else {
    final seen = hits.tierBounds[e.path]!.values.toList()..sort();
    for (var i = 0; i < seen.length; i++) {
      bounds.add((value: seen[i], firstFrom: i == 0));
    }
  }
  final missing = <String>[];
  final done = <String>{};
  for (final b in bounds) {
    final key = b.value.toCanonicalString();
    if (!done.add(key)) continue;
    final got = relations[key] ?? const <String>{};
    final skipBelow = b.value <= Rational.zero || (continuous && b.firstFrom);
    for (final r in const ['below', 'equal', 'above']) {
      if (r == 'below' && skipBelow) continue;
      if (!got.contains(r)) missing.add('数值${_relationLabels[r]}边界 $key');
    }
  }
  return CoverageItem('tier', e.path, label, missing);
}

bool _readsPriorHours(RulePackage package) {
  bool reads(Expr e) =>
      (e is VarExpr && !e.isItem && priorHourVars.contains(e.name)) ||
      e.children.any(reads);
  for (final b in package.sessionBranches.values) {
    for (final l in b.lines) {
      if (l.expressions.any((c) => reads(c.expr))) return true;
    }
  }
  return false;
}

String _literal(Object value) => value is String
    ? '「$value」'
    : (value is Rational ? value.toCanonicalString() : '$value');
