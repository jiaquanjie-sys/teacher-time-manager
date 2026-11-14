typedef ClockSource = String;

const clockSourceLocal = 'local';
const clockSourceNetwork = 'network';

const defaultAgendaGridStartHour = 8;
const defaultAgendaGridEndHour = 24;

class UserPreferences {
  const UserPreferences({
    required this.id,
    required this.wakeTime,
    required this.sleepTime,
    required this.lunchStart,
    required this.lunchEnd,
    required this.workDays,
    required this.defaultReminderMinutes,
    required this.enableNotifications,
    required this.enableAutoScheduling,
    required this.timezone,
    required this.clockSource,
    required this.networkClockOffsetMs,
    this.networkClockSyncedAt,
    this.schoolPeriodTimetableJson = '',
    this.appearanceStyle = 'default',
    this.appearanceSkinJson = '',
    this.llmSettingsJson = '',
    this.showTrialStar = true,
    this.showLessonPrep = true,
    this.showHolidaySticker = true,
    this.agendaGridStartHour = defaultAgendaGridStartHour,
    this.agendaGridEndHour = defaultAgendaGridEndHour,
  });

  final String id;
  final String wakeTime;
  final String sleepTime;
  final String lunchStart;
  final String lunchEnd;

  /// 逗号分隔，0=周日 … 6=周六（与旧版 `user_preferences.work_days` 一致）。
  final String workDays;
  final int defaultReminderMinutes;
  final bool enableNotifications;
  final bool enableAutoScheduling;
  final String timezone;
  final ClockSource clockSource;
  final int networkClockOffsetMs;
  final String? networkClockSyncedAt;
  final String schoolPeriodTimetableJson;
  final String appearanceStyle;
  final String appearanceSkinJson;
  final String llmSettingsJson;

  /// 首页课表：试听已记课后显示转化星标。
  final bool showTrialStar;

  /// 首页课表：未记课辅导/试听显示备课书标。
  final bool showLessonPrep;

  /// 首页周视图表头：节假日贴纸叠层。
  final bool showHolidaySticker;

  /// 首页周视图时间轴起始小时（含），默认 8。
  final int agendaGridStartHour;

  /// 首页周视图时间轴结束小时（含标签），默认 23。
  final int agendaGridEndHour;

  UserPreferences copyWith({
    String? wakeTime,
    String? sleepTime,
    String? lunchStart,
    String? lunchEnd,
    String? workDays,
    int? defaultReminderMinutes,
    bool? enableNotifications,
    bool? enableAutoScheduling,
    String? timezone,
    ClockSource? clockSource,
    int? networkClockOffsetMs,
    String? networkClockSyncedAt,
    bool clearNetworkClockSyncedAt = false,
    String? schoolPeriodTimetableJson,
    String? appearanceStyle,
    String? appearanceSkinJson,
    String? llmSettingsJson,
    bool? showTrialStar,
    bool? showLessonPrep,
    bool? showHolidaySticker,
    int? agendaGridStartHour,
    int? agendaGridEndHour,
  }) {
    return UserPreferences(
      id: id,
      wakeTime: wakeTime ?? this.wakeTime,
      sleepTime: sleepTime ?? this.sleepTime,
      lunchStart: lunchStart ?? this.lunchStart,
      lunchEnd: lunchEnd ?? this.lunchEnd,
      workDays: workDays ?? this.workDays,
      defaultReminderMinutes:
          defaultReminderMinutes ?? this.defaultReminderMinutes,
      enableNotifications: enableNotifications ?? this.enableNotifications,
      enableAutoScheduling: enableAutoScheduling ?? this.enableAutoScheduling,
      timezone: timezone ?? this.timezone,
      clockSource: clockSource ?? this.clockSource,
      networkClockOffsetMs: networkClockOffsetMs ?? this.networkClockOffsetMs,
      networkClockSyncedAt: clearNetworkClockSyncedAt
          ? null
          : (networkClockSyncedAt ?? this.networkClockSyncedAt),
      schoolPeriodTimetableJson:
          schoolPeriodTimetableJson ?? this.schoolPeriodTimetableJson,
      appearanceStyle: appearanceStyle ?? this.appearanceStyle,
      appearanceSkinJson: appearanceSkinJson ?? this.appearanceSkinJson,
      llmSettingsJson: llmSettingsJson ?? this.llmSettingsJson,
      showTrialStar: showTrialStar ?? this.showTrialStar,
      showLessonPrep: showLessonPrep ?? this.showLessonPrep,
      showHolidaySticker: showHolidaySticker ?? this.showHolidaySticker,
      agendaGridStartHour: agendaGridStartHour ?? this.agendaGridStartHour,
      agendaGridEndHour: agendaGridEndHour ?? this.agendaGridEndHour,
    );
  }
}

class UpsertSemesterInput {
  const UpsertSemesterInput({
    this.id,
    required this.name,
    required this.startDate,
    required this.endDate,
    required this.totalTeachingWeeks,
    required this.week1StartDate,
    this.isActive,
  });

  final String? id;
  final String name;
  final String startDate;
  final String endDate;
  final int totalTeachingWeeks;
  final String week1StartDate;
  final bool? isActive;
}

class UpdatePreferencesInput {
  const UpdatePreferencesInput({
    this.wakeTime,
    this.sleepTime,
    this.lunchStart,
    this.lunchEnd,
    this.workDays,
    this.defaultReminderMinutes,
    this.enableNotifications,
    this.enableAutoScheduling,
    this.timezone,
    this.clockSource,
    this.networkClockOffsetMs,
    this.networkClockSyncedAt,
    this.clearNetworkClockSyncedAt = false,
    this.schoolPeriodTimetableJson,
    this.appearanceStyle,
    this.appearanceSkinJson,
    this.llmSettingsJson,
    this.showTrialStar,
    this.showLessonPrep,
    this.showHolidaySticker,
    this.agendaGridStartHour,
    this.agendaGridEndHour,
  });

  final String? wakeTime;
  final String? sleepTime;
  final String? lunchStart;
  final String? lunchEnd;
  final String? workDays;
  final int? defaultReminderMinutes;
  final bool? enableNotifications;
  final bool? enableAutoScheduling;
  final String? timezone;
  final ClockSource? clockSource;
  final int? networkClockOffsetMs;
  final String? networkClockSyncedAt;
  final bool clearNetworkClockSyncedAt;
  final String? schoolPeriodTimetableJson;
  final String? appearanceStyle;
  final String? appearanceSkinJson;
  final String? llmSettingsJson;
  final bool? showTrialStar;
  final bool? showLessonPrep;
  final bool? showHolidaySticker;
  final int? agendaGridStartHour;
  final int? agendaGridEndHour;
}
