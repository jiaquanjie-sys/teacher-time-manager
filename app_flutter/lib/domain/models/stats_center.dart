import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/stats_center_period.dart';

const unassignedInstitutionId = '__unassigned__';
const unassignedInstitutionName = '未归属机构';

enum StatsCenterDimension { overview, institution, student, time, conversion }

enum StatsCenterSeries {
  income,
  sessions,
  countedHours,
  duration,
  students,
  institutions,
  conversion,
}

enum StatsRankKey { income, countedHours, sessions, conversion }

enum StatsDetailKind { metric, institution, student }

class StatsCenterSource {
  const StatsCenterSource({
    required this.classes,
    required this.institutions,
    required this.sessions,
    required this.records,
    required this.schedules,
    required this.sessionInstitutionIds,
    required this.now,
    this.semester,
    this.rulesClassIds = const {},
  });

  final List<TutoringClass> classes;
  final List<SalaryInstitution> institutions;
  final List<TutoringSession> sessions;
  final List<SalaryRecord> records;
  final List<TutoringSchedule> schedules;
  final Map<String, String> sessionInstitutionIds;
  final DateTime now;
  final Semester? semester;

  /// 规则计薪班级。已完成金额仍以薪资记录为准；未完成预估无法套用旧算法时单独标出。
  final Set<String> rulesClassIds;
}

class StatsBucket {
  const StatsBucket({
    required this.label,
    required this.sessions,
    required this.countedHours,
    required this.durationMinutes,
    required this.adjusted,
  });

  final String label;
  final int sessions;
  final double countedHours;
  final int durationMinutes;
  final double adjusted;
}

class StatsSessionLine {
  const StatsSessionLine({
    required this.id,
    required this.date,
    required this.studentKey,
    required this.studentName,
    required this.institutionId,
    required this.institutionName,
    required this.durationMinutes,
    required this.countedHours,
    required this.calculated,
    required this.adjusted,
    required this.settled,
    required this.notes,
    required this.isTrial,
    required this.converted,
    required this.isNoShow,
    this.salaryKnown = true,
  });

  final String id;
  final String date;
  final String studentKey;
  final String studentName;
  final String institutionId;
  final String institutionName;
  final int durationMinutes;
  final double countedHours;
  final double calculated;
  final double adjusted;
  final bool settled;
  final String notes;
  final bool isTrial;
  final bool converted;
  final bool isNoShow;

  /// 已完成课沿用薪资记录，缺记录按 0。预估课缺少规则时为 false，金额不参与合计。
  final bool salaryKnown;
}

class StatsPartyRow {
  const StatsPartyRow({
    required this.id,
    required this.name,
    required this.institutionName,
    required this.sessions,
    required this.countedHours,
    required this.durationMinutes,
    required this.calculated,
    required this.adjusted,
    required this.settled,
    required this.unsettled,
    required this.studentCount,
    required this.trialPeople,
    required this.convertedPeople,
    required this.conversionRate,
  });

  final String id;
  final String name;
  final String institutionName;
  final int sessions;
  final double countedHours;
  final int durationMinutes;
  final double calculated;
  final double adjusted;
  final double settled;
  final double unsettled;
  final int studentCount;
  final int trialPeople;
  final int convertedPeople;

  /// 已转化人数 ÷ 试听人数。试听人数为 0 时为空，不能显示成 0%。
  final double? conversionRate;
}

class StatsConversion {
  const StatsConversion({
    required this.trialPeople,
    required this.convertedPeople,
    required this.rate,
    required this.linkedAdjusted,
  });

  final int trialPeople;
  final int convertedPeople;
  final double? rate;

  /// 本期内、属于已转化学生的已完成课实际金额。没有转化记录时为 0。
  final double linkedAdjusted;

  static const consultantUnavailable = '未记录 / 无法统计';
  static const consultationUnavailable = '未记录';
}

class StatsTimePortrait {
  const StatsTimePortrait({
    required this.weekdayMinutes,
    required this.weekendMinutes,
    required this.averageMinutes,
    required this.busiestLabel,
  });

  final int weekdayMinutes;
  final int weekendMinutes;

  /// 非鸽子课的实际时长 ÷ 次数。没有授课时为空。
  final int? averageMinutes;
  final String? busiestLabel;
}

class StatsSlice {
  const StatsSlice({
    required this.label,
    required this.start,
    required this.end,
    required this.sessionsCount,
    required this.teachingSessions,
    required this.countedHours,
    required this.durationMinutes,
    required this.calculated,
    required this.adjusted,
    required this.settled,
    required this.unsettled,
    required this.studentCount,
    required this.institutionCount,
    required this.institutions,
    required this.students,
    required this.sessions,
    required this.buckets,
    required this.conversion,
    required this.time,
    required this.empty,
  });

  final String label;
  final DateTime start;
  final DateTime end;
  final int sessionsCount;
  final int teachingSessions;
  final double countedHours;
  final int durationMinutes;
  final double calculated;
  final double adjusted;
  final double settled;
  final double unsettled;
  final int studentCount;
  final int institutionCount;
  final List<StatsPartyRow> institutions;
  final List<StatsPartyRow> students;
  final List<StatsSessionLine> sessions;
  final List<StatsBucket> buckets;
  final StatsConversion conversion;
  final StatsTimePortrait time;
  final bool empty;
}

class StatsBookedSummary {
  const StatsBookedSummary({
    required this.label,
    required this.sessions,
    required this.countedHours,
    required this.durationMinutes,
    required this.bookedStudents,
    required this.estimatedSalary,
    required this.unpricedSessions,
    required this.lines,
  });

  final String label;
  final int sessions;
  final double countedHours;
  final int durationMinutes;
  final int bookedStudents;

  /// 能算出的已排课程金额。一节都算不出时为空，不用 0 代替。
  final double? estimatedSalary;
  final int unpricedSessions;
  final List<StatsSessionLine> lines;

  bool get none => sessions == 0;

  bool get salaryComplete => unpricedSessions == 0 && estimatedSalary != null;
}

class StatsCenterBundle {
  const StatsCenterBundle({
    required this.kind,
    required this.periodLabel,
    required this.current,
    required this.previous,
    required this.history,
    required this.forecast,
    required this.openInPeriod,
  });

  final StatsCenterPeriodKind kind;
  final String periodLabel;
  final StatsSlice current;

  /// 全部没有上一总计周期。
  final StatsSlice? previous;

  /// 更早且确实有课的周期，从近到远。不含空周期。
  final List<StatsSlice> history;
  final StatsBookedSummary forecast;

  /// 本周期尚未完成的已排课程，不计入实际完成。
  final StatsBookedSummary openInPeriod;
}

class StatsDetailTarget {
  const StatsDetailTarget.metric(this.series)
      : kind = StatsDetailKind.metric,
        id = null,
        title = null;

  const StatsDetailTarget.institution(this.id, this.title)
      : kind = StatsDetailKind.institution,
        series = StatsCenterSeries.income;

  const StatsDetailTarget.student(this.id, this.title)
      : kind = StatsDetailKind.student,
        series = StatsCenterSeries.income;

  final StatsDetailKind kind;
  final StatsCenterSeries? series;
  final String? id;
  final String? title;
}
