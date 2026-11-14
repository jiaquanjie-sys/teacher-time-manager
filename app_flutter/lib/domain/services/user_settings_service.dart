import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';
import 'package:teacher_time_manager/domain/services/preferences_validation.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/teaching_week.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';

class UserSettingsService {
  UserSettingsService(this.repo, {this.clock = const SystemAppClock()});

  final UserSettingsRepository repo;
  final AppClock clock;

  List<Semester> listSemesters() => repo.listSemesters();

  Semester? get activeSemester => repo.activeSemester();

  UserPreferences getPreferences() => repo.getPreferences();

  /// 与设置页「今日教学周」及课表 `computeTeachingWeek` 一致（U-004～U-006）。
  int? getTeachingWeek([DateTime? date]) {
    final semester = activeSemester;
    if (semester == null) return null;
    return computeTeachingWeek(date ?? clock.now(), semester);
  }

  /// 与首页周议程 `computeWeekIndexFromDate` 一致；学期内日期应等于 [getTeachingWeek]。
  int? getHomeWeekIndex([DateTime? date]) {
    final semester = activeSemester;
    if (semester == null) return null;
    return computeWeekIndexFromDate(date ?? clock.now(), semester);
  }

  Semester upsertSemester(
    UpsertSemesterInput input, {
    bool allowOutsideTeachingWeekRange = false,
    bool snapWeek1ToMonday = false,
  }) {
    final name = input.name.trim();
    if (name.isEmpty) {
      throw const AppException('学期名称不能为空');
    }
    if (name.runes.length > 100) {
      throw const AppException('学期名称长度不能超过 100 字符');
    }
    requireValidDateOnly(input.startDate);
    requireValidDateOnly(input.endDate);
    requireValidDateOnly(input.week1StartDate);
    if (input.startDate.compareTo(input.endDate) > 0) {
      throw const AppException('开始日期不能晚于结束日期');
    }
    // U-002
    if (input.week1StartDate.compareTo(input.startDate) < 0 ||
        input.week1StartDate.compareTo(input.endDate) > 0) {
      throw const AppException('week1StartDate 必须落在学期起止日期内', code: 'U-002');
    }

    var week1 = input.week1StartDate;
    final week1Check = validateWeek1StartDate(week1);
    if (!week1Check.valid) {
      if (!snapWeek1ToMonday) {
        throw AppException(week1Check.message);
      }
      week1 = snapWeek1StartToMonday(week1);
      if (week1.compareTo(input.startDate) < 0 ||
          week1.compareTo(input.endDate) > 0) {
        throw const AppException(
          '调整为周一后的 week1StartDate 不在学期起止日期内',
          code: 'U-002',
        );
      }
    }

    // U-003
    if ((input.totalTeachingWeeks < 1 || input.totalTeachingWeeks > 30) &&
        !allowOutsideTeachingWeekRange) {
      throw const AppException(
        '教学周总数建议范围为 1–30，超出需二次确认',
        code: 'U-003',
      );
    }
    if (input.totalTeachingWeeks < 1) {
      throw const AppException('教学周总数至少为 1');
    }

    return repo.upsertSemester(
      id: input.id,
      name: name,
      startDate: input.startDate,
      endDate: input.endDate,
      totalTeachingWeeks: input.totalTeachingWeeks,
      week1StartDate: week1,
      isActive: input.isActive,
    );
  }

  Semester setActiveSemester(String id) => repo.setActiveSemester(id);

  UserPreferences updatePreferences(UpdatePreferencesInput input) {
    final current = repo.getPreferences();
    validatePreferencesUpdate(current, input);
    return repo.updatePreferences(input);
  }
}
