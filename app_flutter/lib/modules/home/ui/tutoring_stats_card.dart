import 'dart:async';
import 'package:flutter/gestures.dart';

import 'package:flutter/material.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/salary_framework/client_payroll.dart';
import 'package:teacher_time_manager/domain/salary_framework/salary_compute_coordinator.dart';
import 'package:teacher_time_manager/domain/services/tutoring_breakdown_format.dart';
import 'package:teacher_time_manager/domain/services/tutoring_dashboard_metrics.dart';
import 'package:teacher_time_manager/domain/services/tutoring_stats_period.dart';
import 'package:teacher_time_manager/modules/home/ui/agenda_interaction.dart';

enum _MetricCellId {
  projectedSalary,
  projectedHours,
  earnedSalary,
  earnedHours,
}

String _formatTutoringMoney(double value) {
  final sign = value < 0 ? '-' : '';
  final parts = value.abs().toStringAsFixed(2).split('.');
  final digits = parts[0];
  final grouped = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) grouped.write(',');
    grouped.write(digits[i]);
  }
  return '$sign¥ $grouped.${parts[1]}';
}

String _formatHourNumber(double value) {
  return value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
}

String _formatTutoringHours(double value) => '${_formatHourNumber(value)} 小时';

class TutoringStatsCard extends StatefulWidget {
  const TutoringStatsCard({
    super.key,
    required this.repo,
    required this.clock,
    this.reloadToken = 0,
    this.onOpenStats,
  });

  final AgendaRepository repo;
  final AppClock clock;
  final int reloadToken;
  final VoidCallback? onOpenStats;

  @override
  State<TutoringStatsCard> createState() => _TutoringStatsCardState();
}

class _TutoringStatsCardState extends State<TutoringStatsCard> {
  late final AgendaInterruptObserver _interrupt;
  late TutoringStatsPeriod _period;
  late List<int> _yearOptions;
  TutoringDashboardMetrics _metrics = TutoringDashboardMetrics.empty;
  var _hasMetrics = false;
  var _loading = false;
  var _updating = true;
  var _rollGeneration = 0;
  var _reloadSerial = 0;

  Timer? _hoverCloseTimer;
  Offset? _safeTriangleOrigin;
  Offset? _pointerPosition;
  final _popoverKey = GlobalKey();

