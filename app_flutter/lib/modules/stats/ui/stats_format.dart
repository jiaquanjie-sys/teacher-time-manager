import 'package:teacher_time_manager/domain/models/stats_center.dart';

String formatMoney(double value) => value.toStringAsFixed(1);

String formatHours(double value) => value.toStringAsFixed(1);

String formatCount(num value) {
  if (value is int || value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value.toStringAsFixed(1);
}

String formatDuration(int minutes) {
  if (minutes <= 0) return '0 分钟';
  if (minutes < 60) return '$minutes 分钟';
  final hours = minutes / 60;
  final text = hours == hours.roundToDouble()
      ? hours.toInt().toString()
      : hours.toStringAsFixed(1);
  return '$text 小时';
}

String formatRate(double? rate) {
  if (rate == null) return '—';
  return '${(rate * 100).toStringAsFixed(1)}%';
}

/// 上一周期没有可比数据时不显示百分比。
String formatDelta(num current, num? previous) {
  if (previous == null) return '累计至今';
  if (previous == 0) {
    return current == 0 ? '与上期相同' : '上期无记录';
  }
  final percent = (current - previous) / previous * 100;
  final arrow = percent > 0.05
      ? '↗'
      : percent < -0.05
          ? '↘'
          : '→';
  return '$arrow ${percent.abs().toStringAsFixed(1)}% 较上一周期';
}

String forecastHeadline(StatsBookedSummary booked) {
  if (booked.none) return '暂无已排课程';
  if (booked.estimatedSalary == null) return '薪资无法计算';
  final money = '¥ ${formatMoney(booked.estimatedSalary!)}';
  if (booked.unpricedSessions == 0) return money;
  return '$money，另有 ${booked.unpricedSessions} 节无法计算';
}

String seriesLabel(StatsCenterSeries series) {
  return switch (series) {
    StatsCenterSeries.income => '实际金额',
    StatsCenterSeries.sessions => '授课次数',
    StatsCenterSeries.countedHours => '计入课时',
    StatsCenterSeries.duration => '教学时长',
    StatsCenterSeries.students => '学生数',
    StatsCenterSeries.institutions => '机构数',
    StatsCenterSeries.conversion => '转化率',
  };
}

String seriesUnit(StatsCenterSeries series) {
  return switch (series) {
    StatsCenterSeries.income => '元',
    StatsCenterSeries.sessions => '次',
    StatsCenterSeries.countedHours => '课时',
    StatsCenterSeries.duration => '小时',
    StatsCenterSeries.students => '人',
    StatsCenterSeries.institutions => '个',
    StatsCenterSeries.conversion => '%',
  };
}

double bucketSeriesValue(StatsBucket bucket, StatsCenterSeries series) {
  return switch (series) {
    StatsCenterSeries.income => bucket.adjusted,
    StatsCenterSeries.sessions => bucket.sessions.toDouble(),
    StatsCenterSeries.countedHours => bucket.countedHours,
    StatsCenterSeries.duration => bucket.durationMinutes / 60,
    StatsCenterSeries.students => 0,
    StatsCenterSeries.institutions => 0,
    StatsCenterSeries.conversion => 0,
  };
}
