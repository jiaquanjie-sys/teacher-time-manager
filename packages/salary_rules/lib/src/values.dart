import 'rational.dart';

/// 一档：`from` 含本值，`to` 不含本值；`to` 为空时含义由使用它的积木决定。
class Tier {
  const Tier(this.index, this.from, this.to, this.fields);

  final int index;
  final Rational from;
  final Rational? to;
  final Map<String, Object?> fields;
}

class Tiers {
  const Tiers(this.tiers);

  final List<Tier> tiers;

  /// 连续区间语义（`tier_pick`、`allocate`）：未写 `to` 的档截止到下一档的
  /// `from`，最后一档未写 `to` 时无上界。
  Rational? bandEnd(int i) =>
      tiers[i].to ?? (i + 1 < tiers.length ? tiers[i + 1].from : null);
}

/// `grade_columns` 参数：年级代号 → 列 → 值。
class GradeTable {
  const GradeTable(this.paramKey, this.rows);

  final String paramKey;
  final Map<String, Map<String, Object?>> rows;
}

/// 框架提供或积木产生的记录集合；每项是「扁平路径 → 值」的映射。
class RecordList {
  const RecordList(this.kind, this.items);

  final String kind;
  final List<Map<String, Object?>> items;
}

/// `group_sum` 的结果：按键排序的「键 → 数值」。
class KeyedNumbers {
  const KeyedNumbers(this.entries);

  final List<MapEntry<String, Rational>> entries;

  RecordList asRecords() => RecordList('entries', [
        for (final e in entries) {'key': e.key, 'value': e.value},
      ]);
}

String typeNameOf(Object? value) {
  if (value == null) return '空值';
  if (value is bool) return '布尔值';
  if (value is String) return '文本';
  if (value is Rational) return '数值';
  if (value is Tiers) return '档位表';
  if (value is GradeTable) return '年级表';
  if (value is RecordList) return '集合';
  if (value is KeyedNumbers) return '分组结果';
  return '未知类型';
}

String describeValue(Object? value) {
  if (value == null) return '空值';
  if (value is String) return '「$value」';
  if (value is Rational) return value.toCanonicalString();
  if (value is bool) return value ? 'true' : 'false';
  return typeNameOf(value);
}

/// 把运行时值转成可写入 JSON 的结构（明细的 `detail` 与输入摘要使用）。
Object? valueToJson(Object? value) {
  if (value == null || value is bool || value is String || value is Rational) {
    return value;
  }
  if (value is Tiers) {
    return [
      for (final t in value.tiers)
        {'from': t.from, if (t.to != null) 'to': t.to, ...t.fields},
    ];
  }
  if (value is GradeTable) {
    return {for (final e in value.rows.entries) e.key: e.value};
  }
  if (value is RecordList) {
    return [
      for (final item in value.items)
        {for (final e in item.entries) e.key: valueToJson(e.value)},
    ];
  }
  if (value is KeyedNumbers) {
    return {for (final e in value.entries) e.key: e.value};
  }
  return value.toString();
}