  Rect? _bounds(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  bool _inSafeTriangle(Offset point) {
    final origin = _safeTriangleOrigin;
    final target = _bounds(_popoverKey);
    if (origin == null || target == null) return false;
    final edgeX = origin.dx >= target.right ? target.right : target.left;
    final a = Offset(edgeX, target.top - 8);
    final b = Offset(edgeX, target.bottom + 8);
    double cross(Offset x, Offset y, Offset z) =>
        (y.dx - x.dx) * (z.dy - x.dy) - (y.dy - x.dy) * (z.dx - x.dx);
    final area = cross(origin, a, b);
    if (area.abs() < 0.01) return false;
    final u = cross(origin, a, point) / area;
    final v = cross(origin, point, b) / area;
    return u >= 0 && v >= 0 && u + v <= 1;
  }

  void _cancelHoverClose() {
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = null;
    _safeTriangleOrigin = null;
  }

  void _scheduleHoverClose(Duration delay) {
    _hoverCloseTimer?.cancel();
    _hoverCloseTimer = Timer(delay, () {
      _cancelHoverClose();
      if (!mounted || _pinned != null) return;
      final point = _pointerPosition;
      _MetricCellId? next;
      if (point != null) {
        if (_bounds(_popoverKey)?.contains(point) ?? false) return;
        for (final id in _MetricCellId.values) {
          if (_bounds(_cellKeys[id]!)?.contains(point) ?? false) next = id;
        }
      }
      setState(() => _hovered = next);
      _syncOverlay();
    });
  }

  void _trackPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _dismissPopoverIfOutside(event.position);
      return;
    }
    if (event is! PointerHoverEvent && event is! PointerMoveEvent) return;
    _pointerPosition = event.position;
    if (_safeTriangleOrigin != null && !_inSafeTriangle(event.position)) {
      _safeTriangleOrigin = null;
      _scheduleHoverClose(const Duration(milliseconds: 120));
    }
  }

  _MetricCellId? _hovered;
  _MetricCellId? _pinned;
  final _expanded = <String>{};
  OverlayEntry? _overlay;
  OverlayEntry? _periodOverlay;
  final _periodAnchor = GlobalKey();
  final _cellKeys = <_MetricCellId, GlobalKey>{
    for (final id in _MetricCellId.values) id: GlobalKey(),
  };

  _MetricCellId? get _active => _pinned ?? _hovered;

  @override
  void initState() {
    super.initState();
    _interrupt = AgendaInterruptObserver(_dismissForInterrupt);
    WidgetsBinding.instance.addObserver(_interrupt);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_trackPointer);
    _period = defaultTutoringStatsPeriod(widget.clock.now());
    _yearOptions = buildTutoringYearOptions(widget.clock.now());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_reload());
    });
  }

  @override
  void didUpdateWidget(covariant TutoringStatsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadToken != widget.reloadToken ||
        !identical(oldWidget.repo.db, widget.repo.db)) {
      _reload(
        rollOnIncrease: oldWidget.reloadToken != widget.reloadToken &&
            identical(oldWidget.repo.db, widget.repo.db),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_interrupt);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_trackPointer);
    _removeOverlay();
    _removePeriodOverlay();
    super.dispose();
  }

  void _dismissForInterrupt() {
    _cancelHoverClose();
    _safeTriangleOrigin = null;
    _pointerPosition = null;
    _hovered = null;
    _pinned = null;
    _removeOverlay();
    _removePeriodOverlay();
    if (mounted) setState(() {});
  }

  void _dismissPopoverIfOutside(Offset point) {
    if (_active == null && _overlay == null) return;
    if (_bounds(_popoverKey)?.contains(point) ?? false) return;
    for (final key in _cellKeys.values) {
      if (_bounds(key)?.contains(point) ?? false) return;
    }
    _cancelHoverClose();
    _safeTriangleOrigin = null;
    _hovered = null;
    _pinned = null;
    _removeOverlay();
    if (mounted) setState(() {});
  }

  Future<void> _reload({bool rollOnIncrease = false}) async {
    final serial = ++_reloadSerial;
    final previousSalary = _metrics.earnedSalary;
    final previousHours = _metrics.earnedHours;
    final repo = widget.repo;
    final period = _period;
    if (mounted && _loading) setState(() => _updating = true);
    ClientPayroll.bind(repo.db);
    final payroll = SalaryComputeCoordinator.of(repo.db);
    if (!payroll.ledgerReady(repo.db)) {
      payroll.requestLedger(repo.db);
    }
    var metrics = await payroll.withDeferredReads(
      repo.db,
      () => buildTutoringDashboardMetrics(repo: repo, period: period),
    );
    if (payroll.busy) {
      try {
        await payroll.waitIdle();
      } on TimeoutException {
        if (!mounted || serial != _reloadSerial) return;
        setState(() {
          _metrics = metrics;
          _hasMetrics = true;
          _loading = false;
          _updating = false;
        });
        return;
      }
      if (!mounted || serial != _reloadSerial) return;
      metrics = await payroll.withDeferredReads(
        repo.db,
        () => buildTutoringDashboardMetrics(repo: repo, period: period),
      );
    }
    if (!mounted || serial != _reloadSerial) return;
    final grew = metrics.earnedSalary > previousSalary + 0.001 ||
        metrics.earnedHours > previousHours + 0.001;
    setState(() {
      _metrics = metrics;
      _hasMetrics = true;
      _loading = false;
      _updating = false;
      if (rollOnIncrease && grew) _rollGeneration++;
    });
    _syncOverlay();
  }

  void _setScope(TutoringStatsScope scope) {
    if (scope == _period.scope) return;
    _removePeriodOverlay();
    setState(() {
      _period =
          tutoringStatsPeriodForScope(scope: scope, now: widget.clock.now());
      _pinned = null;
      _hovered = null;
      _expanded.clear();
    });
    _reload();
  }

  void _setPeriodValue(String value) {
    if (value == _period.value || value.isEmpty) return;
    setState(() {
      _period = TutoringStatsPeriod(scope: _period.scope, value: value);
      _pinned = null;
      _hovered = null;
      _expanded.clear();
    });
    _reload();
  }

  void _removePeriodOverlay() {
    _periodOverlay?.remove();
    _periodOverlay = null;
  }

  void _showPeriodPicker() {
    _removePeriodOverlay();
    _removeOverlay();
    final overlay = Overlay.maybeOf(context);
    final box = _periodAnchor.currentContext?.findRenderObject() as RenderBox?;
    if (overlay == null || box == null) return;
    final origin = box.localToGlobal(Offset.zero);
    final size = box.size;
    final screen = MediaQuery.sizeOf(context);
    const width = 228.0;
    var left = origin.dx;
    if (left + width > screen.width - 8) left = screen.width - width - 8;
    if (left < 8) left = 8;
    final pickerHeight =
        _period.scope == TutoringStatsScope.month ? 248.0 : 220.0;
    var top = origin.dy + size.height + 6;
    if (top + pickerHeight > screen.height - 8) {
      top = origin.dy - pickerHeight - 6;
    }
    if (top < 8) top = 8;

    _periodOverlay = OverlayEntry(
      builder: (context) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _removePeriodOverlay,
            ),
          ),
          Positioned(
            left: left,
            top: top,
            width: width,
            child: Material(
              color: Colors.transparent,
              child: _PeriodPickerPanel(
                period: _period,
                yearOptions: _yearOptions,
                onSelect: (value) {
                  _removePeriodOverlay();
                  _setPeriodValue(value);
                },
              ),
            ),
          ),
        ],
      ),
    );
    overlay.insert(_periodOverlay!);
  }

  void _onCellEnter(_MetricCellId id) {
    final point = _pointerPosition;
    if (_hovered != id && point != null && _inSafeTriangle(point)) return;
    _cancelHoverClose();
    setState(() => _hovered = id);
    _syncOverlay();
  }

  void _onCellExit() {
    if (_pinned != null) return;
    _safeTriangleOrigin = _pointerPosition;
    _scheduleHoverClose(const Duration(milliseconds: 800));
  }

  void _onCellTap(_MetricCellId id) {
    _cancelHoverClose();
    setState(() {
      _pinned = _pinned == id ? null : id;
      if (_pinned != null) _hovered = id;
      _expanded.clear();
    });
    _syncOverlay();
  }

  void _removeOverlay() {
    _cancelHoverClose();
    _overlay?.remove();
    _overlay = null;
  }

  void _syncOverlay() {
    final id = _active;
    if (id == null) {
      _removeOverlay();
      return;
    }
    _removeOverlay();
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    _overlay = OverlayEntry(builder: (context) => _buildPopover(id));
    overlay.insert(_overlay!);
  }

  _MetricSpec _spec(_MetricCellId id) {
    final prefix = _period.scope == TutoringStatsScope.year ? '年' : '月';
    return switch (id) {
      _MetricCellId.projectedSalary => _MetricSpec(
          id: id,
          label: '总额预估',
          value: !_hasMetrics
              ? '—'
              : _metrics.projectionWarnings.isEmpty
                  ? _formatTutoringMoney(_metrics.projectedSalary)
                  : '预估不完整',
          mode: TutoringBreakdownMode.salary,
          rows: _metrics.projectedSalaryBreakdown,
          groups: _metrics.projectedSalaryBreakdownByInstitution,
        ),
      _MetricCellId.projectedHours => _MetricSpec(
          id: id,
          label: '$prefix总课时',
          value: _hasMetrics
              ? '${_metrics.projectedHours.toStringAsFixed(2)} 时'
              : '—',
          mode: TutoringBreakdownMode.hours,
          rows: _metrics.projectedHoursBreakdown,
          groups: _metrics.projectedHoursBreakdownByInstitution,
        ),
      _MetricCellId.earnedSalary => _MetricSpec(
          id: id,
          label: '已上总额',
          value: _hasMetrics ? _formatTutoringMoney(_metrics.earnedSalary) : '—',
          mode: TutoringBreakdownMode.salary,
          rows: _metrics.earnedSalaryBreakdown,
          groups: _metrics.earnedSalaryBreakdownByInstitution,
        ),
      _MetricCellId.earnedHours => _MetricSpec(
          id: id,
          label: '已上课时',
          value: _hasMetrics ? _formatTutoringHours(_metrics.earnedHours) : '—',
          mode: TutoringBreakdownMode.hours,
          rows: _metrics.earnedHoursBreakdown,
          groups: _metrics.earnedHoursBreakdownByInstitution,
        ),
    };
  }

  Widget _buildPopover(_MetricCellId id) {
    final spec = _spec(id);
    final institutions = buildInstitutionBreakdownViews(
      spec.groups,
      spec.mode,
      _metrics.currency,
    );
    final fallback =
        buildBreakdownLines(spec.rows, spec.mode, _metrics.currency);
    final hoursSpec = id == _MetricCellId.earnedSalary
        ? _spec(_MetricCellId.projectedHours)
        : null;
    final box = _cellKeys[id]?.currentContext?.findRenderObject() as RenderBox?;
    final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final size = box?.size ?? Size.zero;
    final screen = MediaQuery.sizeOf(context);
    const popoverWidth = 320.0;
    var left = origin.dx - popoverWidth - 8;
    if (left < 8) {
      left = (origin.dx + size.width + 8)
          .clamp(8.0, screen.width - popoverWidth - 8);
    }
    var top = origin.dy.clamp(8.0, screen.height - 220);

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: popoverWidth,
          child: Material(
            color: Colors.transparent,
            child: MouseRegion(
              key: _popoverKey,
              onEnter: (_) {
                _cancelHoverClose();
                setState(() => _hovered = id);
              },
              onExit: (_) =>
                  _scheduleHoverClose(const Duration(milliseconds: 120)),
              child: _MetricPopover(
                title: '${spec.label}明细',
                pinned: _pinned == id,
                institutions: institutions,
                fallbackLines: fallback,
                expanded: _expanded,
                onToggle: (institutionId) {
                  setState(() {
                    final key = '${id.name}:$institutionId';
                    if (_expanded.contains(key)) {
                      _expanded.remove(key);
                    } else {
                      _expanded.add(key);
                    }
                  });
                  _syncOverlay();
                },
                expandKey: (institutionId) => '${id.name}:$institutionId',
                hoursFooter: hoursSpec == null
                    ? null
                    : _ProjectedHoursDetail(
                        spec: hoursSpec,
                        currency: _metrics.currency,
                        sectionOpen: _expanded.contains('projected-hours'),
                        onToggleSection: () {
                          setState(() {
                            if (_expanded.contains('projected-hours')) {
                              _expanded.remove('projected-hours');
                            } else {
                              _expanded.add('projected-hours');
                            }
                          });
                          _syncOverlay();
                        },
                        expanded: _expanded,
                        onToggleGroup: (institutionId) {
                          setState(() {
                            final key = 'projected-hours:$institutionId';
                            if (_expanded.contains(key)) {
                              _expanded.remove(key);
                            } else {
                              _expanded.add(key);
                            }
                          });
                          _syncOverlay();
                        },
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(
            period: _period,
            periodAnchorKey: _periodAnchor,
            loading: _loading,
            onScope: _setScope,
            onPickPeriod: _showPeriodPicker,
            onRefresh: _reload,
          ),
          const SizedBox(height: 8),
          if (_metrics.projectionWarnings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                onTap: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                          title: const Text('部分待上课程无法估算'),
                          content: SingleChildScrollView(
                              child: Text(
                                  '已上薪资保留，月总预估暂不完整。请在机构规则中检查年级价格及生效日期。\n\n${_metrics.projectionWarnings.join('\n\n')}')),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('关闭'))
                          ],
                        )),
                child: Text('部分待上课程无法估算，点击查看原因',
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            ),
          Opacity(
            opacity: _loading ? 0.55 : 1,
            child: IgnorePointer(
              ignoring: _loading,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SalaryFigure(
                    key: _cellKeys[_MetricCellId.earnedSalary],
                    spec: _spec(_MetricCellId.earnedSalary),
                    hero: true,
                    updating: _updating,
                    rollValue: _hasMetrics ? _metrics.earnedSalary : null,
                    rollGeneration: _rollGeneration,
                    rollFormat: _hasMetrics ? _formatTutoringMoney : null,
                    onEnter: () => _onCellEnter(_MetricCellId.earnedSalary),
                    onExit: _onCellExit,
                    onTap: () => _onCellTap(_MetricCellId.earnedSalary),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _hasMetrics
                        ? '待上预估 ${_formatTutoringMoney(_metrics.pendingEstimateSalary)}  ·  预计奖励 ${_formatTutoringMoney(_metrics.expectedRewardSalary)}  ·  预计总薪资 ${_formatTutoringMoney(_metrics.expectedTotalSalary)}'
                        : '待上预估 —  ·  预计奖励 —  ·  预计总薪资 —',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 20),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _SalaryFigure(
                          key: _cellKeys[_MetricCellId.earnedHours],
                          spec: _spec(_MetricCellId.earnedHours),
                          rollValue: _hasMetrics ? _metrics.earnedHours : null,
                          rollGeneration: _rollGeneration,
                          rollFormat: _hasMetrics ? _formatHourNumber : null,
                          rollSuffix: _hasMetrics ? '小时' : null,
                          onEnter: () =>
                              _onCellEnter(_MetricCellId.earnedHours),
                          onExit: _onCellExit,
                          onTap: () => _onCellTap(_MetricCellId.earnedHours),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SalaryFigure(
                          key: _cellKeys[_MetricCellId.projectedSalary],
                          spec: _spec(_MetricCellId.projectedSalary),
                          onEnter: () =>
                              _onCellEnter(_MetricCellId.projectedSalary),
                          onExit: _onCellExit,
                          onTap: () =>
                              _onCellTap(_MetricCellId.projectedSalary),
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      onTap: widget.onOpenStats,
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: Text(
                          '查看课酬明细  ›',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricSpec {
  const _MetricSpec({
    required this.id,
    required this.label,
    required this.value,
    required this.mode,
    required this.rows,
    required this.groups,
  });

  final _MetricCellId id;
  final String label;
  final String value;
  final TutoringBreakdownMode mode;
  final List<TutoringGradeBreakdownRow> rows;
  final List<TutoringInstitutionBreakdownGroup> groups;
}

class _Header extends StatelessWidget {
  const _Header({
    required this.period,
    required this.periodAnchorKey,
    required this.loading,
    required this.onScope,
    required this.onPickPeriod,
    required this.onRefresh,
  });

  final TutoringStatsPeriod period;
  final Key periodAnchorKey;
  final bool loading;
  final ValueChanged<TutoringStatsScope> onScope;
  final VoidCallback onPickPeriod;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final periodLabel = period.scope == TutoringStatsScope.year
        ? '${period.value} 年'
        : period.value;
    return Row(
      children: [
        IconButton(
          tooltip: '刷新薪资统计',
          onPressed: loading ? null : onRefresh,
          icon: const Icon(Icons.refresh, size: 18),
          visualDensity: VisualDensity.compact,
        ),
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ScopeBtn(
                label: '月',
                active: period.scope == TutoringStatsScope.month,
                onTap: () => onScope(TutoringStatsScope.month),
              ),
              _ScopeBtn(
                label: '年',
                active: period.scope == TutoringStatsScope.year,
                onTap: () => onScope(TutoringStatsScope.year),
              ),
            ],
          ),
        ),
        const Spacer(),
        InkWell(
          key: periodAnchorKey,
          onTap: onPickPeriod,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: const Color(0xFFD5E3DE)),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  periodLabel,
                  style:
                      const TextStyle(fontSize: 11, color: Color(0xFF134E4A)),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.expand_more,
                    size: 14, color: Color(0xFF134E4A)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ScopeBtn extends StatelessWidget {
  const _ScopeBtn({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? const Color(0xFFDCE8E4) : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: active ? const Color(0xFF134E4A) : const Color(0xFF64748B),
            ),
          ),
        ),
      ),
    );
  }
}

class _PeriodPickerPanel extends StatefulWidget {
  const _PeriodPickerPanel({
    required this.period,
    required this.yearOptions,
    required this.onSelect,
  });

  final TutoringStatsPeriod period;
  final List<int> yearOptions;
  final ValueChanged<String> onSelect;

  @override
  State<_PeriodPickerPanel> createState() => _PeriodPickerPanelState();
}

class _PeriodPickerPanelState extends State<_PeriodPickerPanel> {
  late int _year;

  @override
  void initState() {
    super.initState();
    final bounds = resolveTutoringStatsBounds(widget.period);
    _year = bounds.start.year;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD5E3DE)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x220F172A),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: widget.period.scope == TutoringStatsScope.month
          ? _monthGrid()
          : _yearList(),
    );
  }

  Widget _monthGrid() {
    final selectedMonth = widget.period.scope == TutoringStatsScope.month
        ? resolveTutoringStatsBounds(widget.period).start.month
        : 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _year -= 1),
              icon: const Icon(Icons.chevron_left, size: 18),
            ),
            Expanded(
              child: Text(
                '$_year 年',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF134E4A),
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _year += 1),
              icon: const Icon(Icons.chevron_right, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 1.8,
          children: [
            for (var month = 1; month <= 12; month++)
              _PickerChip(
                label: '$month 月',
                selected: _year ==
                        resolveTutoringStatsBounds(widget.period).start.year &&
                    month == selectedMonth,
                onTap: () => widget.onSelect(
                  '$_year-${month.toString().padLeft(2, '0')}',
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _yearList() {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 200),
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final year in widget.yearOptions)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _PickerChip(
                label: '$year 年',
                selected: year.toString() == widget.period.value,
                onTap: () => widget.onSelect('$year'),
              ),
            ),
        ],
      ),
    );
  }
}

