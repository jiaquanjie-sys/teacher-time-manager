import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:teacher_time_manager/domain/services/date_utils.dart';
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
      onPointerCancel: (_) => _finishDrag(),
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
                  if (!widget.compact)
                    Text(
                      '已选 ${widget.value.length} 天',
                      style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    ),
                ],
              ),
              if (widget.compact)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '已选 ${widget.value.length} 天 · 单击切换，按住拖动连选',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ),
              if (!widget.compact) ...[
                const Wrap(
                  spacing: 8,
                  children: [
                    _LegendChip(label: '休 法定假日', bg: Color(0xFFFEE2E2), fg: Color(0xFFB91C1C)),
                    _LegendChip(label: '班 调休上班', bg: Color(0xFFFFEDD5), fg: Color(0xFFC2410C)),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  '公网日历自动更新，教学周仍以学期设置为准',
                  style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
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
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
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
                ),
              if (!widget.compact)
                const Text(
                  '单击切换选中；按住拖动可连续选择日期范围。',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              if (!widget.compact) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('手动范围'),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _DateField(
                        value: _rangeFrom,
                        onPicked: (value) => setState(() => _rangeFrom = value),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Text('至'),
                    ),
                    Expanded(
                      child: _DateField(
                        value: _rangeTo,
                        onPicked: (value) => setState(() => _rangeTo = value),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () {
                        if (_rangeFrom.isEmpty || _rangeTo.isEmpty) return;
                        _merge(datesInInclusiveRange(_rangeFrom, _rangeTo));
                      },
                      child: const Text('添加范围'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              if (widget.value.isEmpty)
                const Text(
                  '请至少选择一个上课日期',
                  style: TextStyle(color: Color(0xFF94A3B8)),
                )
              else ...[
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: MouseRegion(
        onEnter: (_) => onEnter(),
        child: Listener(
          onPointerDown: (_) => onDown(),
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
    if (value.isEmpty) return '尚未选择，可在下方日历单击或拖动连选';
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
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
        const SizedBox(height: 4),
        Text(
          _summary,
          style: TextStyle(
            fontSize: 13,
            color: value.isEmpty ? const Color(0xFF94A3B8) : const Color(0xFF0F172A),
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
    final match = RegExp(r'^(\d{0,4})-(\d{0,2})-(\d{0,2})$').firstMatch(raw.trim());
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

  @override
  Widget build(BuildContext context) {
    final empty = widget.value.trim().isEmpty;
    final error = dateOnlyError(widget.value, allowEmpty: true);
    final compact = widget.compact;
    final calendarBtn = compact
        ? InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(3),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(
                _open ? Icons.expand_less : Icons.calendar_month,
                size: 14,
                color: const Color(0xFF64748B),
              ),
            ),
          )
        : IconButton(
            tooltip: _open ? '收起日历' : '展开日历',
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _open = !_open),
            icon: Icon(_open ? Icons.expand_less : Icons.calendar_month, size: 18),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InputDecorator(
          decoration: InputDecoration(
            labelText: widget.label.isEmpty ? null : widget.label,
            hintText: widget.hint,
            errorText: error,
            isDense: compact,
            contentPadding: compact
                ? const EdgeInsets.fromLTRB(6, 4, 4, 4)
                : null,
            border: const OutlineInputBorder(),
            errorStyle: compact
                ? const TextStyle(fontSize: 9, height: 1)
                : null,
            suffixIconConstraints: compact
                ? const BoxConstraints(minWidth: 20, minHeight: 20)
                : const BoxConstraints(minWidth: 0, minHeight: 0),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.allowEmpty && !empty)
                  compact
                      ? InkWell(
                          onTap: () {
                            _year.clear();
                            _month.clear();
                            _day.clear();
                            widget.onChanged('');
                            setState(() => _open = false);
                          },
                          child: const Padding(
                            padding: EdgeInsets.all(2),
                            child: Icon(Icons.close, size: 12, color: Color(0xFF94A3B8)),
                          ),
                        )
                      : IconButton(
                          tooltip: '清空',
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            _year.clear();
                            _month.clear();
                            _day.clear();
                            widget.onChanged('');
                            setState(() => _open = false);
                          },
                          icon: const Icon(Icons.close, size: 16),
                        ),
                calendarBtn,
              ],
            ),
          ),
          child: Row(
            children: [
              _DigitBox(
                controller: _year,
                focusNode: _yearFocus,
                nextFocus: _monthFocus,
                maxLength: 4,
                hint: '年',
                width: compact ? 40 : 52,
                dense: compact,
                onChanged: (_) => _emit(),
              ),
              Text(
                '-',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 12 : 14,
                  color: const Color(0xFF64748B),
                ),
              ),
              _DigitBox(
                controller: _month,
                focusNode: _monthFocus,
                prevFocus: _yearFocus,
                nextFocus: _dayFocus,
                maxLength: 2,
                hint: '月',
                width: compact ? 28 : 36,
                dense: compact,
                onChanged: (_) => _emit(),
              ),
              Text(
                '-',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 12 : 14,
                  color: const Color(0xFF64748B),
                ),
              ),
              _DigitBox(
                controller: _day,
                focusNode: _dayFocus,
                prevFocus: _monthFocus,
                maxLength: 2,
                hint: '日',
                width: compact ? 28 : 36,
                dense: compact,
                onChanged: (_) => _emit(),
                onSubmitted: widget.onSubmitted,
              ),
            ],
          ),
        ),
        if (_open) ...[
          const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFFFAFBFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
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
    return InputDecorator(
      decoration: InputDecoration(
        labelText: widget.label.isEmpty ? null : widget.label,
        errorText: error,
        isDense: compact,
        contentPadding: compact
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 4)
            : null,
        border: const OutlineInputBorder(),
        errorStyle: compact ? const TextStyle(fontSize: 9, height: 1) : null,
      ),
      child: Row(
        children: [
          _DigitBox(
            controller: _hour,
            focusNode: _hourFocus,
            nextFocus: _minuteFocus,
            maxLength: 2,
            hint: '时',
            width: compact ? 28 : 36,
            dense: compact,
            onChanged: (_) => _emit(),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 2 : 4),
            child: Text(
              ':',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: compact ? 12 : 14,
                color: const Color(0xFF64748B),
              ),
            ),
          ),
          _DigitBox(
            controller: _minute,
            focusNode: _minuteFocus,
            prevFocus: _hourFocus,
            maxLength: 2,
            hint: '分',
            width: compact ? 28 : 36,
            dense: compact,
            onChanged: (_) => _emit(),
            onSubmitted: widget.onSubmitted,
          ),
        ],
      ),
    );
  }
}

