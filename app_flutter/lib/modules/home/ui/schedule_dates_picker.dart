import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/modules/home/ui/agenda_interaction.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';

const _weekdayLabels = ['一', '二', '三', '四', '五', '六', '日'];

class ScheduleDatesPicker extends StatefulWidget {
  const ScheduleDatesPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.holidaysForYear,
    this.compact = false,
  });

  final List<String> value;
  final ValueChanged<List<String>> onChanged;
  final Map<String, ({String kind, String? name})> Function(int year)? holidaysForYear;
  final bool compact;

  @override
  State<ScheduleDatesPicker> createState() => _ScheduleDatesPickerState();
}

class _ScheduleDatesPickerState extends State<ScheduleDatesPicker> {
  late final AgendaInterruptObserver _interrupt;
  late DateTime _viewMonth;
  late String _rangeFrom;
  late String _rangeTo;
  var _dragging = false;
  var _didDrag = false;
  String? _anchor;
  String? _hover;
  Map<String, ({String kind, String? name})> _holidays = {};

  @override
  void initState() {
    super.initState();
    _interrupt = AgendaInterruptObserver(_cancelDrag);
    WidgetsBinding.instance.addObserver(_interrupt);
    final today = DateTime.now();
    _viewMonth = widget.value.isNotEmpty
        ? DateTime(
            parseDateOnly(widget.value.first).year,
            parseDateOnly(widget.value.first).month,
          )
        : DateTime(today.year, today.month);
    _rangeFrom = toLocalDateString(today);
    _rangeTo = _rangeFrom;
    _reloadHolidays();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_interrupt);
    super.dispose();
  }

  void _reloadHolidays() {
    _holidays = widget.holidaysForYear?.call(_viewMonth.year) ?? {};
  }

  void _emit(Iterable<String> dates) {
    final next = {...dates}.where((item) => item.isNotEmpty).toList()..sort();
    widget.onChanged(next);
  }

  void _toggle(String date) {
    final current = {...widget.value};
    if (!current.add(date)) current.remove(date);
    _emit(current);
  }

  void _merge(Iterable<String> dates) {
    _emit([...widget.value, ...dates]);
  }

  void _onDown(String date) {
    _dragging = true;
    _didDrag = false;
    _anchor = date;
    _hover = date;
    setState(() {});
  }

  void _onEnter(String date) {
    if (!_dragging || _anchor == null) return;
    setState(() {
      _hover = date;
      if (date != _anchor) _didDrag = true;
    });
  }

  void _cancelDrag() {
    if (!_dragging && _anchor == null) return;
    if (!mounted) {
      _dragging = false;
      _didDrag = false;
      _anchor = null;
      _hover = null;
      return;
    }
    setState(() {
      _dragging = false;
      _didDrag = false;
      _anchor = null;
      _hover = null;
    });
  }

  void _finishDrag() {
    if (!_dragging) return;
    final anchor = _anchor;
    if (_didDrag && anchor != null) {
      _merge(datesInInclusiveRange(anchor, _hover ?? anchor));
    } else if (anchor != null && !_didDrag) {
      _toggle(anchor);
    }
    setState(() {
      _dragging = false;
      _didDrag = false;
      _anchor = null;
      _hover = null;
    });
  }

  List<({String dateKey, int day, bool inMonth, String? badge, String? kind})>
  get _cells {
    final year = _viewMonth.year;
    final month = _viewMonth.month;
    final first = DateTime(year, month, 1);
    final start = addCalendarDays(first, -(first.weekday - 1));
    return [
      for (var i = 0; i < 42; i++)
        () {
          final date = addCalendarDays(start, i);
          final key = toLocalDateString(date);
          final holiday = _holidays[key];
          String? badge;
          if (holiday != null) {
            if (holiday.kind == 'workday') {
              badge = '班';
            } else if (holiday.name != null && holiday.name!.isNotEmpty) {
              badge = holiday.name!.length >= 2
                  ? holiday.name!.substring(0, 2)
                  : holiday.name;
            } else {
              badge = '休';
            }
          }
          return (
            dateKey: key,
            day: date.day,
            inMonth: date.month == month,
            badge: badge,
            kind: holiday?.kind,
          );
        }(),
    ];
  }

  Set<String> get _preview {
    if (!_dragging || _anchor == null) return {};
    return datesInInclusiveRange(_anchor!, _hover ?? _anchor!).toSet();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.value.toSet();
    final preview = _preview;
    return Listener(
      onPointerUp: (_) => _finishDrag(),
      onPointerCancel: (_) => _cancelDrag(),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFFFAFBFC),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() {
                        _viewMonth = DateTime(_viewMonth.year, _viewMonth.month - 1);
                        _reloadHolidays();
                      });
                    },
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      '${_viewMonth.year}年${_viewMonth.month}月',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() {
                        _viewMonth = DateTime(_viewMonth.year, _viewMonth.month + 1);
                        _reloadHolidays();
                      });
                    },
                    icon: const Icon(Icons.chevron_right),
                  ),
                  if (!widget.compact)
                    TextButton(
                      onPressed: () {
                        final now = DateTime.now();
                        setState(() {
                          _viewMonth = DateTime(now.year, now.month);
                          _reloadHolidays();
                        });
                      },
                      child: const Text('今天'),
                    ),
                  Text(
                    '已选 ${widget.value.length} 天',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ],
              ),
              if (!widget.compact) ...[
                const Wrap(
                  spacing: 8,
                  children: [
                    _LegendChip(label: '休 法定假日', bg: Color(0xFFFEE2E2), fg: Color(0xFFB91C1C)),
                    _LegendChip(label: '班 调休上班', bg: Color(0xFFFFEDD5), fg: Color(0xFFC2410C)),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  for (final label in _weekdayLabels)
                    Expanded(
                      child: Text(
                        label,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              for (var row = 0; row < 6; row++)
                Row(
                    children: [
                      for (var col = 0; col < 7; col++)
                        Expanded(
                          child: _DayCell(
                            cell: _cells[row * 7 + col],
                            selected: selected.contains(_cells[row * 7 + col].dateKey),
                            preview:
                                preview.contains(_cells[row * 7 + col].dateKey) &&
                                !selected.contains(_cells[row * 7 + col].dateKey),
                            onDown: () => _onDown(_cells[row * 7 + col].dateKey),
                            onEnter: () => _onEnter(_cells[row * 7 + col].dateKey),
                          ),
                        ),
                    ],
                  ),
              if (!widget.compact) ...[
                const SizedBox(height: 8),
                const Text('手动范围', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                _DateField(
                  value: _rangeFrom,
                  onPicked: (value) => setState(() => _rangeFrom = value),
                ),
                const SizedBox(height: 6),
                _DateField(
                  value: _rangeTo,
                  onPicked: (value) => setState(() => _rangeTo = value),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    onPressed: () {
                      if (_rangeFrom.isEmpty || _rangeTo.isEmpty) return;
                      _merge(datesInInclusiveRange(_rangeFrom, _rangeTo));
                    },
                    child: const Text('添加范围'),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              if (widget.value.isNotEmpty) ...[
                Row(
                  children: [
                    const Text('已选日期'),
                    const Spacer(),
                    TextButton(
                      onPressed: () => _emit(const []),
                      child: const Text('清空', style: TextStyle(color: Color(0xFFB91C1C))),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final date in widget.value)
                      InputChip(
                        label: Text(formatChineseDate(date), style: const TextStyle(fontSize: 12)),
                        onDeleted: () {
                          _emit([for (final item in widget.value) if (item != date) item]);
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LegendChip extends StatelessWidget {
  const _LegendChip({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
      child: Text(label, style: TextStyle(fontSize: 12, color: fg)),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({required this.value, required this.onPicked});

  final String value;
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) {
    return AppDateField(
      label: '',
      compact: true,
      value: value,
      onChanged: onPicked,
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.cell,
    required this.selected,
    required this.preview,
    required this.onDown,
    required this.onEnter,
  });

  final ({String dateKey, int day, bool inMonth, String? badge, String? kind}) cell;
  final bool selected;
  final bool preview;
  final VoidCallback onDown;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    Color bg = Colors.white;
    Color fg = cell.inMonth ? const Color(0xFF0F172A) : const Color(0xFF94A3B8);
    if (cell.kind == 'holiday') bg = const Color(0xFFFEE2E2);
    if (cell.kind == 'workday') bg = const Color(0xFFFFEDD5);
    if (preview) bg = const Color(0xFFCCFBF1);
    if (selected) {
      bg = const Color(0xFF1F6B5A);
      fg = Colors.white;
    }
    return MouseRegion(
      onEnter: (_) => onEnter(),
      child: Listener(
        onPointerDown: (_) => onDown(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 4),
          child: Container(
            height: 36,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('${cell.day}', style: TextStyle(fontSize: 12, color: fg, height: 1)),
                if (cell.badge != null)
                  Text(
                    cell.badge!,
                    style: TextStyle(
                      fontSize: 9,
                      color: selected ? Colors.white : const Color(0xFFB91C1C),
                      height: 1,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ScheduleDatesField extends StatelessWidget {
  const ScheduleDatesField({
    super.key,
    required this.value,
    required this.onChanged,
    this.holidaysForYear,
    this.label = '上课日期',
  });

  final List<String> value;
  final ValueChanged<List<String>> onChanged;
  final Map<String, ({String kind, String? name})> Function(int year)? holidaysForYear;
  final String label;

  String get _summary {
    if (value.isEmpty) return '尚未选择';
    if (value.length == 1) return formatChineseDate(value.first);
    if (value.length <= 3) {
      return value.map(formatChineseDate).join('、');
    }
    return '已选 ${value.length} 天：${formatChineseDate(value.first)} 起';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _summary,
          style: TextStyle(
            fontSize: 13,
            color: value.isEmpty
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        ScheduleDatesPicker(
          value: value,
          compact: true,
          holidaysForYear: holidaysForYear,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class AppDateField extends StatefulWidget {
  const AppDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.allowEmpty = false,
    this.onSubmitted,
    this.compact = false,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final bool allowEmpty;
  final VoidCallback? onSubmitted;
  final bool compact;

  @override
  State<AppDateField> createState() => _AppDateFieldState();
}

class _AppDateFieldState extends State<AppDateField> {
  static final _yearOptions = [
    for (var year = 2020; year <= 2100; year++) '$year',
  ];
  static final _monthOptions = [
    for (var month = 1; month <= 12; month++)
      month.toString().padLeft(2, '0'),
  ];

  var _open = false;
  final _year = TextEditingController();
  final _month = TextEditingController();
  final _day = TextEditingController();
  final _yearFocus = FocusNode();
  final _monthFocus = FocusNode();
  final _dayFocus = FocusNode();

  DateTime get _initial {
    final raw = widget.value.trim();
    if (raw.isEmpty) return DateTime.now();
    try {
      return parseDateOnly(requireValidDateOnly(raw));
    } catch (_) {
      return DateTime.now();
    }
  }

  List<String> get _dayOptions {
    final year = int.tryParse(_year.text.trim());
    final month = int.tryParse(_month.text.trim());
    final count = (year != null &&
            month != null &&
            month >= 1 &&
            month <= 12)
        ? DateTime(year, month + 1, 0).day
        : 31;
    return [
      for (var day = 1; day <= count; day++) day.toString().padLeft(2, '0'),
    ];
  }

  @override
  void initState() {
    super.initState();
    _apply(widget.value);
  }

  @override
  void didUpdateWidget(covariant AppDateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && widget.value != _joined()) {
      _apply(widget.value);
    }
  }

  @override
  void dispose() {
    _year.dispose();
    _month.dispose();
    _day.dispose();
    _yearFocus.dispose();
    _monthFocus.dispose();
    _dayFocus.dispose();
    super.dispose();
  }

  void _apply(String raw) {
    final parts = _split(raw);
    _year.text = parts.$1;
    _month.text = parts.$2;
    _day.text = parts.$3;
  }

  (String, String, String) _split(String raw) {
    final match =
        RegExp(r'^(\d{0,4})-(\d{0,2})-(\d{0,2})$').firstMatch(raw.trim());
    if (match == null) return ('', '', '');
    return (match.group(1) ?? '', match.group(2) ?? '', match.group(3) ?? '');
  }

  String _joined() {
    final year = _year.text.trim();
    final month = _month.text.trim();
    final day = _day.text.trim();
    if (year.isEmpty && month.isEmpty && day.isEmpty) return '';
    return '$year-${month.padLeft(month.isEmpty ? 0 : 2, '0')}-${day.padLeft(day.isEmpty ? 0 : 2, '0')}';
  }

  void _emit() => widget.onChanged(_joined());

  void _clear() {
    _year.clear();
    _month.clear();
    _day.clear();
    widget.onChanged('');
    setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final empty = widget.value.trim().isEmpty;
    final error = dateOnlyError(widget.value, allowEmpty: true);
    final compact = widget.compact;
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.label.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: compact ? 11 : 12,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
        Row(
          children: [
            if (compact)
              Expanded(
                flex: 5,
                child: _ScrollPickBox(
                  controller: _year,
                  focusNode: _yearFocus,
                  nextFocus: _monthFocus,
                  options: _yearOptions,
                  maxLength: 4,
                  hint: '年',
                  semanticLabel: '年',
                  width: 64,
                  dense: true,
                  expand: true,
                  onChanged: (_) {
                    setState(() {});
                    _emit();
                  },
                ),
              )
            else
              _ScrollPickBox(
                controller: _year,
                focusNode: _yearFocus,
                nextFocus: _monthFocus,
                options: _yearOptions,
                maxLength: 4,
                hint: '年',
                semanticLabel: '年',
                width: 88,
                onChanged: (_) {
                  setState(() {});
                  _emit();
                },
              ),
            const SizedBox(width: 6),
            if (compact)
              Expanded(
                flex: 4,
                child: _ScrollPickBox(
                  controller: _month,
                  focusNode: _monthFocus,
                  prevFocus: _yearFocus,
                  nextFocus: _dayFocus,
                  options: _monthOptions,
                  maxLength: 2,
                  hint: '月',
                  semanticLabel: '月',
                  width: 52,
                  dense: true,
                  expand: true,
                  padOnSelect: true,
                  onChanged: (_) {
                    setState(() {});
                    _emit();
                  },
                ),
              )
            else
              _ScrollPickBox(
                controller: _month,
                focusNode: _monthFocus,
                prevFocus: _yearFocus,
                nextFocus: _dayFocus,
                options: _monthOptions,
                maxLength: 2,
                hint: '月',
                semanticLabel: '月',
                width: 68,
                padOnSelect: true,
                onChanged: (_) {
                  setState(() {});
                  _emit();
                },
              ),
            const SizedBox(width: 6),
            if (compact)
              Expanded(
                flex: 4,
                child: _ScrollPickBox(
                  controller: _day,
                  focusNode: _dayFocus,
                  prevFocus: _monthFocus,
                  options: _dayOptions,
                  maxLength: 2,
                  hint: '日',
                  semanticLabel: '日',
                  width: 52,
                  dense: true,
                  expand: true,
                  padOnSelect: true,
                  onChanged: (_) => _emit(),
                  onSubmitted: widget.onSubmitted,
                ),
              )
            else
              _ScrollPickBox(
                controller: _day,
                focusNode: _dayFocus,
                prevFocus: _monthFocus,
                options: _dayOptions,
                maxLength: 2,
                hint: '日',
                semanticLabel: '日',
                width: 68,
                padOnSelect: true,
                onChanged: (_) => _emit(),
                onSubmitted: widget.onSubmitted,
              ),
            if (!compact) const Spacer(),
            if (widget.allowEmpty && !empty)
              IconButton(
                tooltip: '清空',
                visualDensity: VisualDensity.compact,
                onPressed: _clear,
                icon: Icon(Icons.close, size: compact ? 14 : 16, color: muted),
              ),
            IconButton(
              tooltip: _open ? '收起日历' : (widget.hint ?? '展开日历'),
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _open = !_open),
              icon: Icon(
                _open ? Icons.expand_less : Icons.calendar_month,
                size: compact ? 16 : 18,
                color: muted,
              ),
            ),
          ],
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              error,
              style: TextStyle(
                fontSize: compact ? 9 : 11,
                height: 1.1,
                color: scheme.error,
              ),
            ),
          ),
        if (_open) ...[
          const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : 268.0;
                return SizedBox(
                  width: width,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: width < 280 ? 280 : width,
                      child: CalendarDatePicker(
                        key: ValueKey(empty ? 'empty' : widget.value),
                        initialDate: _initial,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                        onDateChanged: (picked) {
                          final next = toLocalDateString(picked);
                          final parts = _split(next);
                          _year.text = parts.$1;
                          _month.text = parts.$2;
                          _day.text = parts.$3;
                          widget.onChanged(next);
                          setState(() => _open = false);
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

class AppTimeField extends StatefulWidget {
  const AppTimeField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onSubmitted,
    this.compact = false,
    this.allowHour24 = false,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final VoidCallback? onSubmitted;
  final bool compact;

  /// 允许 24:00（首页课表结束时刻）。
  final bool allowHour24;

  @override
  State<AppTimeField> createState() => _AppTimeFieldState();
}

class _AppTimeFieldState extends State<AppTimeField> {
  final _hour = TextEditingController();
  final _minute = TextEditingController();
  final _hourFocus = FocusNode();
  final _minuteFocus = FocusNode();

  List<String> get _hourOptions {
    final max = widget.allowHour24 ? 24 : 23;
    return [
      for (var hour = 0; hour <= max; hour++) hour.toString().padLeft(2, '0'),
    ];
  }

  static final _minuteOptions = [
    for (var minute = 0; minute <= 59; minute++)
      minute.toString().padLeft(2, '0'),
  ];

  @override
  void initState() {
    super.initState();
    _apply(widget.value);
  }

  @override
  void didUpdateWidget(covariant AppTimeField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && widget.value != _joined()) {
      _apply(widget.value);
    }
  }

  @override
  void dispose() {
    _hour.dispose();
    _minute.dispose();
    _hourFocus.dispose();
    _minuteFocus.dispose();
    super.dispose();
  }

  void _apply(String raw) {
    final parts = _split(raw);
    _hour.text = parts.$1;
    _minute.text = parts.$2;
  }

  (String, String) _split(String raw) {
    final match = RegExp(r'^(\d{0,2}):(\d{0,2})$').firstMatch(raw.trim());
    if (match == null) return ('', '');
    return (match.group(1) ?? '', match.group(2) ?? '');
  }

  String _joined() {
    final hour = _hour.text.trim();
    final minute = _minute.text.trim();
    if (hour.isEmpty && minute.isEmpty) return '';
    // 编辑过程中不补零，避免输入被改写、焦点跳动。
    return '$hour:$minute';
  }

  void _emit() => widget.onChanged(_joined());

  @override
  Widget build(BuildContext context) {
    final error = hhmmError(
      widget.value,
      allowEmpty: true,
      allowHour24: widget.allowHour24,
    );
    final compact = widget.compact;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.label.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: compact ? 11 : 12,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
        Row(
          children: [
            _ScrollPickBox(
              controller: _hour,
              focusNode: _hourFocus,
              nextFocus: _minuteFocus,
              options: _hourOptions,
              maxLength: 2,
              hint: '时',
              semanticLabel: '时',
              width: compact ? 50 : 68,
              dense: compact,
              padOnSelect: true,
              onChanged: (_) => _emit(),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 3 : 6),
              child: Text(
                ':',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 14 : 16,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            _ScrollPickBox(
              controller: _minute,
              focusNode: _minuteFocus,
              prevFocus: _hourFocus,
              options: _minuteOptions,
              maxLength: 2,
              hint: '分',
              semanticLabel: '分',
              width: compact ? 50 : 68,
              dense: compact,
              padOnSelect: true,
              onChanged: (_) => _emit(),
              onSubmitted: widget.onSubmitted,
            ),
          ],
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              error,
              style: TextStyle(
                fontSize: compact ? 9 : 11,
                height: 1.1,
                color: scheme.error,
              ),
            ),
          ),
      ],
    );
  }
}

/// 可手输、可下拉翻选的数字分段框。
class _ScrollPickBox extends StatefulWidget {
  const _ScrollPickBox({
    required this.controller,
    required this.focusNode,
    required this.options,
    required this.maxLength,
    required this.hint,
    required this.semanticLabel,
    required this.onChanged,
    this.prevFocus,
    this.nextFocus,
    this.onSubmitted,
    this.width = 68,
    this.dense = false,
    this.padOnSelect = false,
    this.expand = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final FocusNode? prevFocus;
  final FocusNode? nextFocus;
  final VoidCallback? onSubmitted;
  final List<String> options;
  final int maxLength;
  final String hint;
  final String semanticLabel;
  final ValueChanged<String> onChanged;
  final double width;
  final bool dense;
  final bool padOnSelect;
  final bool expand;

  @override
  State<_ScrollPickBox> createState() => _ScrollPickBoxState();
}

class _ScrollPickBoxState extends State<_ScrollPickBox> {
  final _link = LayerLink();
  OverlayEntry? _entry;
  ScrollController? _menuScroll;
  var _menuOpen = false;
  late final AgendaInterruptObserver _interrupt;

  @override
  void initState() {
    super.initState();
    _interrupt = AgendaInterruptObserver(_closeMenu);
    WidgetsBinding.instance.addObserver(_interrupt);
    widget.focusNode.addListener(_selectAllIfFocused);
  }

  @override
  void didUpdateWidget(covariant _ScrollPickBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_selectAllIfFocused);
      widget.focusNode.addListener(_selectAllIfFocused);
    }
  }

  @override
  void deactivate() {
    _detachMenu();
    super.deactivate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_interrupt);
    _detachMenu();
    widget.focusNode.removeListener(_selectAllIfFocused);
    super.dispose();
  }

  void _detachMenu() {
    final entry = _entry;
    _entry = null;
    entry?.remove();
    _menuScroll?.dispose();
    _menuScroll = null;
    _menuOpen = false;
  }

  void _selectAllIfFocused() {
    if (!widget.focusNode.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.focusNode.hasFocus) return;
      widget.controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.controller.text.length,
      );
    });
  }

  void _goNextOrSubmit() {
    if (widget.nextFocus != null) {
      widget.nextFocus!.requestFocus();
      return;
    }
    widget.onSubmitted?.call();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _goNextOrSubmit();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape && _menuOpen) {
      _closeMenu();
      return KeyEventResult.handled;
    }
    final text = widget.controller.text;
    final sel = widget.controller.selection;
    final atStart = !sel.isValid || sel.start <= 0;
    final atEnd = !sel.isValid || sel.end >= text.length;
    if (event.logicalKey == LogicalKeyboardKey.arrowRight && atEnd) {
      widget.nextFocus?.requestFocus();
      return widget.nextFocus == null
          ? KeyEventResult.ignored
          : KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft && atStart) {
      widget.prevFocus?.requestFocus();
      return widget.prevFocus == null
          ? KeyEventResult.ignored
          : KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown && !_menuOpen) {
      _openMenu();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _toggleMenu() {
    if (_menuOpen) {
      _closeMenu();
    } else {
      _openMenu();
    }
  }

  void _openMenu() {
    if (_menuOpen) return;
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    final scheme = Theme.of(context).colorScheme;
    final current = widget.controller.text.trim();
    final padded = current.padLeft(widget.maxLength, '0');
    var index = widget.options.indexOf(current);
    if (index < 0) index = widget.options.indexOf(padded);
    if (index < 0) index = 0;
    const itemHeight = 32.0;
    _menuScroll?.dispose();
    _menuScroll = ScrollController(
      initialScrollOffset: (index * itemHeight).clamp(0, double.infinity),
    );
    _entry = OverlayEntry(
      builder: (context) {
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _closeMenu,
              ),
            ),
            CompositedTransformFollower(
              link: _link,
              showWhenUnlinked: false,
              offset: Offset(0, widget.dense ? 30 : 36),
              child: Material(
                elevation: 8,
                borderRadius: BorderRadius.circular(8),
                color: scheme.surface,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: itemHeight * 8,
                    minWidth: widget.width,
                    maxWidth: math.max(widget.width, 88),
                  ),
                  child: ListView.builder(
                    controller: _menuScroll,
                    padding: EdgeInsets.zero,
                    itemExtent: itemHeight,
                    itemCount: widget.options.length,
                    itemBuilder: (context, i) {
                      final option = widget.options[i];
                      final selected =
                          option == current || option == padded;
                      return InkWell(
                        onTap: () => _pick(option),
                        child: Container(
                          alignment: Alignment.center,
                          color: selected
                              ? scheme.primary.withValues(alpha: 0.12)
                              : null,
                          child: Text(
                            option,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
                              color: selected
                                  ? scheme.primary
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    overlay.insert(_entry!);
    setState(() => _menuOpen = true);
  }

  void _closeMenu() {
    if (_entry == null && !_menuOpen) return;
    _detachMenu();
    if (mounted) setState(() {});
  }

  void _pick(String option) {
    final next = widget.padOnSelect
        ? option.padLeft(widget.maxLength, '0')
        : option;
    widget.controller.text = next;
    widget.controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: next.length,
    );
    widget.onChanged(next);
    _closeMenu();
    // 下拉只改当前数字。最后一格不提交，避免周视图里还没改课长或其他项就保存并关闭。
    widget.nextFocus?.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final dense = widget.dense;
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(8);
    return CompositedTransformTarget(
      link: _link,
      child: Semantics(
        label: widget.semanticLabel,
        textField: true,
        child: SizedBox(
          width: widget.expand ? double.infinity : widget.width,
          child: Material(
            color: scheme.surface,
            borderRadius: radius,
            child: InkWell(
              borderRadius: radius,
              onTap: () => widget.focusNode.requestFocus(),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                height: dense ? 30 : 36,
                padding: const EdgeInsets.only(left: 6, right: 2),
                decoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: _menuOpen || widget.focusNode.hasFocus
                        ? scheme.primary
                        : scheme.outlineVariant,
                    width: _menuOpen || widget.focusNode.hasFocus ? 1.4 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Focus(
                        onKeyEvent: _handleKey,
                        child: TextField(
                          controller: widget.controller,
                          focusNode: widget.focusNode,
                          keyboardType: TextInputType.number,
                          textInputAction: widget.nextFocus == null
                              ? TextInputAction.done
                              : TextInputAction.next,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(widget.maxLength),
                          ],
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: dense ? 12 : 13,
                            height: 1.1,
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            filled: false,
                            hintText: widget.hint,
                            hintStyle: TextStyle(
                              fontSize: dense ? 11 : 12,
                              color: scheme.onSurfaceVariant,
                            ),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(
                              vertical: dense ? 4 : 6,
                            ),
                          ),
                          onTap: _selectAllIfFocused,
                          onChanged: (value) {
                            widget.onChanged(value);
                            if (value.length >= widget.maxLength) {
                              widget.nextFocus?.requestFocus();
                            }
                          },
                          onEditingComplete: _goNextOrSubmit,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: _toggleMenu,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          _menuOpen
                              ? Icons.arrow_drop_up
                              : Icons.arrow_drop_down,
                          size: dense ? 18 : 20,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppDateTimeField extends StatelessWidget {
  const AppDateTimeField({
    super.key,
    required this.dateLabel,
    required this.timeLabel,
    required this.date,
    required this.time,
    required this.onDateChanged,
    required this.onTimeChanged,
  });

  final String dateLabel;
  final String timeLabel;
  final String date;
  final String time;
  final ValueChanged<String> onDateChanged;
  final ValueChanged<String> onTimeChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AppDateField(label: dateLabel, value: date, onChanged: onDateChanged),
        const SizedBox(height: 8),
        AppTimeField(label: timeLabel, value: time, onChanged: onTimeChanged),
      ],
    );
  }
}
