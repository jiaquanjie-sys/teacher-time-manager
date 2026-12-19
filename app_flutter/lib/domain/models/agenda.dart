enum AgendaCategory { school, tutoring, custom }

class AgendaBlockMeta {
  const AgendaBlockMeta({
    this.className,
    this.classId,
    this.subject,
    this.location,
    this.province,
    this.city,
    this.textbookVersion,
    this.academicPerformance,
    this.schoolProgress,
    this.taskColor,
    this.customTaskId,
    this.typeLabel,
    this.taskTitle,
    this.scheduleId,
    this.occurrenceDate,
    this.occurrenceKey,
    this.lessonType,
    this.gradeLevel,
    this.gradeLabel,
    this.institutionId,
    this.completionStatus,
    this.trialKind,
    this.trialConverted = false,
    this.trialRewardPending = false,
    this.trialRewardGranted = false,
    this.rescheduledSession = false,
    this.sessionStatus,
    this.sessionId,
    this.salaryAmount,
    this.durationMinutes,
    this.salarySettled = false,
    this.toggleable = false,
    this.orphanSession = false,
    this.scheduleMissing = false,
    this.blockFillColor,
    this.blockAccentColor,
    this.courseId,
    this.noShowAnyType = false,
    this.salaryDisplay,
  });

  final String? className;
  final String? classId;
  final String? subject;
  final String? location;
  final String? province;
  final String? city;
  final String? textbookVersion;
  final String? academicPerformance;
  final String? schoolProgress;
  final String? taskColor;
  final String? customTaskId;
  final String? typeLabel;
  final String? taskTitle;
  final String? scheduleId;
  final String? occurrenceDate;
  final String? occurrenceKey;
  final String? lessonType;
  final String? gradeLevel;
  final String? gradeLabel;
  final String? institutionId;
  final String? completionStatus;

  /// 试听类型：`new_sign` / `expand`；非试听为 null。
  final String? trialKind;
  final bool trialConverted;
  final bool trialRewardPending;
  final bool trialRewardGranted;
  final bool rescheduledSession;
  final String? sessionStatus;
  final String? sessionId;
  final double? salaryAmount;
  final int? durationMinutes;
  final bool salarySettled;
  final bool toggleable;
  final bool orphanSession;
  final bool scheduleMissing;
  final String? blockFillColor;
  final String? blockAccentColor;
  final String? courseId;

  /// 机构按规则包计薪：任何课型都可以记为鸽子课（D41）。
  final bool noShowAnyType;

  /// 金额展示状态：latest / updating / stale / missing / missingRules / ledgerPending。
  final String? salaryDisplay;

  AgendaBlockMeta merge(AgendaBlockMeta other, {bool clearSalary = false}) {
    return AgendaBlockMeta(
      className: other.className ?? className,
      classId: other.classId ?? classId,
      subject: other.subject ?? subject,
      location: other.location ?? location,
      province: other.province ?? province,
      city: other.city ?? city,
      textbookVersion: other.textbookVersion ?? textbookVersion,
      academicPerformance: other.academicPerformance ?? academicPerformance,
      schoolProgress: other.schoolProgress ?? schoolProgress,
      taskColor: other.taskColor ?? taskColor,
      customTaskId: other.customTaskId ?? customTaskId,
      typeLabel: other.typeLabel ?? typeLabel,
      taskTitle: other.taskTitle ?? taskTitle,
      scheduleId: other.scheduleId ?? scheduleId,
      occurrenceDate: other.occurrenceDate ?? occurrenceDate,
      occurrenceKey: other.occurrenceKey ?? occurrenceKey,
      lessonType: other.lessonType ?? lessonType,
      gradeLevel: other.gradeLevel ?? gradeLevel,
      gradeLabel: other.gradeLabel ?? gradeLabel,
      institutionId: other.institutionId ?? institutionId,
      completionStatus: other.completionStatus ?? completionStatus,
      trialKind: other.trialKind ?? trialKind,
      trialConverted: other.trialConverted || trialConverted,
      trialRewardPending: other.trialRewardPending || trialRewardPending,
      trialRewardGranted: other.trialRewardGranted || trialRewardGranted,
      rescheduledSession: other.rescheduledSession || rescheduledSession,
      sessionStatus: other.sessionStatus ?? sessionStatus,
      sessionId: other.sessionId ?? sessionId,
      salaryAmount:
          clearSalary ? other.salaryAmount : (other.salaryAmount ?? salaryAmount),
      durationMinutes: other.durationMinutes ?? durationMinutes,
      salarySettled: other.salarySettled || salarySettled,
      toggleable: other.toggleable || toggleable,
      orphanSession: other.orphanSession || orphanSession,
      scheduleMissing: other.scheduleMissing || scheduleMissing,
      blockFillColor: other.blockFillColor ?? blockFillColor,
      blockAccentColor: other.blockAccentColor ?? blockAccentColor,
      courseId: other.courseId ?? courseId,
      noShowAnyType: other.noShowAnyType || noShowAnyType,
      salaryDisplay: clearSalary
          ? other.salaryDisplay
          : (other.salaryDisplay ?? salaryDisplay),
    );
  }
}

