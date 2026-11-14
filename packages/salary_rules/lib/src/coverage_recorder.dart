import 'dates.dart';
import 'period_definition.dart';
import 'rational.dart';
import 'values.dart';

/// 运行规则包测试时记录实际走到的分支、条件结果和档位边界，供覆盖检查（第二道把关）使用。
///
/// 只记录，不影响计算结果、步数和哈希。
class CoverageRecorder {
  /// `if` / `case` 节点路径 → 走到过的分支序号。
  final Map<String, Set<int>> branches = {};

  /// `is_empty`、明细 `when`、替代声明 `when`、权益创建 `when` 节点路径 → 出现过的结果。
  final Map<String, Set<bool>> outcomes = {};

  /// 档位节点路径 → 边界值（规范文本）→ 数值相对该边界出现过的关系（below / equal / above）。
  /// 按边界值而不是档序号记录：测试可以用不同参数改变档位。
  final Map<String, Map<String, Set<String>>> tierRelations = {};

  /// 档位节点路径 → 边界值（规范文本）→ 边界值。
  final Map<String, Map<String, Rational>> tierBounds = {};

  final Set<String> sessionBranches = {};
  int periodRuns = 0;
  bool periodBoundaryIncluded = false;
  bool periodBoundaryExcluded = false;
  bool sameInstant = false;

  /// 权益模板 id → 出现过的动作（created、redeemed、partial、expired …）。
  final Map<String, Set<String>> obligationActions = {};

  void branch(String path, int index) => (branches[path] ??= {}).add(index);

  void outcome(String path, bool value) => (outcomes[path] ??= {}).add(value);

  void tiers(String path, Rational value, Tiers tiers) {
    final relations = tierRelations[path] ??= {};
    final bounds = tierBounds[path] ??= {};
    for (final tier in tiers.tiers) {
      for (final bound in [tier.from, if (tier.to != null) tier.to!]) {
        final key = bound.toCanonicalString();
        final c = value.compareTo(bound);
        (relations[key] ??= {})
            .add(c < 0 ? 'below' : (c == 0 ? 'equal' : 'above'));
        bounds[key] = bound;
      }
    }
  }

  void period(PeriodWindow window, List<LocalDate> included, int excluded) {
    periodRuns++;
    final last = window.end.addDays(-1);
    if (included.any((d) => d == window.start || d == last)) {
      periodBoundaryIncluded = true;
    }
    if (excluded > 0) periodBoundaryExcluded = true;
  }

  void obligation(String templateId, String action) =>
      (obligationActions[templateId] ??= {}).add(action);
}
