import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/stats_center.dart';
import 'package:teacher_time_manager/domain/services/stats_center_period.dart';
import 'package:teacher_time_manager/modules/stats/ui/stats_charts.dart';
import 'package:teacher_time_manager/modules/stats/ui/stats_format.dart';

class StatsDashboard extends StatefulWidget {
  const StatsDashboard({
    super.key,
    required this.bundle,
    required this.dimension,
    required this.period,
    required this.onDimension,
    required this.onPeriod,
    required this.onOpen,
    required this.onExport,
    required this.footer,
    required this.scrollController,
  });

  final StatsCenterBundle bundle;
  final StatsCenterDimension dimension;
  final StatsCenterPeriodKind period;
  final ValueChanged<StatsCenterDimension> onDimension;
  final ValueChanged<StatsCenterPeriodKind> onPeriod;
  final ValueChanged<StatsDetailTarget> onOpen;
  final VoidCallback onExport;
  final Widget footer;
  final ScrollController scrollController;

  @override
  State<StatsDashboard> createState() => _StatsDashboardState();
}

class _StatsDashboardState extends State<StatsDashboard> {
  var _series = StatsCenterSeries.income;
  var _rank = StatsRankKey.income;
  String? _institutionFilter;
  var _settledFilter = _SettledFilter.all;

