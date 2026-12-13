import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'mobile_calendar.dart';
import 'mobile_event.dart';
import 'mobile_store.dart';

class SchedulePage extends StatefulWidget {
  const SchedulePage({
    super.key,
    required this.view,
    required this.onRefresh,
    required this.onRemember,
    required this.onEnsure,
    required this.onEvent,
    required this.focusToken,
    required this.focusDate,
  });

  final MobileSnapshot view;
  final Future<void> Function() onRefresh;
  final Future<void> Function(MobileSnapshot next) onRemember;
  final Future<String?> Function(DateTime from, DateTime to) onEnsure;
  final ValueChanged<MobileEvent> onEvent;
  final int focusToken;
  final DateTime focusDate;

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  static final _origin = mondayOf(DateTime.now());
  late final PageController _pages = PageController(initialPage: 1000);
  DateTime _selected = dateOnly(DateTime.now());
  DateTime? _customStart, _customEnd;
  String? _gap;
  String? _asked;
  int _token = 0;

  @override
  void didUpdateWidget(SchedulePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusToken != _token) {
      _token = widget.focusToken;
      _go(widget.focusDate);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  DateTime _mondayFor(int page) =>
      _origin.add(Duration(days: (page - 1000) * 7));

  Future<void> _go(DateTime day) async {
    final date = dateOnly(day);
    setState(() => _selected = date);
    final target = 1000 + date.difference(_origin).inDays ~/ 7;
    if (_pages.hasClients) {
      await _pages.animateToPage(target,
          duration: const Duration(milliseconds: 240), curve: Curves.easeOut);
    }
  }

  CalendarQuery _query(DateTime monday) {
    final filter = courseFilterFromName(widget.view.filter);
    final start = widget.view.startMinute;
    final end = widget.view.endMinute.clamp(start + 30, 24 * 60);
    if (_customStart != null && _customEnd != null) {
      return CalendarQuery(
          rangeStart: _customStart!,
          rangeEnd: _customEnd!,
          startMinute: start,
          endMinute: end,
          filter: filter,
          scope: PayScope.custom);
    }
    if (widget.view.mode == 'day') {
      return CalendarQuery(
          rangeStart: _selected,
          rangeEnd: _selected,
          startMinute: start,
          endMinute: end,
          filter: filter,
          scope: PayScope.day);
    }
    return CalendarQuery(
        rangeStart: monday,
        rangeEnd: monday.add(const Duration(days: 6)),
        startMinute: start,
        endMinute: end,
        filter: filter,
        scope: PayScope.week);
  }

  CacheSpan get _span => CacheSpan(
      start: _date(widget.view.coverageStart),
      end: _date(widget.view.coverageEnd),
      synced: widget.view.synced.isNotEmpty);

  void _ensure(CalendarQuery query) {
    if (rangeIsKnown(query, _span, widget.view.events)) {
      if (_gap != null) setState(() => _gap = null);
      return;
    }
    final key = '${_iso(query.rangeStart)}|${_iso(query.rangeEnd)}';
    if (_asked == key) return;
    _asked = key;
    widget.onEnsure(query.rangeStart, query.rangeEnd).then((message) {
      if (!mounted) return;
      setState(() => _gap = message);
    });
  }

  Future<void> _prefs(MobileSnapshot next) => widget.onRemember(next);

  @override
  Widget build(BuildContext context) {
    final view = widget.view;
    final synced = view.synced.isEmpty
        ? '尚未同步'
        : '已同步 ${DateFormat('M月d日 HH:mm').format(DateTime.parse(view.synced).toLocal())}';
    return PageView.builder(
        controller: _pages,
        onPageChanged: (page) {
          final monday = _mondayFor(page);
          if (view.mode == 'day' &&
              ( _selected.isBefore(monday) ||
                  !_selected.isBefore(monday.add(const Duration(days: 7))))) {
            setState(() => _selected = monday);
          } else {
            setState(() {});
          }
        },
        itemBuilder: (context, page) {
          final monday = _mondayFor(page);
          final query = _query(monday);
          final known = rangeIsKnown(query, _span, view.events);
          if (!known) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _ensure(query));
          }
          final board = buildWeekBoard(
              events: view.events, weekMonday: monday, query: query);
          final items = dayItems(view.events, _selected, query);
          final pay = rollup(view.events, query);
          final dayMode = view.mode == 'day';
          final rangeLabel = query.scope == PayScope.day
              ? DateFormat('M月d日 EEEE', 'zh_CN').format(query.rangeStart)
              : '${DateFormat('M月d日').format(query.rangeStart)}—${DateFormat('M月d日').format(query.rangeEnd)}';
          return RefreshIndicator(
              onRefresh: widget.onRefresh,
              child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    Row(children: [
                      Text('日程', style: Theme.of(context).textTheme.titleLarge),
                      const Spacer(),
                      Flexible(
                          child: Text(synced,
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                  fontSize: 12, color: Color(0xff607570)))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      IconButton(
                          tooltip: dayMode ? '前一天' : '上一周',
                          onPressed: () => _go(dayMode
                              ? _selected.subtract(const Duration(days: 1))
                              : monday.subtract(const Duration(days: 7))),
                          icon: const Icon(Icons.chevron_left)),
                      Expanded(
                          child: TextButton(
                              onPressed: () => _pickDate(context),
                              child: Text(rangeLabel))),
                      IconButton(
                          tooltip: dayMode ? '后一天' : '下一周',
                          onPressed: () => _go(dayMode
                              ? _selected.add(const Duration(days: 1))
                              : monday.add(const Duration(days: 7))),
                          icon: const Icon(Icons.chevron_right)),
                      TextButton(
                          onPressed: () {
                            setState(() {
                              _customStart = null;
                              _customEnd = null;
                            });
                            _go(DateTime.now());
                          },
                          child: const Text('今天')),
                    ]),
                    Text(
                        semesterLine(view.semesterName, view.week1Start,
                            view.totalWeeks, dayMode ? _selected : monday),
                        style: const TextStyle(color: Color(0xff607570))),
                    const SizedBox(height: 8),
                    Row(children: [
                      SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'day', label: Text('日视图')),
                            ButtonSegment(value: 'week', label: Text('周视图')),
                          ],
                          selected: {view.mode},
                          onSelectionChanged: (value) => _prefs(
                              view.copyWith(mode: value.first))),
                      const Spacer(),
                      TextButton(
                          onPressed: () => _pickRange(context),
                          child: const Text('范围')),
                      TextButton(
                          onPressed: () => _pickWindow(context),
                          child: Text(_windowLabel(view))),
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      for (final filter in CourseFilter.values)
                        Expanded(
                            child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: FilledButton.tonal(
                                    style: FilledButton.styleFrom(
                                        backgroundColor:
                                            courseFilterFromName(view.filter) ==
                                                    filter
                                                ? const Color(0xff386cc6)
                                                : null,
                                        foregroundColor:
                                            courseFilterFromName(view.filter) ==
                                                    filter
                                                ? Colors.white
                                                : null),
                                    onPressed: () => _prefs(view.copyWith(
                                        filter: courseFilterName(filter))),
                                    child: Text(courseFilterLabel(filter))))),
                    ]),
                    const SizedBox(height: 8),
                    const Text('周一至周日',
                        style: TextStyle(fontSize: 12, color: Color(0xff8b98a4))),
                    const SizedBox(height: 8),
                    if (!known)
                      const Padding(
                          padding: EdgeInsets.symmetric(vertical: 32),
                          child: Text('这一段尚未缓存，不能当作没有课。打开网络后同步，或等待本机资料补齐。'))
                    else if (dayMode)
                      _dayList(items, query)
                    else
                      _week(board, query),
                    const SizedBox(height: 16),
                    _salary(pay, known, view.hidePay),
                  ]));
        });
  }

  Widget _dayList(List<DayItem> items, CalendarQuery query) {
    if (items.isEmpty) {
      return Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Center(
              child: Text(emptyCopy(query.filter, day: true))));
    }
    return Column(children: [
      for (final item in items)
        Card(
            child: ListTile(
                onTap: () => widget.onEvent(item.event),
                title: Text(item.event.title),
                subtitle: Text(
                    '${item.continuation ? '延续 · ' : ''}${_clock(item.event.start)}–${_clock(item.event.end)}\n${_who(item.event)}'),
                isThreeLine: true,
                trailing: Text(item.event.kindLabel,
                    style: TextStyle(color: _color(item.event.kind))))),
    ]);
  }

  Widget _week(WeekBoard board, CalendarQuery query) {
    final visible = board.days
        .where((day) => day.inRange)
        .fold<int>(0, (sum, day) => sum + day.blocks.length + day.overflow);
    final hours = query.windowMinutes / 60;
    final bodyHeight = hours * 52;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Column(children: [
      SizedBox(
          height: 44 + bodyHeight,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 36,
                child: Column(children: [
                  const SizedBox(height: 44),
                  SizedBox(
                      height: bodyHeight,
                      child: Stack(children: [
                    for (var minute = query.startMinute;
                        minute < query.endMinute;
                        minute += 60)
                      Positioned(
                          top: (minute - query.startMinute) / query.windowMinutes * bodyHeight,
                          child: Text(_hm(minute),
                              style: const TextStyle(fontSize: 11, color: Color(0xff607570)))),
                  ])),
                ])),
            for (final day in board.days)
              Expanded(child: _column(day, query, bodyHeight, scale)),
          ])),
      if (visible == 0)
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(emptyCopy(query.filter, day: false))),
    ]);
  }

  Widget _column(DayColumn day, CalendarQuery query, double bodyHeight, double scale) {
    final today = dateOnly(DateTime.now()) == day.date;
    final selected = dateOnly(_selected) == day.date;
    return Opacity(
        opacity: day.inRange ? 1 : 0.38,
        child: Column(children: [
          InkWell(
              onTap: () {
                setState(() => _selected = day.date);
                _prefs(widget.view.copyWith(mode: 'day'));
              },
              child: SizedBox(
                  height: 44,
                  child: Column(children: [
                    Text('周${const ['一', '二', '三', '四', '五', '六', '日'][day.date.weekday - 1]}',
                        style: TextStyle(
                            fontSize: 12,
                            color: day.weekend
                                ? const Color(0xff3e8f78)
                                : const Color(0xff23323f))),
                    Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: today ? const Color(0xff386cc6) : null,
                            shape: BoxShape.circle,
                            border: selected && !today
                                ? Border.all(color: const Color(0xff386cc6))
                                : null),
                        child: Text('${day.date.day}',
                            style: TextStyle(
                                color: today ? Colors.white : null,
                                fontWeight: FontWeight.w700))),
                  ]))),
          SizedBox(
              height: bodyHeight,
              child: LayoutBuilder(builder: (context, constraints) {
                final width = constraints.maxWidth;
                return Stack(children: [
                  for (final block in day.blocks)
                    Positioned(
                        top: block.top * bodyHeight,
                        height: (block.height * bodyHeight).clamp(32, bodyHeight),
                        left: block.lane * width / block.lanes + 1,
                        width: width / block.lanes - 2,
                        child: Material(
                            color: _color(block.event.kind).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                                onTap: () => widget.onEvent(block.event),
                                child: Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Text(
                                        '${block.continuation ? '延续 ' : ''}${block.event.displayShort}\n${roomShort(block.event.location)}\n${block.event.kindLabel}',
                                        maxLines: scale > 1.3 ? 2 : 4,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 11,
                                            height: 1.25,
                                            color: _color(block.event.kind))))))),
                  if (day.overflow > 0)
                    Positioned(
                        left: 1,
                        right: 1,
                        bottom: 0,
                        child: TextButton(
                            onPressed: () => _overflow(day, query),
                            child: Text('还有 ${day.overflow} 项',
                                style: const TextStyle(fontSize: 11)))),
                ]);
              })),
        ]));
  }

  Future<void> _overflow(DayColumn day, CalendarQuery query) async {
    final items = dayItems(widget.view.events, day.date, query);
    if (!mounted) return;
    await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => SafeArea(
            child: ListView(children: [
              for (final item in items)
                ListTile(
                    title: Text(item.event.title),
                    subtitle: Text(
                        '${_clock(item.event.start)}  ${item.event.kindLabel}  ${item.event.location}'),
                    onTap: () {
                      Navigator.pop(context);
                      widget.onEvent(item.event);
                    }),
            ])));
  }

  Widget _salary(PayRollup pay, bool known, bool hide) {
    final amount = known ? pay.amountText(hide: hide) : '尚未缓存';
    return Material(
        color: const Color(0xffedf3fc),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${pay.headline} · ${courseFilterLabel(pay.filter)}')),
                IconButton(
                    tooltip: hide ? '显示金额' : '隐藏金额',
                    onPressed: () => _prefs(widget.view.copyWith(hidePay: !hide)),
                    icon: Icon(hide
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined)),
              ]),
              Text(amount, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              Text(known
                  ? '学校课 ${pay.schoolCount} 次 · 辅导课 ${pay.tutoringCount} 次'
                  : '离线时只显示已经缓存的区间'),
              if (known && pay.periodAdjustment)
                const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('另有周期结算项，未拆进单次课酬')),
              if (known && pay.partialWindow && !hide)
                const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('时段内只露出一部分的课，仍按完整有效课酬计一次，不按可见时长折算')),
              const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('这是所选范围内的预计课酬，不是月工资或已到账金额。',
                      style: TextStyle(fontSize: 12, color: Color(0xff607570)))),
              if (_gap != null)
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_gap!)),
            ])));
  }

  Future<void> _pickDate(BuildContext context) async {
    final picked = await showDatePicker(
        context: context,
        initialDate: _selected,
        firstDate: DateTime.now().subtract(const Duration(days: 120)),
        lastDate: DateTime.now().add(const Duration(days: 210)));
    if (picked != null) await _go(picked);
  }

  Future<void> _pickRange(BuildContext context) async {
    var start = _customStart ?? _selected;
    var end = _customEnd ?? _selected;
    final follow = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, setLocal) => AlertDialog(
                    title: const Text('查看范围'),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      ListTile(
                          title: Text('开始 ${DateFormat('y-M-d').format(start)}'),
                          onTap: () async {
                            final picked = await showDatePicker(
                                context: context,
                                initialDate: start,
                                firstDate: DateTime.now().subtract(const Duration(days: 120)),
                                lastDate: DateTime.now().add(const Duration(days: 210)));
                            if (picked != null) setLocal(() => start = picked);
                          }),
                      ListTile(
                          title: Text('结束 ${DateFormat('y-M-d').format(end)}'),
                          onTap: () async {
                            final picked = await showDatePicker(
                                context: context,
                                initialDate: end,
                                firstDate: DateTime.now().subtract(const Duration(days: 120)),
                                lastDate: DateTime.now().add(const Duration(days: 210)));
                            if (picked != null) setLocal(() => end = picked);
                          }),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('跟随当前')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('使用这段日期')),
                    ])));
    if (!mounted || follow == null) return;
    setState(() {
      _asked = null;
      if (follow) {
        _customStart = null;
        _customEnd = null;
      } else {
        _customStart = dateOnly(start.isBefore(end) ? start : end);
        _customEnd = dateOnly(end.isAfter(start) ? end : start);
      }
    });
    await _go(start);
  }

  Future<void> _pickWindow(BuildContext context) async {
    var start = widget.view.startMinute;
    var end = widget.view.endMinute;
    final saved = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, setLocal) => AlertDialog(
                    title: const Text('每天时段'),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButton<int>(
                          isExpanded: true,
                          value: start,
                          items: [
                            for (var minute = 0; minute < 24 * 60; minute += 30)
                              DropdownMenuItem(value: minute, child: Text(_hm(minute)))
                          ],
                          onChanged: (value) => setLocal(() => start = value ?? start)),
                      DropdownButton<int>(
                          isExpanded: true,
                          value: end,
                          items: [
                            for (var minute = 30; minute <= 24 * 60; minute += 30)
                              DropdownMenuItem(
                                  value: minute,
                                  child: Text(minute == 24 * 60 ? '24:00' : _hm(minute)))
                          ],
                          onChanged: (value) => setLocal(() => end = value ?? end)),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: start < end ? () => Navigator.pop(context, true) : null,
                          child: const Text('保存')),
                    ])));
    if (saved == true && mounted) {
      await _prefs(widget.view.copyWith(startMinute: start, endMinute: end));
    }
  }
}

DateTime? _date(String raw) {
  if (raw.isEmpty) return null;
  final parsed = DateTime.tryParse(raw.length == 10 ? '${raw}T00:00:00' : raw);
  return parsed == null ? null : dateOnly(parsed);
}

String _iso(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

String _clock(DateTime value) => DateFormat('HH:mm').format(value);

String _hm(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

String _windowLabel(MobileSnapshot view) =>
    '${_hm(view.startMinute)}–${view.endMinute == 24 * 60 ? '24:00' : _hm(view.endMinute)}';

String _who(MobileEvent event) {
  final parts = <String>[
    if (event.className.trim().isNotEmpty) event.className.trim(),
    if (event.location.trim().isNotEmpty) event.location.trim(),
    if (event.institution.trim().isNotEmpty) event.institution.trim(),
  ];
  return parts.isEmpty ? '未填写班级或地点' : parts.join(' · ');
}

Color _color(MobileKind kind) => switch (kind) {
      MobileKind.school => const Color(0xff386cc6),
      MobileKind.tutoring => const Color(0xff1f8a4c),
      MobileKind.other => const Color(0xff607570),
    };