class _PickerChip extends StatelessWidget {
  const _PickerChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFDCE8E4) : const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color:
                  selected ? const Color(0xFF134E4A) : const Color(0xFF334155),
            ),
          ),
        ),
      ),
    );
  }
}

class _SalaryFigure extends StatelessWidget {
  const _SalaryFigure({
    super.key,
    required this.spec,
    this.hero = false,
    this.updating = false,
    this.rollValue,
    this.rollGeneration = 0,
    this.rollFormat,
    this.rollSuffix,
    required this.onEnter,
    required this.onExit,
    required this.onTap,
  });

  final _MetricSpec spec;
  final bool hero;
  final bool updating;
  final double? rollValue;
  final int rollGeneration;
  final String Function(double value)? rollFormat;
  final String? rollSuffix;
  final VoidCallback onEnter;
  final VoidCallback onExit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final incomplete = spec.value == '预估不完整';
    final labelStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w400,
      height: 1.2,
      color: hero ? const Color(0xFF6B9482) : const Color(0xFF98A2AB),
    );
    final valueStyle = hero
        ? const TextStyle(
            fontSize: 40,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1A1A1A),
            height: 1.15,
          )
        : TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w500,
            height: 1.25,
            color: incomplete
                ? Theme.of(context).colorScheme.error
                : const Color(0xFF1A1A1A),
          );
    return MouseRegion(
      onEnter: (_) => onEnter(),
      onExit: (_) => onExit(),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              hero
                  ? _heroLabel(labelStyle)
                  : Text(
                      spec.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
                    ),
              SizedBox(height: hero ? 4 : 6),
              hero
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: _figureValue(valueStyle),
                    )
                  : _figureValue(valueStyle),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heroLabel(TextStyle labelStyle) {
    return Row(
      children: [
        Expanded(
          child: Text(
            spec.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: labelStyle,
          ),
        ),
      ],
    );
  }

  Widget _figureValue(TextStyle valueStyle) {
    final format = rollFormat;
    final value = rollValue;
    if (format == null || value == null) {
      return _SecondaryValue(value: spec.value, style: valueStyle);
    }
    return _RollingValue(
      value: value,
      generation: rollGeneration,
      format: format,
      style: valueStyle,
      suffix: rollSuffix,
      suffixStyle: rollSuffix == null
          ? null
          : valueStyle.copyWith(fontSize: 11, fontWeight: FontWeight.w400),
    );
  }
}

