import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/stats_center.dart';
import 'package:teacher_time_manager/domain/services/stats_center_period.dart';
import 'package:teacher_time_manager/domain/services/stats_center_service.dart';
import 'package:teacher_time_manager/modules/stats/ui/stats_charts.dart';
import 'package:teacher_time_manager/modules/stats/ui/stats_format.dart';

class StatsDetailView extends StatefulWidget {
  const StatsDetailView({
    super.key,
    required this.bundle,
    required this.target,
    required this.onBack,
  });

  final StatsCenterBundle bundle;
  final StatsDetailTarget target;
  final VoidCallback onBack;

  @override
  State<StatsDetailView> createState() => _StatsDetailViewState();
}

class _StatsDetailViewState extends State<StatsDetailView> {
  final _open = <String>{'current'};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bundle = widget.bundle;
    final series = widget.target.series ?? StatsCenterSeries.income;
    final points = historyPoints(bundle: bundle, series: series);
    final headline = _headline(bundle.current, series);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: widget.onBack,
            icon: const Icon(Icons.arrow_back),
            label: const Text('返回统计中心'),
          ),
        ),
        Text(_title(), style: theme.textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text(
          '${bundle.current.label} · ${statsCenterPeriodKindLabel(bundle.kind)}',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('本次 $headline', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  _forecastNote(series, bundle.forecast),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 220,
                  child: points.isEmpty
                      ? const Center(child: Text('没有可追溯的历史记录'))
                      : StatsTrendChart(
                          points: points, unit: seriesUnit(series)),
                ),
                const SizedBox(height: 8),
                Text(
                  bundle.kind == StatsCenterPeriodKind.all
                      ? '折线是有记录的年份。虚线只在能按已排课程计算时出现。'
                      : '实线是已完成记录，虚线是下一周期已排课程汇总，不是趋势预测。',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final current = _periodCard(
              keyName: 'current',
              title: '本次 · ${bundle.current.label}',
              slice: bundle.current,
              series: series,
            );
            final history = _historyCard(bundle, series);
            if (constraints.maxWidth < 900) {
              return Column(
                children: [current, const SizedBox(height: 12), history],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: current),
                const SizedBox(width: 12),
                Expanded(child: history),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _historyCard(StatsCenterBundle bundle, StatsCenterSeries series) {
    final entries = <(String, String, StatsSlice)>[
      if (bundle.previous != null)
        ('previous', '上次 · ${bundle.previous!.label}', bundle.previous!),
      for (var i = 0; i < bundle.history.length; i++)
        ('h$i', bundle.history[i].label, bundle.history[i]),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('历史记录', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              entries.isEmpty ? '没有更早的已完成记录' : '只列出实际有课的周期',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            if (bundle.previous != null && bundle.previous!.empty)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('上次没有已完成课程'),
              ),
            for (final entry in entries)
              if (!(entry.$1 == 'previous' && entry.$3.empty))
                _sliceTile(entry.$1, entry.$2, entry.$3, series),
            const Divider(),
            Text('下次', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(bundle.forecast.label),
            Text(_forecastNote(series, bundle.forecast)),
            if (statsForecastApplies(series) && !bundle.forecast.none)
              ..._lines(bundle.forecast.lines),
          ],
        ),
      ),
    );
  }

  Widget _periodCard({
    required String keyName,
    required String title,
    required StatsSlice slice,
    required StatsCenterSeries series,
  }) {
    final parts = widget.target.kind == StatsDetailKind.student
        ? const <StatsPartyRow>[]
        : widget.target.kind == StatsDetailKind.institution
            ? slice.students
            : slice.institutions;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(_headline(slice, series)),
            if (slice.empty) const Text('这一期没有已完成课程'),
            if (parts.isNotEmpty) ...[
              const SizedBox(height: 8),
              StatsRankBars(
                rows: parts,
                valueOf: (row) => _partyValue(row, series),
                labelOf: (row) => _partyLabel(row, series),
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() {
                  _open.contains(keyName)
                      ? _open.remove(keyName)
                      : _open.add(keyName);
                }),
                child: Text(_open.contains(keyName) ? '收起课次' : '查看课次'),
              ),
            ),
            if (_open.contains(keyName)) ..._lines(slice.sessions),
          ],
        ),
      ),
    );
  }

  Widget _sliceTile(
    String keyName,
    String title,
    StatsSlice slice,
    StatsCenterSeries series,
  ) {
    final open = _open.contains(keyName);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: Text(_headline(slice, series)),
          trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
          onTap: () => setState(() {
            open ? _open.remove(keyName) : _open.add(keyName);
          }),
        ),
        if (open) ..._lines(slice.sessions),
      ],
    );
  }

  List<Widget> _lines(List<StatsSessionLine> lines) {
    if (lines.isEmpty) return const [Text('没有课次')];
    final shown = lines.take(30);
    return [
      for (final line in shown)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              SizedBox(width: 96, child: Text(line.date)),
              Expanded(
                child: Text(
                  '${line.isNoShow ? '${line.studentName} · 鸽子课' : line.studentName} · ${line.institutionName}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                line.salaryKnown
                    ? '${line.durationMinutes} 分 · ¥ ${formatMoney(line.adjusted)}'
                    : '${line.durationMinutes} 分 · 无法计算',
              ),
            ],
          ),
        ),
      if (lines.length > 30) Text('还有 ${lines.length - 30} 节，返回明细表可继续查看'),
    ];
  }

  String _title() {
    final target = widget.target;
    if (target.title != null && target.title!.isNotEmpty) return target.title!;
    return seriesLabel(target.series ?? StatsCenterSeries.income);
  }

  String _headline(StatsSlice slice, StatsCenterSeries series) {
    if (series == StatsCenterSeries.conversion) {
      return '试听 ${slice.conversion.trialPeople} 人 · 已转化 ${slice.conversion.convertedPeople} 人 · ${formatRate(slice.conversion.rate)}';
    }
    final value = statsSeriesValue(slice, series);
    if (series == StatsCenterSeries.income) return '¥ ${formatMoney(value)}';
    if (series == StatsCenterSeries.duration) {
      return formatDuration(slice.durationMinutes);
    }
    return '${formatCount(value)} ${seriesUnit(series)}';
  }

  String _forecastNote(StatsCenterSeries series, StatsBookedSummary booked) {
    if (!statsForecastApplies(series)) {
      return series == StatsCenterSeries.conversion
          ? '转化率不适用预估。已排课程里没有咨询和报名结果。'
          : '不适用预估。已排课程只能说明接下来有课的对象，不能当作${seriesLabel(series)}的预测。已排学生 ${booked.bookedStudents} 人。';
    }
    if (booked.none) return '${booked.label}：暂无已排课程';
    final hours =
        '${booked.sessions} 节 · ${formatHours(booked.countedHours)} 课时 · ${formatDuration(booked.durationMinutes)}';
    return '${booked.label}：$hours。金额 ${forecastHeadline(booked)}。口径是已排课程汇总。';
  }
}

double _partyValue(StatsPartyRow row, StatsCenterSeries series) {
  return switch (series) {
    StatsCenterSeries.income => row.adjusted,
    StatsCenterSeries.sessions => row.sessions.toDouble(),
    StatsCenterSeries.countedHours => row.countedHours,
    StatsCenterSeries.duration => row.durationMinutes / 60,
    StatsCenterSeries.students => row.studentCount.toDouble(),
    StatsCenterSeries.institutions => row.studentCount.toDouble(),
    StatsCenterSeries.conversion => (row.conversionRate ?? 0) * 100,
  };
}

String _partyLabel(StatsPartyRow row, StatsCenterSeries series) {
  return switch (series) {
    StatsCenterSeries.income => '¥ ${formatMoney(row.adjusted)}',
    StatsCenterSeries.sessions => '${row.sessions} 次',
    StatsCenterSeries.countedHours => '${formatHours(row.countedHours)} 课时',
    StatsCenterSeries.duration => formatDuration(row.durationMinutes),
    StatsCenterSeries.students ||
    StatsCenterSeries.institutions =>
      '${row.studentCount} 人',
    StatsCenterSeries.conversion => formatRate(row.conversionRate),
  };
}
