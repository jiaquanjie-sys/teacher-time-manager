import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';

class AgendaDayMoneyHours {
  const AgendaDayMoneyHours({
    required this.earnedHours,
    required this.projectedHours,
    required this.earnedSalary,
    required this.projectedSalary,
    this.unknownSalaryCount = 0,
  });

  final double earnedHours;
  final double projectedHours;
  final double earnedSalary;
  final double projectedSalary;
  final int unknownSalaryCount;
}

class AgendaDayStatsLines {
  const AgendaDayStatsLines({
    required this.hours,
    required this.money,
    required this.title,
  });

  final String hours;
  final String money;
  final String title;
}

int durationMinutesOf(AgendaBlock block) {
  final minutes = block.meta?.durationMinutes;
  if (minutes != null && minutes > 0) return minutes;
  return durationMinutesFromRange(block.start, block.end);
}

double blockHours(AgendaBlock block) {
  if (block.meta?.sessionStatus == 'no_show') return 0;
  final minutes = durationMinutesOf(block);
  final hours = minutes / 60;
  return block.meta?.lessonType == 'trial' ? trialCountedHours(minutes) : hours;
}

String formatHours(double value) {
  if (value <= 0) return '0';
  final rounded = (value * 10).round() / 10;
  return rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded.toStringAsFixed(1);
}

String formatMoney(double value) {
  final fen = (value * 100).round();
  if (fen == 0) return '0';
  final sign = fen < 0 ? '-' : '';
  final abs = fen.abs();
  final yuan = abs ~/ 100;
  final remain = abs % 100;
  if (remain == 0) return '$sign$yuan';
  if (remain % 10 == 0) return '$sign$yuan.${remain ~/ 10}';
  return '$sign$yuan.${remain.toString().padLeft(2, '0')}';
}

AgendaDayMoneyHours summarizeTutoringDayBlocks(List<AgendaBlock> blocks) {
  var earnedHours = 0.0;
  var projectedHours = 0.0;
  var earnedFen = 0;
  var projectedFen = 0;
  var unknownSalaryCount = 0;

  for (final block in blocks) {
    if (block.category == AgendaCategory.custom) {
      final salary = block.meta?.salaryAmount ?? 0;
      if (salary <= 0) continue;
      final fen = (salary * 100).round();
      projectedFen += fen;
      if (block.meta?.completionStatus == 'completed') {
        earnedFen += fen;
      }
      continue;
    }
    if (block.category != AgendaCategory.tutoring) continue;
    final hours = blockHours(block);
    final salary = block.meta?.salaryAmount;
    projectedHours += hours;
    if (block.meta?.completionStatus == 'completed') {
      earnedHours += hours;
    }
    if (salary == null) {
      unknownSalaryCount += 1;
      continue;
    }
    final fen = (salary * 100).round();
    projectedFen += fen;
    if (block.meta?.completionStatus == 'completed') {
      earnedFen += fen;
    }
  }

  return AgendaDayMoneyHours(
    earnedHours: earnedHours,
    projectedHours: projectedHours,
    earnedSalary: earnedFen / 100,
    projectedSalary: projectedFen / 100,
    unknownSalaryCount: unknownSalaryCount,
  );
}

AgendaDayStatsLines? formatTutoringDayStatsLines(List<AgendaBlock> blocks) {
  final relevant = blocks.where((item) =>
      item.category == AgendaCategory.tutoring ||
      (item.category == AgendaCategory.custom &&
          (item.meta?.salaryAmount ?? 0) > 0));
  if (relevant.isEmpty) return null;
  final summary = summarizeTutoringDayBlocks(relevant.toList());
  final hours =
      '${formatHours(summary.earnedHours)}h/${formatHours(summary.projectedHours)}h';
  final unknown = summary.unknownSalaryCount > 0
      ? ' 待核算${summary.unknownSalaryCount}'
      : '';
  final money =
      '¥${formatMoney(summary.earnedSalary)}/¥${formatMoney(summary.projectedSalary)}$unknown';
  return AgendaDayStatsLines(
      hours: hours, money: money, title: '$hours  $money');
}

String formatMinutesUntilStart(int minutes) {
  final safe = minutes < 0 ? 0 : minutes;
  if (safe < 60) return '还有 $safe 分钟';
  final hours = safe ~/ 60;
  final mins = safe % 60;
  if (mins == 0) return '还有 $hours 小时';
  return '还有 $hours 小时 $mins 分钟';
}