class _DigitBox extends StatefulWidget {
  const _DigitBox({
    required this.controller,
    required this.focusNode,
    required this.maxLength,
    required this.hint,
    required this.onChanged,
    this.prevFocus,
    this.nextFocus,
    this.onSubmitted,
    this.width = 36,
    this.dense = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final FocusNode? prevFocus;
  final FocusNode? nextFocus;
  final VoidCallback? onSubmitted;
  final int maxLength;
  final String hint;
  final ValueChanged<String> onChanged;
  final double width;
  final bool dense;

  @override
  State<_DigitBox> createState() => _DigitBoxState();
}

class _DigitBoxState extends State<_DigitBox> {
  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_selectAllIfFocused);
  }

  @override
  void didUpdateWidget(covariant _DigitBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_selectAllIfFocused);
      widget.focusNode.addListener(_selectAllIfFocused);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_selectAllIfFocused);
    super.dispose();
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
    final text = widget.controller.text;
    final sel = widget.controller.selection;
    final atStart = !sel.isValid || sel.start <= 0;
    final atEnd = !sel.isValid || sel.end >= text.length;
    if (event.logicalKey == LogicalKeyboardKey.arrowRight && atEnd) {
      widget.nextFocus?.requestFocus();
      return widget.nextFocus == null ? KeyEventResult.ignored : KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft && atStart) {
      widget.prevFocus?.requestFocus();
      return widget.prevFocus == null ? KeyEventResult.ignored : KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final dense = widget.dense;
    return SizedBox(
      width: widget.width,
      child: Focus(
        onKeyEvent: _handleKey,
        child: TextField(
          controller: widget.controller,
          focusNode: widget.focusNode,
          keyboardType: TextInputType.number,
          textInputAction:
              widget.nextFocus == null ? TextInputAction.done : TextInputAction.next,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(widget.maxLength),
          ],
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: dense ? 12 : 13,
            height: dense ? 1.2 : null,
            color: const Color(0xFF0F172A),
          ),
          decoration: InputDecoration(
            isDense: true,
            hintText: widget.hint,
            hintStyle: TextStyle(
              fontSize: dense ? 11 : 12,
              color: const Color(0xFF94A3B8),
            ),
            border: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(vertical: dense ? 1 : 4),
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
