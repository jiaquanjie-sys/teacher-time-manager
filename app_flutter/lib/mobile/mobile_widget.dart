import 'mobile_calendar.dart';
import 'mobile_event.dart';

class WidgetConfig {
  const WidgetConfig({
    required this.id,
    this.mode = 'day',
    this.follow = true,
    this.fixedStart = '',
    this.fixedEnd = '',
    this.startMinute = 8 * 60,
    this.endMinute = 22 * 60,
    this.filter = 'all',
    this.showPay = false,
  });

  final int id;
  final String mode;
  final bool follow;
  final String fixedStart, fixedEnd;
  final int startMinute, endMinute;
  final String filter;
  final bool showPay;

  bool get week => mode == 'week';

  WidgetConfig copyWith(
          {String? mode,
          bool? follow,
          String? fixedStart,
          String? fixedEnd,
          int? startMinute,
          int? endMinute,
          String? filter,
          bool? showPay}) =>
      WidgetConfig(
          id: id,
          mode: mode ?? this.mode,
          follow: follow ?? this.follow,
          fixedStart: fixedStart ?? this.fixedStart,
          fixedEnd: fixedEnd ?? this.fixedEnd,
          startMinute: startMinute ?? this.startMinute,
          endMinute: endMinute ?? this.endMinute,
          filter: filter ?? this.filter,
          showPay: showPay ?? this.showPay);

  Map<String, dynamic> toJson() => {
        'id': id,
        'mode': mode,
        'follow': follow,
        'fixedStart': fixedStart,
        'fixedEnd': fixedEnd,
        'startMinute': startMinute,
        'endMinute': endMinute,
        'filter': filter,
        'showPay': showPay,
      };

  factory WidgetConfig.fromJson(Map<String, dynamic> json) => WidgetConfig(
      id: (json['id'] as num?)?.toInt() ?? 0,
      mode: json['mode'] == 'week' ? 'week' : 'day',
      follow: json['follow'] != false,
      fixedStart: json['fixedStart'] as String? ?? '',
      fixedEnd: json['fixedEnd'] as String? ?? '',
      startMinute: (json['startMinute'] as num?)?.toInt() ?? 8 * 60,
      endMinute: (json['endMinute'] as num?)?.toInt() ?? 22 * 60,
      filter: json['filter'] as String? ?? 'all',
      showPay: json['showPay'] == true);

  /// 每张卡片按自己的 id 保存，后写入的另一张不会覆盖这一张。
  static List<WidgetConfig> upsert(List<WidgetConfig> configs, WidgetConfig next) {
    final kept = configs.where((item) => item.id != next.id);
    return [...kept, next]..sort((a, b) => a.id.compareTo(b.id));
  }
}

const signedOutWidgetTitle = '登录后查看';

Map<String, dynamic> agendaWidgetDocument({
  required bool signedIn,
  required String synced,
  required String coverageStart,
  required String coverageEnd,
  required List<MobileEvent> events,
  required List<WidgetConfig> configs,
  required DateTime now,
}) {
  final prepared = <String, dynamic>{};
  if (signedIn) {
    prepared['default'] = _prepare(
        const WidgetConfig(id: 0), events, now,
        coverageStart: coverageStart, coverageEnd: coverageEnd, synced: synced);
    for (final config in configs) {
      prepared['${config.id}'] = _prepare(config, events, now,
          coverageStart: coverageStart,
          coverageEnd: coverageEnd,
          synced: synced);
    }
  }
  return {
    'signedIn': signedIn,
    'synced': synced,
    'coverageStart': signedIn ? coverageStart : '',
    'coverageEnd': signedIn ? coverageEnd : '',
    'events': signedIn ? events.map((event) => event.toJson()).toList() : [],
    'widgets': prepared,
  };
}