  @override
  void didUpdateWidget(covariant StatsDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dimension != widget.dimension ||
        oldWidget.period != widget.period) {
      _institutionFilter = null;
      _settledFilter = _SettledFilter.all;
      _series = _defaultSeries(widget.dimension);
      _rank = widget.dimension == StatsCenterDimension.conversion
          ? StatsRankKey.conversion
          : StatsRankKey.income;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slice = widget.bundle.current;
    final metrics = _metrics(widget.bundle, widget.dimension);
    final shares = _shares(slice, widget.dimension);
    final parties = _ranked(_rankParties(slice, widget.dimension), _rank);
    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('统计中心', style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 4),
                  Text(
                    _subtitle(widget.dimension),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.tonal(
              onPressed: widget.onExport,
              child: const Text('导出数据包'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _Choice<StatsCenterDimension>(
              selected: widget.dimension,
              onChanged: widget.onDimension,
              items: const [
                (StatsCenterDimension.overview, '总览'),
                (StatsCenterDimension.institution, '机构统计'),
                (StatsCenterDimension.student, '学生统计'),
                (StatsCenterDimension.time, '课时与时间'),
                (StatsCenterDimension.conversion, '转化分析'),
              ],
            ),
            _Choice<StatsCenterPeriodKind>(
              selected: widget.period,
              onChanged: widget.onPeriod,
              items: const [
                (StatsCenterPeriodKind.week, '本周'),
                (StatsCenterPeriodKind.month, '本月'),
                (StatsCenterPeriodKind.year, '本年'),
                (StatsCenterPeriodKind.all, '全部'),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${slice.label} · 只统计已完成课程。次数、计入课时和实际时长分开计算。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (!widget.bundle.openInPeriod.none) ...[
          const SizedBox(height: 8),
          Text(
            '另有 ${widget.bundle.openInPeriod.sessions} 节已排未完成，未计入完成量。',
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 1100
                ? 4
                : constraints.maxWidth >= 720
                    ? 2
                    : 1;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final metric in metrics)
                  SizedBox(
                    width: width,
                    child: _MetricCard(
                      metric: metric,
                      onTap: () => widget.onOpen(metric.target),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final stacked = constraints.maxWidth < 980;
            final trend = _Panel(
              title: _trendTitle(widget.dimension),
              subtitle: '所选周期内的变化',
              trailing: _seriesMenu(),
              child: SizedBox(
                height: 220,
                child: slice.empty
                    ? const Center(child: Text('所选周期没有已完成课程'))
                    : StatsTrendChart(
                        points: trendPoints(slice.buckets, _series),
                        unit: seriesUnit(_series),
                      ),
              ),
            );
            final share = _Panel(
              title: _shareTitle(widget.dimension),
              subtitle: _shareBasis(slice, widget.dimension),
              child: StatsShareChart(
                parts: shares,
                center: _shareCenter(slice, widget.dimension),
                centerLabel: widget.period == StatsCenterPeriodKind.all
                    ? '全部'
                    : statsCenterPeriodKindLabel(widget.period),
                onSelect: (part) {
                  if (part.institution) {
                    widget.onOpen(
                      StatsDetailTarget.institution(part.id, part.label),
                    );
                  } else if (part.student) {
                    widget
                        .onOpen(StatsDetailTarget.student(part.id, part.label));
                  }
                },
              ),
            );
            if (stacked) {
              return Column(
                children: [trend, const SizedBox(height: 12), share],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: trend),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: share),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final stacked = constraints.maxWidth < 980;
            final children = [
              _Panel(
                title: _rankTitle(widget.dimension),
                subtitle: _rankSubtitle(_rank, widget.dimension),
                trailing: _rankMenu(),
                child: StatsRankBars(
                  rows: parties,
                  valueOf: (row) => _rankValue(row, _rank),
                  labelOf: (row) => _rankLabel(row, _rank),
                  onSelect: (row) => widget.onOpen(
                    _ranksStudents(widget.dimension)
                        ? StatsDetailTarget.student(row.id, row.name)
                        : StatsDetailTarget.institution(row.id, row.name),
                  ),
                ),
              ),
              _Panel(
                title: widget.dimension == StatsCenterDimension.conversion
                    ? '转化口径'
                    : '结算与未完成',
                subtitle: widget.dimension == StatsCenterDimension.conversion
                    ? '咨询和课顾没有采集记录'
                    : '已结算按薪资记录，未完成不计入实际',
                child: _sideFacts(slice, widget.bundle),
              ),
              _Panel(
                title: '时间分布',
                subtitle: '按实际上课时间',
                child: _timeFacts(slice.time),
              ),
            ];
            if (stacked) {
              return Column(
                children: [
                  for (final child in children) ...[
                    child,
                    const SizedBox(height: 12),
                  ],
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(child: children[i]),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        _Panel(
          title: _tableTitle(widget.dimension),
          subtitle: _tableSubtitle(widget.dimension),
          trailing: _tableFilters(slice),
          child: _table(slice),
        ),
        const SizedBox(height: 16),
        widget.footer,
      ],
    );
  }

  Widget _seriesMenu() {
    final choices = widget.dimension == StatsCenterDimension.conversion
        ? const [StatsCenterSeries.sessions, StatsCenterSeries.income]
        : const [
            StatsCenterSeries.income,
            StatsCenterSeries.countedHours,
            StatsCenterSeries.duration,
            StatsCenterSeries.sessions,
          ];
    return DropdownButton<StatsCenterSeries>(
      value: choices.contains(_series) ? _series : choices.first,
      underline: const SizedBox.shrink(),
      items: [
        for (final series in choices)
          DropdownMenuItem(value: series, child: Text(seriesLabel(series))),
      ],
      onChanged: (value) {
        if (value != null) setState(() => _series = value);
      },
    );
  }

  Widget _rankMenu() {
    return DropdownButton<StatsRankKey>(
      value: _rank,
      underline: const SizedBox.shrink(),
      items: const [
        DropdownMenuItem(value: StatsRankKey.income, child: Text('实际金额')),
        DropdownMenuItem(value: StatsRankKey.countedHours, child: Text('计入课时')),
        DropdownMenuItem(value: StatsRankKey.sessions, child: Text('授课次数')),
        DropdownMenuItem(value: StatsRankKey.conversion, child: Text('转化率')),
      ],
      onChanged: (value) {
        if (value != null) setState(() => _rank = value);
      },
    );
  }

  Widget? _tableFilters(StatsSlice slice) {
    final sessionTable = widget.dimension == StatsCenterDimension.overview ||
        widget.dimension == StatsCenterDimension.time;
    if (!sessionTable) return null;
    final names = {
      for (final line in slice.sessions)
        line.institutionId: line.institutionName,
    };
    return Wrap(
      spacing: 8,
      children: [
        DropdownButton<String?>(
          value:
              names.containsKey(_institutionFilter) ? _institutionFilter : null,
          hint: const Text('全部机构'),
          underline: const SizedBox.shrink(),
          items: [
            const DropdownMenuItem(value: null, child: Text('全部机构')),
            for (final entry in names.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: (value) => setState(() => _institutionFilter = value),
        ),
        DropdownButton<_SettledFilter>(
          value: _settledFilter,
          underline: const SizedBox.shrink(),
          items: const [
            DropdownMenuItem(value: _SettledFilter.all, child: Text('全部状态')),
            DropdownMenuItem(value: _SettledFilter.settled, child: Text('已结算')),
            DropdownMenuItem(value: _SettledFilter.open, child: Text('未结算')),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _settledFilter = value);
          },
        ),
      ],
    );
  }

  Widget _table(StatsSlice slice) {
    if (widget.dimension == StatsCenterDimension.institution ||
        widget.dimension == StatsCenterDimension.conversion) {
      return _partyTable(
        slice.institutions,
        institution: true,
        conversion: widget.dimension == StatsCenterDimension.conversion,
      );
    }
    if (widget.dimension == StatsCenterDimension.student) {
      return _partyTable(slice.students, institution: false, conversion: false);
    }
    final lines = [
      for (final line in slice.sessions)
        if (_institutionFilter == null ||
            line.institutionId == _institutionFilter)
          if (_settledFilter == _SettledFilter.all ||
              (_settledFilter == _SettledFilter.settled) == line.settled)
            line,
    ];
    if (lines.isEmpty) return const Text('暂无记课记录');
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        columns: const [
          DataColumn(label: Text('日期')),
          DataColumn(label: Text('学生')),
          DataColumn(label: Text('机构')),
          DataColumn(label: Text('时长')),
          DataColumn(label: Text('计入课时')),
          DataColumn(label: Text('计算金额')),
          DataColumn(label: Text('实际金额')),
          DataColumn(label: Text('结算')),
        ],
        rows: [
          for (final line in lines)
            DataRow(
              onSelectChanged: (_) => widget.onOpen(
                StatsDetailTarget.student(line.studentKey, line.studentName),
              ),
              cells: [
                DataCell(Text(line.date)),
                DataCell(Text(line.isNoShow
                    ? '${line.studentName} · 鸽子课'
                    : line.studentName)),
                DataCell(Text(line.institutionName)),
                DataCell(Text('${line.durationMinutes} 分')),
                DataCell(Text(formatHours(line.countedHours))),
                DataCell(Text(formatMoney(line.calculated))),
                DataCell(Text(formatMoney(line.adjusted))),
                DataCell(Text(line.settled ? '已结算' : '未结算')),
              ],
            ),
        ],
      ),
    );
  }

  Widget _partyTable(
    List<StatsPartyRow> rows, {
    required bool institution,
    required bool conversion,
  }) {
    if (rows.isEmpty) return const Text('暂无记录');
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        columns: [
          DataColumn(label: Text(institution ? '机构' : '学生')),
          if (!institution) const DataColumn(label: Text('机构')),
          const DataColumn(label: Text('学生数')),
          const DataColumn(label: Text('次数')),
          const DataColumn(label: Text('计入课时')),
          const DataColumn(label: Text('时长')),
          const DataColumn(label: Text('实际金额')),
          const DataColumn(label: Text('已结算')),
          const DataColumn(label: Text('未结算')),
          if (conversion) ...const [
            DataColumn(label: Text('试听人数')),
            DataColumn(label: Text('已转化')),
            DataColumn(label: Text('转化率')),
            DataColumn(label: Text('课顾')),
          ],
        ],
        rows: [
          for (final row in rows)
            DataRow(
              onSelectChanged: (_) => widget.onOpen(
                institution
                    ? StatsDetailTarget.institution(row.id, row.name)
                    : StatsDetailTarget.student(row.id, row.name),
              ),
              cells: [
                DataCell(Text(row.name)),
                if (!institution) DataCell(Text(row.institutionName)),
                DataCell(Text(institution ? '${row.studentCount}' : '1')),
                DataCell(Text('${row.sessions}')),
                DataCell(Text(formatHours(row.countedHours))),
                DataCell(Text(formatDuration(row.durationMinutes))),
                DataCell(Text(formatMoney(row.adjusted))),
                DataCell(Text(formatMoney(row.settled))),
                DataCell(Text(formatMoney(row.unsettled))),
                if (conversion) ...[
                  DataCell(Text('${row.trialPeople}')),
                  DataCell(Text('${row.convertedPeople}')),
                  DataCell(Text(formatRate(row.conversionRate))),
                  const DataCell(Text(StatsConversion.consultantUnavailable)),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _sideFacts(StatsSlice slice, StatsCenterBundle bundle) {
    final theme = Theme.of(context);
    if (widget.dimension == StatsCenterDimension.conversion) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('试听 ${slice.conversion.trialPeople} 人'),
          Text('已转化 ${slice.conversion.convertedPeople} 人'),
          Text('转化率 ${formatRate(slice.conversion.rate)}（已转化人数 ÷ 试听人数）'),
          const SizedBox(height: 8),
          Text('咨询人数：${StatsConversion.consultationUnavailable}'),
          Text('课顾：${StatsConversion.consultantUnavailable}'),
          const SizedBox(height: 8),
          Text(
            '下次预估不适用。已排课程不能推出转化率。',
            style: theme.textTheme.bodySmall,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('计算金额 ${formatMoney(slice.calculated)}'),
        Text('实际金额 ${formatMoney(slice.adjusted)}'),
        Text('已结算 ${formatMoney(slice.settled)}'),
        Text('未结算 ${formatMoney(slice.unsettled)}'),
        const SizedBox(height: 8),
        Text(bundle.openInPeriod.none
            ? '本周期暂无未完成的已排课程'
            : '未完成已排 ${bundle.openInPeriod.sessions} 节 · ${formatHours(bundle.openInPeriod.countedHours)} 课时'),
        Text(
          '下次：${forecastHeadline(bundle.forecast)}',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _timeFacts(StatsTimePortrait time) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('工作日 ${formatDuration(time.weekdayMinutes)}'),
        Text('周末 ${formatDuration(time.weekendMinutes)}'),
        Text(
            '平均单次 ${time.averageMinutes == null ? '—' : '${time.averageMinutes} 分钟'}'),
        const SizedBox(height: 8),
        Text('最忙时段 ${time.busiestLabel ?? '暂无'}'),
        Text(
          '平均单次不含鸽子课。课时按现有规则折算，试听默认按一半计入。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.metric, required this.onTap});

  final _Metric metric;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(metric.title)),
                  Icon(metric.icon, size: 18, color: theme.colorScheme.primary),
                ],
              ),
              const SizedBox(height: 8),
              Text(metric.value, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(metric.detail, style: theme.textTheme.bodySmall),
              Text(
                metric.delta,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: Theme.of(context).textTheme.titleMedium),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _Choice<T> extends StatelessWidget {
  const _Choice({
    required this.selected,
    required this.onChanged,
    required this.items,
  });

  final T selected;
  final ValueChanged<T> onChanged;
  final List<(T, String)> items;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        segments: [
          for (final item in items)
            ButtonSegment<T>(value: item.$1, label: Text(item.$2)),
        ],
        selected: {selected},
        onSelectionChanged: (value) => onChanged(value.first),
      ),
    );
  }
}

class _Metric {
  const _Metric({
    required this.title,
    required this.value,
    required this.detail,
    required this.delta,
    required this.icon,
    required this.target,
  });

  final String title;
  final String value;
  final String detail;
  final String delta;
  final IconData icon;
  final StatsDetailTarget target;
}

enum _SettledFilter { all, settled, open }

StatsCenterSeries _defaultSeries(StatsCenterDimension dimension) {
  return switch (dimension) {
    StatsCenterDimension.time => StatsCenterSeries.duration,
    StatsCenterDimension.conversion => StatsCenterSeries.sessions,
    _ => StatsCenterSeries.income,
  };
}

String _subtitle(StatsCenterDimension dimension) {
  return switch (dimension) {
    StatsCenterDimension.overview => '看见所选周期里已经完成的教学与收入',
    StatsCenterDimension.institution => '按机构查看学生、课时、时长和薪资',
    StatsCenterDimension.student => '按实际薪资比较授课贡献，不是对学生的评价',
    StatsCenterDimension.time => '次数、计入课时和实际上课时长分开计算',
    StatsCenterDimension.conversion => '只统计试听和已标记转化，不推测咨询来源',
  };
}

String _trendTitle(StatsCenterDimension dimension) {
  return switch (dimension) {
    StatsCenterDimension.institution => '机构变化',
    StatsCenterDimension.student => '学生贡献变化',
    StatsCenterDimension.time => '课时与时长',
    StatsCenterDimension.conversion => '试听次数变化',
    StatsCenterDimension.overview => '教学趋势',
  };
}

String _shareTitle(StatsCenterDimension dimension) {
  return switch (dimension) {
    StatsCenterDimension.student => '学生贡献分布',
    StatsCenterDimension.time => '工作日与周末',
    StatsCenterDimension.conversion => '各机构试听人数',
    _ => '机构构成',
  };
}

String _rankTitle(StatsCenterDimension dimension) {
  return switch (dimension) {
    StatsCenterDimension.institution => '机构排行',
    StatsCenterDimension.student => '学生贡献排行',
    StatsCenterDimension.conversion => '机构转化排行',
    _ => '学生排行',
  };
}

String _tableTitle(StatsCenterDimension dimension) {
  return switch (dimension) {
    StatsCenterDimension.institution => '机构明细',
    StatsCenterDimension.student => '学生明细',
    StatsCenterDimension.conversion => '资源转化明细',
    StatsCenterDimension.time => '授课明细',
    StatsCenterDimension.overview => '授课明细',
  };
}

String _tableSubtitle(StatsCenterDimension dimension) {
  return switch (dimension) {
    StatsCenterDimension.conversion => '转化率 = 已转化人数 ÷ 试听人数。课顾未挂到学生，统一显示未记录。',
    StatsCenterDimension.student => '一位学生跨机构上课时，这里合并贡献，机构表里分别计算。',
    StatsCenterDimension.institution => '未填写机构的课程单独列入未归属机构。',
    _ => '点一行可以查看该学生在当前筛选下的构成。',
  };
}

List<_Metric> _metrics(
    StatsCenterBundle bundle, StatsCenterDimension dimension) {
  final current = bundle.current;
  final previous = bundle.previous;
  StatsDetailTarget metric(StatsCenterSeries series) =>
      StatsDetailTarget.metric(series);
  String delta(num value, num? Function(StatsSlice slice) read) {
    return formatDelta(value, previous == null ? null : read(previous));
  }

  return switch (dimension) {
    StatsCenterDimension.overview => [
        _Metric(
          title: '实际金额',
          value: '¥ ${formatMoney(current.adjusted)}',
          detail:
              '计算 ${formatMoney(current.calculated)} · 已结算 ${formatMoney(current.settled)} · 未结算 ${formatMoney(current.unsettled)}',
          delta: delta(current.adjusted, (slice) => slice.adjusted),
          icon: Icons.payments_outlined,
          target: metric(StatsCenterSeries.income),
        ),
        _Metric(
          title: '授课次数',
          value: '${current.sessionsCount} 次',
          detail: '计入 ${formatHours(current.countedHours)} 课时',
          delta: delta(current.sessionsCount, (slice) => slice.sessionsCount),
          icon: Icons.event_available_outlined,
          target: metric(StatsCenterSeries.sessions),
        ),
        _Metric(
          title: '教学时长',
          value: formatDuration(current.durationMinutes),
          detail: current.time.averageMinutes == null
              ? '平均单次 —'
              : '平均单次 ${current.time.averageMinutes} 分钟',
          delta:
              delta(current.durationMinutes, (slice) => slice.durationMinutes),
          icon: Icons.schedule_outlined,
          target: metric(StatsCenterSeries.duration),
        ),
        _Metric(
          title: '学生数',
          value: '${current.studentCount} 人',
          detail: '${current.institutionCount} 个机构（含未归属）',
          delta: delta(current.studentCount, (slice) => slice.studentCount),
          icon: Icons.people_outline,
          target: metric(StatsCenterSeries.students),
        ),
      ],
    StatsCenterDimension.institution => [
        _Metric(
          title: '机构数',
          value: '${current.institutionCount} 个',
          detail: '未归属机构单独计算',
          delta: delta(
              current.institutionCount, (slice) => slice.institutionCount),
          icon: Icons.apartment_outlined,
          target: metric(StatsCenterSeries.institutions),
        ),
        _Metric(
          title: '计入课时',
          value: '${formatHours(current.countedHours)} 课时',
          detail: '${current.sessionsCount} 次',
          delta: delta(current.countedHours, (slice) => slice.countedHours),
          icon: Icons.menu_book_outlined,
          target: metric(StatsCenterSeries.countedHours),
        ),
        _Metric(
          title: '实际金额',
          value: '¥ ${formatMoney(current.adjusted)}',
          detail:
              '已结算 ${formatMoney(current.settled)} · 未结算 ${formatMoney(current.unsettled)}',
          delta: delta(current.adjusted, (slice) => slice.adjusted),
          icon: Icons.payments_outlined,
          target: metric(StatsCenterSeries.income),
        ),
        _Metric(
          title: '学生数',
          value: '${current.studentCount} 人',
          detail: '总人数已去重，机构内另算',
          delta: delta(current.studentCount, (slice) => slice.studentCount),
          icon: Icons.people_outline,
          target: metric(StatsCenterSeries.students),
        ),
      ],
    StatsCenterDimension.student => [
        _Metric(
          title: '学生数',
          value: '${current.studentCount} 人',
          detail: '按学生去重',
          delta: delta(current.studentCount, (slice) => slice.studentCount),
          icon: Icons.people_outline,
          target: metric(StatsCenterSeries.students),
        ),
        _Metric(
          title: '授课次数',
          value: '${current.sessionsCount} 次',
          detail: '${formatHours(current.countedHours)} 课时',
          delta: delta(current.sessionsCount, (slice) => slice.sessionsCount),
          icon: Icons.event_available_outlined,
          target: metric(StatsCenterSeries.sessions),
        ),
        _Metric(
          title: '实际金额',
          value: '¥ ${formatMoney(current.adjusted)}',
          detail: '排序默认按这项，不是综合评分',
          delta: delta(current.adjusted, (slice) => slice.adjusted),
          icon: Icons.payments_outlined,
          target: metric(StatsCenterSeries.income),
        ),
        _Metric(
          title: '人均实际金额',
          value: current.studentCount == 0
              ? '—'
              : '¥ ${formatMoney(current.adjusted / current.studentCount)}',
          detail: '实际金额 ÷ 学生数',
          delta: formatDelta(
            current.studentCount == 0
                ? 0
                : current.adjusted / current.studentCount,
            previous == null || previous.studentCount == 0
                ? (previous == null ? null : 0)
                : previous.adjusted / previous.studentCount,
          ),
          icon: Icons.person_outline,
          target: metric(StatsCenterSeries.income),
        ),
      ],
    StatsCenterDimension.time => [
        _Metric(
          title: '授课次数',
          value: '${current.sessionsCount} 次',
          detail: '含鸽子课，鸽子课不计时长',
          delta: delta(current.sessionsCount, (slice) => slice.sessionsCount),
          icon: Icons.event_available_outlined,
          target: metric(StatsCenterSeries.sessions),
        ),
        _Metric(
          title: '计入课时',
          value: '${formatHours(current.countedHours)} 课时',
          detail: '按现有课时规则折算',
          delta: delta(current.countedHours, (slice) => slice.countedHours),
          icon: Icons.menu_book_outlined,
          target: metric(StatsCenterSeries.countedHours),
        ),
        _Metric(
          title: '教学时长',
          value: formatDuration(current.durationMinutes),
          detail: '实际分钟数，不按课时折算',
          delta:
              delta(current.durationMinutes, (slice) => slice.durationMinutes),
          icon: Icons.schedule_outlined,
          target: metric(StatsCenterSeries.duration),
        ),
        _Metric(
          title: '平均单次',
          value: current.time.averageMinutes == null
              ? '—'
              : '${current.time.averageMinutes} 分钟',
          detail: '教学时长 ÷ 非鸽子课次数',
          delta: formatDelta(
            current.time.averageMinutes ?? 0,
            previous == null ? null : (previous.time.averageMinutes ?? 0),
          ),
          icon: Icons.timelapse_outlined,
          target: metric(StatsCenterSeries.duration),
        ),
      ],
    StatsCenterDimension.conversion => [
        _Metric(
          title: '试听人数',
          value: '${current.conversion.trialPeople} 人',
          detail: '本期试听学生，按人去重',
          delta: delta(
            current.conversion.trialPeople,
            (slice) => slice.conversion.trialPeople,
          ),
          icon: Icons.hearing_outlined,
          target: metric(StatsCenterSeries.conversion),
        ),
        _Metric(
          title: '已转化',
          value: '${current.conversion.convertedPeople} 人',
          detail: '试听记录里标记了转化为学生',
          delta: delta(
            current.conversion.convertedPeople,
            (slice) => slice.conversion.convertedPeople,
          ),
          icon: Icons.how_to_reg_outlined,
          target: metric(StatsCenterSeries.conversion),
        ),
        _Metric(
          title: '转化率',
          value: formatRate(current.conversion.rate),
          detail: '已转化人数 ÷ 试听人数',
          delta: current.conversion.rate == null
              ? '试听人数为 0，不能计算'
              : formatDelta(
                  current.conversion.rate! * 100,
                  previous?.conversion.rate == null
                      ? (previous == null ? null : 0)
                      : previous!.conversion.rate! * 100,
                ),
          icon: Icons.percent,
          target: metric(StatsCenterSeries.conversion),
        ),
        _Metric(
          title: '关联实际金额',
          value: '¥ ${formatMoney(current.conversion.linkedAdjusted)}',
          detail: '本期已转化学生的已完成课金额',
          delta: delta(
            current.conversion.linkedAdjusted,
            (slice) => slice.conversion.linkedAdjusted,
          ),
          icon: Icons.payments_outlined,
          target: metric(StatsCenterSeries.income),
        ),
      ],
  };
}

bool _ranksStudents(StatsCenterDimension dimension) {
  return dimension != StatsCenterDimension.institution &&
      dimension != StatsCenterDimension.conversion;
}

List<StatsPartyRow> _rankParties(
    StatsSlice slice, StatsCenterDimension dimension) {
  return _ranksStudents(dimension) ? slice.students : slice.institutions;
}

List<StatsPartyRow> _ranked(List<StatsPartyRow> rows, StatsRankKey key) {
  final copy = [...rows];
  copy.sort((a, b) {
    final compared = _rankValue(b, key).compareTo(_rankValue(a, key));
    return compared != 0 ? compared : a.name.compareTo(b.name);
  });
  return copy;
}

double _rankValue(StatsPartyRow row, StatsRankKey key) {
  return switch (key) {
    StatsRankKey.income => row.adjusted,
    StatsRankKey.countedHours => row.countedHours,
    StatsRankKey.sessions => row.sessions.toDouble(),
    StatsRankKey.conversion => row.conversionRate ?? -1,
  };
}

String _rankLabel(StatsPartyRow row, StatsRankKey key) {
  return switch (key) {
    StatsRankKey.income => '¥ ${formatMoney(row.adjusted)}',
    StatsRankKey.countedHours => '${formatHours(row.countedHours)} 课时',
    StatsRankKey.sessions => '${row.sessions} 次',
    StatsRankKey.conversion => formatRate(row.conversionRate),
  };
}

String _rankSubtitle(StatsRankKey key, StatsCenterDimension dimension) {
  final basis = switch (key) {
    StatsRankKey.income => '按实际金额',
    StatsRankKey.countedHours => '按计入课时',
    StatsRankKey.sessions => '按授课次数',
    StatsRankKey.conversion => '按转化率，试听为 0 的排在后面',
  };
  if (dimension == StatsCenterDimension.student && key == StatsRankKey.income) {
    return '$basis。这是授课贡献，不是对学生本人的评价';
  }
  return basis;
}

List<StatsSharePart> _shares(StatsSlice slice, StatsCenterDimension dimension) {
  if (dimension == StatsCenterDimension.time) {
    return [
      StatsSharePart(
        id: 'weekday',
        label: '工作日',
        value: slice.time.weekdayMinutes.toDouble(),
        valueLabel: formatDuration(slice.time.weekdayMinutes),
      ),
      StatsSharePart(
        id: 'weekend',
        label: '周末',
        value: slice.time.weekendMinutes.toDouble(),
        valueLabel: formatDuration(slice.time.weekendMinutes),
      ),
    ];
  }
  if (dimension == StatsCenterDimension.conversion) {
    return [
      for (final row in slice.institutions)
        if (row.trialPeople > 0)
          StatsSharePart(
            id: row.id,
            label: row.name,
            value: row.trialPeople.toDouble(),
            valueLabel: '${row.trialPeople} 人',
            institution: true,
          ),
    ];
  }
  final rows = dimension == StatsCenterDimension.student
      ? slice.students
      : slice.institutions;
  final useMoney = rows.any((row) => row.adjusted > 0);
  final parts = [
    for (final row in rows)
      StatsSharePart(
        id: row.id,
        label: row.name,
        value: useMoney ? row.adjusted : row.countedHours,
        valueLabel: useMoney
            ? '¥ ${formatMoney(row.adjusted)}'
            : '${formatHours(row.countedHours)} 课时',
        institution: dimension != StatsCenterDimension.student,
        student: dimension == StatsCenterDimension.student,
      ),
  ].where((part) => part.value > 0).toList();
  if (parts.length <= 5) return parts;
  final head = parts.take(4).toList();
  final rest = parts.skip(4).fold<double>(0, (sum, part) => sum + part.value);
  head.add(
    StatsSharePart(
      id: '',
      label: '其他',
      value: rest,
      valueLabel:
          useMoney ? '¥ ${formatMoney(rest)}' : '${formatHours(rest)} 课时',
    ),
  );
  return head;
}

String _shareBasis(StatsSlice slice, StatsCenterDimension dimension) {
  if (dimension == StatsCenterDimension.time) return '实际教学分钟';
  if (dimension == StatsCenterDimension.conversion) return '有试听记录的机构';
  final rows = dimension == StatsCenterDimension.student
      ? slice.students
      : slice.institutions;
  return rows.any((row) => row.adjusted > 0) ? '按实际金额' : '本期没有金额，按计入课时';
}

String _shareCenter(StatsSlice slice, StatsCenterDimension dimension) {
  return switch (dimension) {
    StatsCenterDimension.time => formatDuration(
        slice.time.weekdayMinutes + slice.time.weekendMinutes,
      ),
    StatsCenterDimension.conversion => '${slice.conversion.trialPeople}',
    StatsCenterDimension.student => '${slice.studentCount}',
    _ => slice.institutions.any((row) => row.adjusted > 0)
        ? formatMoney(slice.adjusted)
        : formatHours(slice.countedHours),
  };
}
