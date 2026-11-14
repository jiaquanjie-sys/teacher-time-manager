import 'package:flutter/material.dart';

typedef HolidayInfo = ({String kind, String? name});

/// 对照旧 Vue `holidayBadgeLabel`：调休班 / 节日名前两字 / 休。
String? holidayBadgeLabel(String? kind, String? name) {
  if (kind == null || kind.isEmpty) return null;
  if (kind == 'workday') return '班';
  final trimmed = name?.trim() ?? '';
  if (trimmed.isNotEmpty) {
    return trimmed.length >= 2 ? trimmed.substring(0, 2) : trimmed;
  }
  return '休';
}

Color holidayBadgeColor(String? kind, [String? name]) {
  if (kind == 'workday') return const Color(0xFFB45309);
  if ((name ?? '').contains('清明')) return const Color(0xFFEA580C);
  return const Color(0xFFB91C1C);
}

enum HolidayVisualType {
  newYear,
  springFestival,
  qingming,
  laborDay,
  dragonBoat,
  midAutumn,
  nationalDay,
  workday,
  generic,
}

HolidayVisualType holidayVisualType(String? kind, String? name) {
  if (kind == 'workday') return HolidayVisualType.workday;
  final value = name?.trim() ?? '';
  if (value.contains('元旦')) return HolidayVisualType.newYear;
  if (value.contains('春节') || value.contains('除夕')) {
    return HolidayVisualType.springFestival;
  }
  if (value.contains('清明')) return HolidayVisualType.qingming;
  if (value.contains('劳动')) return HolidayVisualType.laborDay;
  if (value.contains('端午')) return HolidayVisualType.dragonBoat;
  if (value.contains('中秋')) return HolidayVisualType.midAutumn;
  if (value.contains('国庆')) return HolidayVisualType.nationalDay;
  return HolidayVisualType.generic;
}

String holidayStickerAsset(HolidayVisualType type) {
  const root = 'assets/holiday_stickers';
  return switch (type) {
    HolidayVisualType.newYear => '$root/new_year.png',
    HolidayVisualType.springFestival => '$root/spring_festival.png',
    HolidayVisualType.qingming => '$root/qingming.png',
    HolidayVisualType.laborDay => '$root/labor_day.png',
    HolidayVisualType.dragonBoat => '$root/dragon_boat.png',
    HolidayVisualType.midAutumn => '$root/mid_autumn.png',
    HolidayVisualType.nationalDay => '$root/national_day.png',
    HolidayVisualType.workday => '$root/workday.png',
    HolidayVisualType.generic => '$root/rest.png',
  };
}

int? yearFromDateKey(String? dateKey) {
  if (dateKey == null || dateKey.length < 4) return null;
  return int.tryParse(dateKey.substring(0, 4));
}

Set<int> yearsFromDateKeys(Iterable<String> dateKeys) {
  return {
    for (final key in dateKeys)
      if (yearFromDateKey(key) case final year?) year,
  };
}

HolidayInfo? holidayAt(Map<String, HolidayInfo> holidays, String dateKey) {
  return holidays[dateKey];
}

Map<String, HolidayInfo> mergeHolidayYears(
  Iterable<int> years,
  Map<String, HolidayInfo> Function(int year) loadYear,
) {
  final merged = <String, HolidayInfo>{};
  for (final year in {...years}) {
    merged.addAll(loadYear(year));
  }
  return merged;
}

class HolidayBadge extends StatelessWidget {
  const HolidayBadge({
    super.key,
    required this.label,
    this.kind,
    this.name,
    this.fontSize = 9,
    this.filled = false,
  });

  final String label;
  final String? kind;
  final String? name;
  final double fontSize;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final color = holidayBadgeColor(kind, name);
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: fontSize,
        height: 1.05,
        fontWeight: FontWeight.w700,
        color: filled ? Colors.white : color,
      ),
    );
    if (!filled) return text;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
        child: text,
      ),
    );
  }
}

class HolidayBackdrop extends StatelessWidget {
  const HolidayBackdrop({
    super.key,
    required this.kind,
    required this.name,
    this.size = 42,
  });

  final String? kind;
  final String? name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final type = holidayVisualType(kind, name);
    return IgnorePointer(
      child: Opacity(
        opacity: 0.58,
        child: SizedBox(
          width: size * 1.28,
          height: size,
          child: Image.asset(
            holidayStickerAsset(type),
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
