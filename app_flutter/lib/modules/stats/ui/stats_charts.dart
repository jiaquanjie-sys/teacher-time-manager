import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/stats_center.dart';
import 'package:teacher_time_manager/domain/services/stats_center_period.dart';
import 'package:teacher_time_manager/domain/services/stats_center_service.dart';
import 'package:teacher_time_manager/modules/stats/ui/stats_format.dart';

class StatsChartPoint {
  const StatsChartPoint({
    required this.label,
    required this.value,
    this.forecast = false,
  });

  final String label;
  final double value;
  final bool forecast;
}

class StatsTrendChart extends StatelessWidget {
  const StatsTrendChart({
    super.key,
    required this.points,
    required this.unit,
  });

  final List<StatsChartPoint> points;
  final String unit;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const _ChartEmpty(text: '没有可绘制的数据');
    }
    final scheme = Theme.of(context).colorScheme;
    final actual = <FlSpot>[];
    final forecast = <FlSpot>[];
    for (var i = 0; i < points.length; i++) {
      final spot = FlSpot(i.toDouble(), points[i].value);
      if (points[i].forecast) {
        if (i > 0) {
          forecast.add(FlSpot((i - 1).toDouble(), points[i - 1].value));
        }
        forecast.add(spot);
      } else {
        actual.add(spot);
      }
    }
    final maxY = points
        .map((point) => point.value)
        .fold<double>(0, (a, b) => a > b ? a : b);
    return LineChart(
      LineChartData(
        minY: 0,
        maxY: maxY <= 0 ? 1 : maxY * 1.18,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (value) => FlLine(
            color: scheme.outlineVariant.withValues(alpha: 0.7),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 42,
              getTitlesWidget: (value, meta) => Text(
                formatCount(value),
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 1,
              reservedSize: 28,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= points.length) {
                  return const SizedBox.shrink();
                }
                if (points.length > 8 &&
                    index % ((points.length / 6).ceil()) != 0 &&
                    index != points.length - 1) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    points[index].label,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (spots) => [
              for (final spot in spots)
                LineTooltipItem(
                  '${points[spot.x.toInt()].label}\n${formatCount(spot.y)} $unit'
                  '${points[spot.x.toInt()].forecast ? '\n已排课程汇总' : ''}',
                  TextStyle(color: scheme.onPrimary, fontSize: 12),
                ),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: actual,
            isCurved: actual.length > 2,
            color: scheme.primary,
            barWidth: 3,
            dotData: FlDotData(show: actual.length <= 18),
            belowBarData: BarAreaData(
              show: true,
              color: scheme.primary.withValues(alpha: 0.14),
            ),
          ),
          if (forecast.length >= 2)
            LineChartBarData(
              spots: forecast,
              isCurved: false,
              color: scheme.tertiary,
              barWidth: 3,
              dashArray: const [6, 5],
              dotData: FlDotData(show: true),
              belowBarData: BarAreaData(show: false),
            ),
        ],
      ),
    );
  }
}

class StatsShareChart extends StatelessWidget {
  const StatsShareChart({
    super.key,
    required this.parts,
    required this.center,
    required this.centerLabel,
    this.onSelect,
  });

  final List<StatsSharePart> parts;
  final String center;
  final String centerLabel;
  final ValueChanged<StatsSharePart>? onSelect;

  @override
  Widget build(BuildContext context) {
    final visible = parts.where((part) => part.value > 0).toList();
    if (visible.isEmpty) {
      return const _ChartEmpty(text: '没有可分配的构成');
    }
    final scheme = Theme.of(context).colorScheme;
    final colors = [
      scheme.primary,
      scheme.tertiary,
      scheme.secondary,
      scheme.primaryContainer,
      scheme.tertiaryContainer,
      scheme.outline,
    ];
    return Row(
      children: [
        SizedBox(
          width: 168,
          height: 168,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  sectionsSpace: 2,
                  centerSpaceRadius: 48,
                  pieTouchData: PieTouchData(
                    touchCallback: (event, response) {
                      if (onSelect == null || event is! FlTapUpEvent) return;
                      final index =
                          response?.touchedSection?.touchedSectionIndex ?? -1;
                      if (index < 0 || index >= visible.length) return;
                      onSelect!(visible[index]);
                    },
                  ),
                  sections: [
                    for (var i = 0; i < visible.length; i++)
                      PieChartSectionData(
                        value: visible[i].value,
                        color: colors[i % colors.length],
                        radius: 22,
                        title: '',
                      ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(center, style: Theme.of(context).textTheme.titleMedium),
                  Text(centerLabel,
                      style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < visible.length; i++)
                InkWell(
                  onTap: onSelect == null ? null : () => onSelect!(visible[i]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: colors[i % colors.length],
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            visible[i].label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(visible[i].valueLabel),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class StatsSharePart {
  const StatsSharePart({
    required this.id,
    required this.label,
    required this.value,
    required this.valueLabel,
    this.institution = false,
    this.student = false,
  });

  final String id;
  final String label;
  final double value;
  final String valueLabel;
  final bool institution;
  final bool student;
}

class StatsRankBars extends StatelessWidget {
  const StatsRankBars({
    super.key,
    required this.rows,
    required this.valueOf,
    required this.labelOf,
    this.onSelect,
  });

  final List<StatsPartyRow> rows;
  final double Function(StatsPartyRow row) valueOf;
  final String Function(StatsPartyRow row) labelOf;
  final ValueChanged<StatsPartyRow>? onSelect;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const Text('暂无记录');
    final maxValue = rows.map(valueOf).fold<double>(0, (a, b) => a > b ? a : b);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final row in rows.take(5))
          InkWell(
            onTap: onSelect == null ? null : () => onSelect!(row),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 88,
                    child: Text(row.name, overflow: TextOverflow.ellipsis),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        minHeight: 8,
                        value: maxValue <= 0
                            ? 0
                            : (valueOf(row) / maxValue).clamp(0, 1),
                        backgroundColor: scheme.surfaceContainerHighest,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 92,
                    child: Text(
                      labelOf(row),
                      textAlign: TextAlign.right,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

List<StatsChartPoint> trendPoints(
  List<StatsBucket> buckets,
  StatsCenterSeries series,
) {
  return [
    for (final bucket in buckets)
      StatsChartPoint(
        label: bucket.label,
        value: bucketSeriesValue(bucket, series),
      ),
  ];
}

List<StatsChartPoint> historyPoints({
  required StatsCenterBundle bundle,
  required StatsCenterSeries series,
}) {
  final chronological = bundle.kind == StatsCenterPeriodKind.all
      ? bundle.history.reversed.toList()
      : <StatsSlice>[
          ...bundle.history.reversed,
          if (bundle.previous != null) bundle.previous!,
          bundle.current,
        ];
  final points = <StatsChartPoint>[
    for (final slice in chronological)
      if (series != StatsCenterSeries.conversion ||
          slice.conversion.rate != null)
        StatsChartPoint(
          label: slice.label,
          value: series == StatsCenterSeries.conversion
              ? (slice.conversion.rate ?? 0) * 100
              : statsSeriesValue(slice, series),
        ),
  ];
  final forecast = statsForecastValue(bundle.forecast, series);
  if (forecast != null && points.isNotEmpty) {
    points.add(StatsChartPoint(label: '下次', value: forecast, forecast: true));
  }
  return points;
}

class _ChartEmpty extends StatelessWidget {
  const _ChartEmpty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }
}
