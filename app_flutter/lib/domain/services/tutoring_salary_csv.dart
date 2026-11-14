import 'package:teacher_time_manager/domain/models/stats.dart';
import 'package:teacher_time_manager/domain/services/csv_export.dart';

/// R-051：日期、班级、时长、计算金额、调整金额、是否结算、备注
String tutoringSalaryToCsv(TutoringSalaryReport report) {
  final rows = <List<Object?>>[
    ['日期', '班级', '时长(分钟)', '计算金额', '调整金额', '是否结算', '备注'],
    for (final session in report.sessions)
      [
        session.date,
        session.className,
        session.durationMinutes,
        session.calculatedAmount,
        session.adjustedAmount,
        session.isSettled ? '是' : '否',
        session.notes,
      ],
    [],
    ['汇总', '', '', '', '', '', ''],
    ['总课时', report.totalSessions, '总小时', report.totalHours, '', '', ''],
    [
      '计算薪资',
      report.calculatedSalary,
      '实际薪资',
      report.adjustedSalary,
      '币种',
      report.currency,
      '',
    ],
    [
      '已结算',
      report.settledSalary,
      '未结算',
      report.unsettledSalary,
      '',
      '',
      '',
    ],
  ];
  return rowsToCsv(rows);
}