class AgendaBlock {
  const AgendaBlock({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    required this.category,
    this.meta,
  });

  final String id;
  final String title;
  final String start;
  final String end;
  final AgendaCategory category;
  final AgendaBlockMeta? meta;
}

class WeekAgendaDay {
  WeekAgendaDay({
    required this.date,
    required this.label,
    required this.dayOfWeek,
    required this.expectedDayOfWeek,
    required this.weekdayMismatch,
    required this.blocks,
  });

  final String date;
  final String label;
  final int dayOfWeek;
  final int expectedDayOfWeek;
  final bool weekdayMismatch;
  final List<AgendaBlock> blocks;
}

class WeekAgenda {
  const WeekAgenda({
    required this.weekIndex,
    required this.teachingWeek,
    required this.weekStart,
    required this.weekEnd,
    required this.rangeLabel,
    required this.days,
    required this.gridStartHour,
    required this.gridEndHour,
    required this.alignmentWarning,
  });

  final int? weekIndex;
  final int? teachingWeek;
  final String weekStart;
  final String weekEnd;
  final String rangeLabel;
  final List<WeekAgendaDay> days;
  final int gridStartHour;
  final int gridEndHour;
  final String? alignmentWarning;

  static WeekAgenda empty(String message,
      {int gridStartHour = 8, int gridEndHour = 24}) {
    return WeekAgenda(
      weekIndex: null,
      teachingWeek: null,
      weekStart: '',
      weekEnd: '',
      rangeLabel: message,
      days: const [],
      gridStartHour: gridStartHour,
      gridEndHour: gridEndHour,
      alignmentWarning: null,
    );
  }
}

class MonthAgendaDay {
  MonthAgendaDay({
    required this.date,
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.blocks,
  });

  final String date;
  final int day;
  final bool inMonth;
  final bool isToday;
  final List<AgendaBlock> blocks;
}

class MonthAgendaStudent {
  const MonthAgendaStudent({required this.id, required this.name});

  final String id;
  final String name;
}

class MonthAgenda {
  const MonthAgenda({
    required this.yearMonth,
    required this.rangeLabel,
    required this.monthStart,
    required this.monthEnd,
    required this.days,
    required this.students,
  });

  final String yearMonth;
  final String rangeLabel;
  final String monthStart;
  final String monthEnd;
  final List<MonthAgendaDay> days;
  final List<MonthAgendaStudent> students;
}

enum NextAgendaTaskKind { school, tutoring, custom }

class NextAgendaTask {
  const NextAgendaTask({
    required this.kind,
    required this.title,
    this.subtitle,
    required this.startAt,
    required this.endAt,
    required this.minutesUntilStart,
  });

  final NextAgendaTaskKind kind;
  final String title;
  final String? subtitle;
  final String startAt;
  final String endAt;
  final int minutesUntilStart;
}

class AgendaTaskFocus {
  const AgendaTaskFocus({this.current, this.next});

  final NextAgendaTask? current;
  final NextAgendaTask? next;
}

class LaidOutAgendaBlock {
  const LaidOutAgendaBlock({
    required this.block,
    required this.lane,
    required this.laneCount,
  });

  final AgendaBlock block;
  final int lane;
  final int laneCount;
}