class _SecondaryValue extends StatelessWidget {
  const _SecondaryValue({required this.value, required this.style});

  final String value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    const unit = '小时';
    if (!value.endsWith(unit)) {
      return Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return Text.rich(
      TextSpan(
        text: value.substring(0, value.length - unit.length),
        style: style,
        children: [
          TextSpan(
            text: unit,
            style: style.copyWith(fontSize: 11, fontWeight: FontWeight.w400),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _RollingValue extends StatefulWidget {
  const _RollingValue({
    required this.value,
    required this.generation,
    required this.format,
    required this.style,
    this.suffix,
    this.suffixStyle,
  });

  final double value;
  final int generation;
  final String Function(double value) format;
  final TextStyle style;
  final String? suffix;
  final TextStyle? suffixStyle;

  @override
  State<_RollingValue> createState() => _RollingValueState();
}

class _RollingValueState extends State<_RollingValue>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late double _settled;
  late double _fromValue;

  @override
  void initState() {
    super.initState();
    _settled = widget.value;
    _fromValue = widget.value;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
  }

  @override
  void didUpdateWidget(covariant _RollingValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    final increased = widget.value > _settled + 0.001;
    if (widget.generation != oldWidget.generation && increased) {
      _fromValue = _settled;
      _settled = widget.value;
      _controller.forward(from: 0);
      return;
    }
    if ((widget.value - _settled).abs() > 0.001) {
      _controller.stop();
      setState(() {
        _fromValue = widget.value;
        _settled = widget.value;
      });
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final rolling = _controller.isAnimating;
        final t =
            rolling ? Curves.easeOutCubic.transform(_controller.value) : 1.0;
        final shown =
            rolling ? _fromValue + (_settled - _fromValue) * t : _settled;
        final text = widget.format(shown);
        final suffix = widget.suffix;
        if (suffix == null) {
          return Text(text, maxLines: 1, style: widget.style);
        }
        return Text.rich(
          TextSpan(
            text: '$text ',
            style: widget.style,
            children: [
              TextSpan(text: suffix, style: widget.suffixStyle ?? widget.style),
            ],
          ),
          maxLines: 1,
        );
      },
    );
  }
}

class _ProjectedHoursDetail extends StatelessWidget {
  const _ProjectedHoursDetail({
    required this.spec,
    required this.currency,
    required this.sectionOpen,
    required this.onToggleSection,
    required this.expanded,
    required this.onToggleGroup,
  });

  final _MetricSpec spec;
  final String currency;
  final bool sectionOpen;
  final VoidCallback onToggleSection;
  final Set<String> expanded;
  final ValueChanged<String> onToggleGroup;

  @override
  Widget build(BuildContext context) {
    final institutions =
        buildInstitutionBreakdownViews(spec.groups, spec.mode, currency);
    final fallback = buildBreakdownLines(spec.rows, spec.mode, currency);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 16),
        InkWell(
          onTap: onToggleSection,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    spec.label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF475569),
                    ),
                  ),
                ),
                Text(
                  spec.value,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                Icon(
                  sectionOpen ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                  color: const Color(0xFF64748B),
                ),
              ],
            ),
          ),
        ),
        if (sectionOpen) ...[
          const SizedBox(height: 4),
          if (institutions.isNotEmpty)
            for (final group in institutions)
              _InstitutionGroup(
                group: group,
                expanded:
                    expanded.contains('projected-hours:${group.institutionId}'),
                onToggle: () => onToggleGroup(group.institutionId),
              )
          else if (fallback.isNotEmpty)
            for (final line in fallback) _LineRow(line: line)
          else
            const Text(
              '暂无明细',
              style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
            ),
        ],
      ],
    );
  }
}

