import 'tutoring.dart';


class MonthSalarySummary {
  const MonthSalarySummary({
    required this.yearMonth,
    required this.completedHours,
    required this.sessionCount,
    required this.earnedSalary,
    required this.projectedSalary,
    required this.overtimeBonus,
    required this.records,
    this.rulesStatus = const {},
    this.rewards = const [],
    this.taskSalaries = const [],
    this.coverageNotices = const [],
    this.storedDetails = const [],
  });

  final String yearMonth;
  final double completedHours;
  final int sessionCount;
  final double earnedSalary;
  final double projectedSalary;
  final double overtimeBonus;
  final List<({SalaryRecord record, TutoringSession session, String className})>
      records;

  /// 按规则计薪的课次：课次 ID → 确认状态（例如「待同步确认」）。
  final Map<String, RulesSessionSalary> rulesStatus;

  /// 本月课次触发的延迟权益兑现（例如转化奖励课），金额已计入 [earnedSalary]；
  /// 规则包声明 per_lesson 的可以像单节课一样单独标记结算。
  final List<({RulesRedemptionSalary salary, TutoringSession session, String className})> rewards;

  /// 计划日期落在本月、金额大于 0 的任务。已完成的计入 [earnedSalary]，未完成只计入预计。
  final List<({String id, String title, double amount, bool earned})> taskSalaries;

  /// 查询范围盖不住的期间总额，或不能分到单个机构的共同总额。不计入 [earnedSalary]。
  final List<String> coverageNotices;

  /// Persisted history rows only; no reconstructed rule explanation.
  final List<Map<String, Object?>> storedDetails;
}

/// 规则模式下一节课的金额与确认状态。
class RulesSessionSalary {
  const RulesSessionSalary({
    required this.sessionId,
    required this.status,
    this.previewFen,
    this.confirmedFen,
    this.settled = false,
  });

  final String sessionId;

  /// provisional（待同步确认）/ confirmed（已确认）/ settled（已结算）/ adjustment（需确认调整）/
  /// replaced（已由期间计算替代）/ blocked（规则版本不可用）/ frozen（生效日前，按旧算法冻结）。
  final String status;
  final int? previewFen;
  final int? confirmedFen;
  final bool settled;

  /// 显示金额：课表保留原始单节金额；期间替代不把课次显示成零。
  int? get displayFen =>
      status == 'replaced' ? previewFen : (confirmedFen ?? previewFen);

  String get label => switch (status) {
        'confirmed' => '已确认',
        'settled' => '已结算',
        'adjustment' => '需确认调整',
        'replaced' => '已由期间计算替代',
        'blocked' => '规则版本不可用',
        'frozen' => '生效日前（旧算法）',
        _ => '待同步确认',
      };
}

/// 一笔延迟权益兑现（例如转化奖励课）的金额与结算状态。
class RulesRedemptionSalary {
  const RulesRedemptionSalary({
    required this.sourceId,
    required this.sessionId,
    required this.settlement,
    required this.status,
    this.title = '奖励兑现',
    this.previewFen,
    this.confirmedFen,
    this.settled = false,
    this.locked = false,
  });

  /// 明细显示名（例如「转化奖励课」）。
  final String title;

  /// `<权益ID>@<触发事件ID>`，即账本中的来源 ID。
  final String sourceId;

  /// 触发兑现的课次；没有（立即兑现）时为 null。
  final String? sessionId;

  /// 规则包声明的结算方式：per_lesson（可单独结算）或 with_period（随期间锁定）。
  final String settlement;

  /// provisional / confirmed / settled / adjustment / kept（部分回退时保留的原账），含义同 [RulesSessionSalary]。
  final String status;
  final int? previewFen;
  final int? confirmedFen;
  final bool settled;

  /// 所在期间已锁定或已结算：原账不可变（D29）。
  final bool locked;

  int? get displayFen => confirmedFen ?? previewFen;

  /// 可以像单节课一样单独标记结算：规则包声明 per_lesson、服务器已确认、尚未结算或锁定。
  bool get settleable => settlement == 'per_lesson' && status == 'confirmed' && !settled && !locked;

  String get label => switch (status) {
        'confirmed' => locked ? '已随期间锁定' : (settlement == 'per_lesson' ? '已确认' : '已确认（随期间结算）'),
        'settled' => '已结算',
        'adjustment' => '需确认调整',
        'kept' => '部分回退保留（已结算原账）',
        _ => '待同步确认',
      };
}

