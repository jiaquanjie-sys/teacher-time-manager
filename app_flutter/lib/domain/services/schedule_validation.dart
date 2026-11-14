import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';

int minutesFromHhmm(String time) {
  final parts = time.trim().split(':');
  if (parts.length != 2) {
    throw AppException('S-011: 时间格式无效，须为 HH:mm: $time', code: 'S-011');
  }
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null ||
      minute == null ||
      hour < 0 ||
      hour > 23 ||
      minute < 0 ||
      minute > 59) {
    throw AppException('S-011: 时间超出范围: $time', code: 'S-011');
  }
  return hour * 60 + minute;
}

void validateTeachingWeekRange(int teachingWeek, int totalTeachingWeeks) {
  if (teachingWeek < 1 || teachingWeek > totalTeachingWeeks) {
    throw AppException(
      'S-002: 教学周须在 1～$totalTeachingWeeks 之间，当前为第 $teachingWeek 周',
      code: 'S-002',
    );
  }
}

void validateEntryTimes(String startTime, String endTime) {
  final start = minutesFromHhmm(startTime);
  final end = minutesFromHhmm(endTime);
  if (start >= end) {
    throw const AppException('S-011: 开始时间须早于结束时间', code: 'S-011');
  }
  final duration = end - start;
  if (duration < 30 || duration > 180) {
    throw const AppException(
      'S-011: 单节课时长须在 30～180 分钟之间',
      code: 'S-011',
    );
  }
}

void validateDayOfWeek(int dayOfWeek) {
  if (dayOfWeek < 1 || dayOfWeek > 7) {
    throw const AppException(
      'dayOfWeek 须在 1（周一）～ 7（周日）之间',
      code: 'S-011',
    );
  }
}

/// S-003 / S-004：同周同日有效条目重叠 ≥ 1 分钟即冲突；停课不参与。
void assertNoTimeOverlap(
  List<ScheduleEntryWithCourse> existing, {
  String? id,
  required int dayOfWeek,
  required String startTime,
  required String endTime,
  bool isCancelled = false,
}) {
  if (isCancelled) return;

  final candidateStart = minutesFromHhmm(startTime);
  final candidateEnd = minutesFromHhmm(endTime);

  for (final entry in existing) {
    if (entry.isCancelled) continue;
    if (entry.dayOfWeek != dayOfWeek) continue;
    if (id != null && entry.id == id) continue;

    final entryStart = minutesFromHhmm(entry.startTime);
    final entryEnd = minutesFromHhmm(entry.endTime);
    final overlapStart =
        candidateStart > entryStart ? candidateStart : entryStart;
    final overlapEnd = candidateEnd < entryEnd ? candidateEnd : entryEnd;
    if (overlapEnd - overlapStart >= 1) {
      throw AppException(
        'S-003: 与已有课程「${entry.courseName}」'
        '(${entry.startTime}–${entry.endTime}) 时间重叠',
        code: 'S-003',
      );
    }
  }
}