class _MetricPopover extends StatelessWidget {
  const _MetricPopover({
    required this.title,
    required this.pinned,
    required this.institutions,
    required this.fallbackLines,
    required this.expanded,
    required this.onToggle,
    required this.expandKey,
    this.hoursFooter,
  });

  final String title;
  final bool pinned;
  final List<InstitutionBreakdownView> institutions;
  final List<BreakdownLine> fallbackLines;
  final Set<String> expanded;
  final ValueChanged<String> onToggle;
  final String Function(String institutionId) expandKey;
  final Widget? hoursFooter;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: hoursFooter == null ? 320 : 420),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE9D5FF)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2E0F172A),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF6D28D9),
                  ),
                ),
              ),
              if (pinned)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDE9FE),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    '已固定',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF5B21B6),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            '按机构分类，点击转化奖励查看学生明细',
            style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 6),
          Flexible(
            child: institutions.isNotEmpty
                ? ListView(
                    shrinkWrap: true,
                    children: [
                      for (final group in institutions)
                        _InstitutionGroup(
                          group: group,
                          expanded:
                              expanded.contains(expandKey(group.institutionId)),
                          onToggle: () => onToggle(group.institutionId),
                        ),
                    ],
                  )
                : fallbackLines.isNotEmpty
                    ? ListView(
                        shrinkWrap: true,
                        children: [
                          for (final line in fallbackLines)
                            _LineRow(line: line),
                        ],
                      )
                    : const Text(
                        '暂无明细',
                        style:
                            TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                      ),
          ),
          if (hoursFooter != null) hoursFooter!,
        ],
      ),
    );
  }
}

