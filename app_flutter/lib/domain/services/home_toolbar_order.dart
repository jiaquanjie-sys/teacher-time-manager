/// 首页周/月工具栏可拖动槽位 id（顺序可持久化）。
const kHomeToolbarDefaultOrder = <String>[
  'controls',
  'stats',
  'period',
  'student',
  'nav',
];

/// 解析并补齐未知/缺失 id，保证始终包含全部默认槽位且无重复。
List<String> normalizeHomeToolbarOrder(String? raw) {
  final parsed = <String>[];
  final seen = <String>{};
  final text = raw?.trim() ?? '';
  if (text.isNotEmpty) {
    for (final part in text.split(RegExp(r'[,|]'))) {
      final id = part.trim();
      if (id.isEmpty || seen.contains(id)) continue;
      if (!kHomeToolbarDefaultOrder.contains(id)) continue;
      parsed.add(id);
      seen.add(id);
    }
  }
  for (final id in kHomeToolbarDefaultOrder) {
    if (seen.contains(id)) continue;
    parsed.add(id);
    seen.add(id);
  }
  return parsed;
}

String encodeHomeToolbarOrder(List<String> order) =>
    normalizeHomeToolbarOrder(order.join(',')).join(',');

bool isDefaultHomeToolbarOrder(List<String> order) {
  final normalized = normalizeHomeToolbarOrder(order.join(','));
  if (normalized.length != kHomeToolbarDefaultOrder.length) return false;
  for (var i = 0; i < normalized.length; i++) {
    if (normalized[i] != kHomeToolbarDefaultOrder[i]) return false;
  }
  return true;
}
