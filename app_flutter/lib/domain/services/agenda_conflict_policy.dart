/// 首页「严格冲突」开关：与「隐藏金额」同为进程内状态。
/// 开启后硬冲突不允许强制保存；关闭后保持现有「可确认仍要保存」规则。
class AgendaConflictPolicy {
  AgendaConflictPolicy._();

  static bool strict = false;
}