class _InstitutionGroup extends StatelessWidget {
  const _InstitutionGroup({
    required this.group,
    required this.expanded,
    required this.onToggle,
  });

  final InstitutionBreakdownView group;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF5FF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFEDE9FE)),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
              child: Row(
                children: [
                  Text(
                    expanded ? '▾' : '▸',
                    style:
                        const TextStyle(color: Color(0xFF7C3AED), fontSize: 12),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      group.institutionName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF5B21B6),
                      ),
                    ),
                  ),
                  Text(
                    group.totalValue,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(22, 4, 8, 8),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                    top: BorderSide(
                        color: Color(0xFFE9D5FF), style: BorderStyle.solid)),
              ),
              child: Column(
                children: [
                  for (final line in group.gradeLines) _LineRow(line: line),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({required this.line});

  final BreakdownLine line;

  @override
  Widget build(BuildContext context) {
    if (line.rewardDetails.isNotEmpty) {
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        dense: true,
        title: Text('${line.label == '任务薪资' ? '查看明细' : '查看学生'} · ${line.label} · ${line.rewardDetails.length}笔',
            style: const TextStyle(fontSize: 11, color: Color(0xFF6D28D9))),
        trailing: Text(line.value,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        children: [
          for (final detail in line.rewardDetails)
            Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(8),
                color: const Color(0xFFF5F3FF),
                child: Text(detail, style: const TextStyle(fontSize: 11)))
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              line.label,
              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
            ),
          ),
          Text(
            line.value,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF334155),
            ),
          ),
        ],
      ),
    );
  }
}