Map<String, dynamic> _prepare(
    WidgetConfig config, List<MobileEvent> events, DateTime now,
    {required String coverageStart,
    required String coverageEnd,
    required String synced}) {
  final today = dateOnly(now);
  final filter = courseFilterFromName(config.filter);
  final anchor = !config.follow && config.fixedStart.isNotEmpty
      ? dateOnly(DateTime.parse(config.fixedStart))
      : today;
  final fixedEnd = !config.follow && config.fixedEnd.isNotEmpty
      ? dateOnly(DateTime.parse(config.fixedEnd))
      : anchor;
  final pageStart = config.week ? mondayOf(anchor) : anchor;
  final pageEnd =
      config.week ? pageStart.add(const Duration(days: 6)) : anchor;
  final wider = !config.follow &&
      (anchor.isBefore(pageStart) || fixedEnd.isAfter(pageEnd));
  final query = CalendarQuery(
      rangeStart: pageStart,
      rangeEnd: pageEnd,
      startMinute: config.startMinute,
      endMinute: config.endMinute,
      filter: filter,
      scope: config.week
          ? (config.follow ? PayScope.week : PayScope.custom)
          : (config.follow ? PayScope.day : PayScope.custom));
  final known = rangeIsKnown(
      query,
      CacheSpan(
          start: _date(coverageStart),
          end: _date(coverageEnd),
          synced: synced.isNotEmpty),
      events);
  if (!known) {
    return {
      'mode': config.week ? 'week' : 'day',
      'title': config.week ? _rangeTitle(pageStart) : _dayTitle(pageStart),
      'subtitle': '尚未缓存',
      'pay': null,
      'missing': true,
      'days': config.week ? _emptyDays(pageStart) : [],
      'rows': [],
    };
  }
  final pay = rollup(events, query);
  final payText = config.showPay ? pay.amountText(hide: false) : null;
  if (config.week) {
    final board = buildWeekBoard(
        events: events, weekMonday: pageStart, query: query);
    return {
      'mode': 'week',
      'title': _rangeTitle(pageStart),
      'subtitle': wider ? '本页 · ${courseFilterLabel(filter)}' : courseFilterLabel(filter),
      'pay': payText,
      'missing': false,
      'periodNote': pay.periodAdjustment,
      'days': [
        for (final day in board.days)
          {
            'label': _weekday(day.date),
            'date': '${day.date.day}',
            'dateIso': _iso(day.date),
            'full': _dayFull(day),
            'compact': day.blocks.isEmpty && day.overflow == 0
                ? '无'
                : '${day.blocks.length + day.overflow}',
            'eventId': day.blocks.length == 1 && day.overflow == 0
                ? day.blocks.first.event.id
                : '',
          }
      ],
      'rows': [],
    };
  }
  final items = dayItems(events, pageStart, query);
  return {
    'mode': 'day',
    'title': _dayTitle(pageStart),
    'subtitle': '${wider ? '本页 · ' : ''}${courseFilterLabel(filter)} · ${items.length} 项',
    'pay': payText,
    'missing': false,
    'periodNote': pay.periodAdjustment,
    'days': [],
    'rows': [
      for (final item in items.take(4))
        {
          'text':
              '${_clock(item.event.start)}  ${item.event.displayShort}  ${roomShort(item.event.location)}  ${item.event.kindLabel}',
          'eventId': item.event.id,
          'dateIso': _iso(pageStart),
        }
    ],
    'overflow': items.length > 4 ? items.length - 4 : 0,
  };
}

List<Map<String, dynamic>> _emptyDays(DateTime monday) => [
      for (var i = 0; i < 7; i++)
        {
          'label': _weekday(monday.add(Duration(days: i))),
          'date': '${monday.add(Duration(days: i)).day}',
          'dateIso': _iso(monday.add(Duration(days: i))),
          'full': '',
          'compact': '',
          'eventId': '',
        }
    ];

String _dayFull(DayColumn day) {
  if (day.blocks.isEmpty && day.overflow == 0) return '无课';
  final lines = [
    for (final block in day.blocks)
      '${block.event.displayShort} ${roomShort(block.event.location)}'.trim()
  ];
  if (day.overflow > 0) lines.add('还有 ${day.overflow} 项');
  return lines.join('\n');
}

DateTime? _date(String raw) {
  if (raw.isEmpty) return null;
  final parsed = DateTime.tryParse(raw.length == 10 ? '${raw}T00:00:00' : raw);
  return parsed == null ? null : dateOnly(parsed);
}

String _iso(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

String _clock(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

String _weekday(DateTime day) =>
    const ['一', '二', '三', '四', '五', '六', '日'][day.weekday - 1];

String _dayTitle(DateTime day) => '${day.month}月${day.day}日 周${_weekday(day)}';

String _rangeTitle(DateTime monday) {
  final sunday = monday.add(const Duration(days: 6));
  return '${monday.month}月${monday.day}日—${sunday.month}月${sunday.day}日';
}
