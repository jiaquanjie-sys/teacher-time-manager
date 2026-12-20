import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/school_schedule.dart';
import 'package:teacher_time_manager/domain/models/semester.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/session_agenda_display.dart';
import 'package:teacher_time_manager/domain/services/student_block_colors.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';

const _activeTutoringStatuses = {
  TutoringSessionStatus.scheduled,
  TutoringSessionStatus.completed,
  TutoringSessionStatus.rescheduled,
};

class TrialLessonDetail {
  const TrialLessonDetail({
    required this.sessionId,
    required this.institutionId,
    required this.gradeLevel,
  });

  final String sessionId;
  final String? institutionId;
  final String gradeLevel;
}

class WeekAgendaSnapshot {
  const WeekAgendaSnapshot({
    required this.semester,
    required this.schoolEntries,
    required this.tutoringBlocks,
    required this.classes,
    required this.schedules,
    required this.weekSessions,
    required this.allSessions,
    required this.salaryRecords,
    required this.institutions,
    required this.customTasks,
    this.customCompletedFill,
    this.customCompletedAccent,
    this.trialLessons = const [],
  });

  final Semester? semester;
  final List<ScheduleEntryWithCourse> schoolEntries;
  final List<TimeBlock> tutoringBlocks;
  final List<TutoringClass> classes;
  final List<TutoringSchedule> schedules;
  final List<TutoringSession> weekSessions;
  final List<TutoringSession> allSessions;
  final List<SalaryRecord> salaryRecords;
  final List<SalaryInstitution> institutions;
  final List<CustomTask> customTasks;
  final String? customCompletedFill;
  final String? customCompletedAccent;
  final List<TrialLessonDetail> trialLessons;
}

AgendaBlockMeta institutionGradeMeta(
  TutoringClass? tutoringClass,
  List<SalaryInstitution> institutions, [
  String? gradeLevel,
]) {
  final level = (gradeLevel ?? tutoringClass?.gradeLevel ?? '').trim();
  final institutionId = tutoringClass?.institutionId;
  final rulesMode =
      institutions.any((item) => item.id == institutionId && item.rulesMode);
  if (level.isEmpty) {
    return AgendaBlockMeta(
        institutionId: institutionId, noShowAnyType: rulesMode);
  }
  return AgendaBlockMeta(
    institutionId: institutionId,
    gradeLabel: resolveClassGradeLabel(
        level, tutoringClass?.institutionId, institutions),
    noShowAnyType: rulesMode,
  );
}

double? salaryForSession({
  required TutoringSession session,
  required TutoringClass? tutoringClass,
  required InstitutionRateLookup lookup,
  required InstitutionRateLookup trialLookup,
  required List<SalaryInstitution> institutions,
  SalaryRecord? salaryRecord,
  double priorCompletedHours = 0,
  String? institutionId,
  String? gradeLevel,
}) {
  if (session.status != TutoringSessionStatus.completed &&
      salaryRecord?.adjustedAmount != null) {
    return effectiveRecordAmount(
      salaryRecord!.calculatedAmount,
      salaryRecord.adjustedAmount,
    );
  }
  if (session.status == TutoringSessionStatus.completed &&
      salaryRecord != null) {
    return effectiveRecordAmount(
      salaryRecord.calculatedAmount,
      salaryRecord.adjustedAmount,
    );
  }
  final level = (tutoringClass != null && tutoringClass.gradeLevel.isNotEmpty)
      ? tutoringClass.gradeLevel
      : (gradeLevel ?? '').trim();
  final instId = (tutoringClass?.institutionId ?? '').trim().isNotEmpty
      ? tutoringClass!.institutionId
      : institutionId?.trim();
  // 规则机构的旧年级时薪常为 0，只作占位。已完成课次缺正式/预览金额时不能回退成 ¥0.00。
  if (session.status == TutoringSessionStatus.completed &&
      salaryRecord == null &&
      instId != null &&
      instId.isNotEmpty &&
      institutionById(institutions)[instId]?.rulesMode == true) {
    return null;
  }
  final customRate = hasCustomHourlyRate(tutoringClass?.customHourlyRate);
  // 自定义时薪（含合法的 0）本身即可计价。没有自定义时薪时仍要求年级和机构，
  // 缺条件返回 null，由界面显示「待核算」，不用年级默认价或 0 顶上。
  if (!customRate && (level.isEmpty || instId == null || instId.isEmpty)) {
    return null;
  }
  if (tutoringClass == null && session.lessonType != LessonType.trial) {
    return null;
  }
  final isReward = isConversionRewardSession(
    lessonType: lessonTypeToSql(session.lessonType),
    notes: session.notes,
  );
  if (!isReward &&
      (session.durationMinutes == null || session.durationMinutes == 0)) {
    return null;
  }
  final institutionHourlyRate =
      hasCustomHourlyRate(tutoringClass?.customHourlyRate)
          ? null
          : resolveInstitutionHourlyRate(
              level,
              instId,
              lookup,
            );
  if (isReward) {
    return null;
  }
  final institutionTrialRate =
      hasCustomHourlyRate(tutoringClass?.customHourlyRate)
          ? null
          : resolveInstitutionTrialRate(
              level,
              instId,
              trialLookup,
            );
  final institution = institutionById(institutions)[instId];
  return calculateSessionSalary(
    gradeLevel: level,
    lessonType: lessonTypeToSql(session.lessonType),
    durationMinutes: session.durationMinutes ?? 0,
    customHourlyRate: tutoringClass?.customHourlyRate,
    institutionHourlyRate: institutionHourlyRate,
    institutionTrialRate: institutionTrialRate,
    studentHourBonusRule: institution?.studentHourBonusRule,
    priorCompletedHours: priorCompletedHours,
    trialKind: session.trialKind,
    trialConverted: isTrialSessionConverted(session.notes),
  );
}

double priorCompletedRegularHoursFromList({
  required List<TutoringSession> sessions,
  required TutoringSession current,
}) {
  var minutes = 0;
  final beforeIso = current.actualStart ?? current.scheduledAt;
  for (final session in sessions) {
    if (session.id == current.id) continue;
    if (session.classId != current.classId) continue;
    if (session.isNoShow || session.status != TutoringSessionStatus.completed)
      continue;
    if (session.lessonType != LessonType.regular) continue;
    if (isConversionRewardSession(
      lessonType: lessonTypeToSql(session.lessonType),
      notes: session.notes,
    )) {
      continue;
    }
    final anchor = session.actualStart ?? session.scheduledAt;
    if (anchor.compareTo(beforeIso) >= 0) continue;
    minutes += session.durationMinutes ?? 0;
  }
  return minutes / 60.0;
}

bool isWeekAgendaScheduleSession(TutoringSession session) {
  return session.status != TutoringSessionStatus.cancelled &&
      session.lessonType != LessonType.trial &&
      !isConversionRewardSession(
        lessonType: lessonTypeToSql(session.lessonType),
        notes: session.notes,
      ) &&
      _activeTutoringStatuses.contains(session.status);
}

Set<String> collectRenderedTutoringSessionIds(List<WeekAgendaDay> days) {
  return {
    for (final day in days)
      for (final block in day.blocks)
        if (block.category == AgendaCategory.tutoring &&
            block.meta?.sessionId != null)
          block.meta!.sessionId!,
  };
}

Set<String> expandRenderedTutoringSessionIds(
  List<WeekAgendaDay> days,
  List<TutoringSession> allSessions,
) {
  final ids = collectRenderedTutoringSessionIds(days);
  for (final day in days) {
    for (final block in day.blocks) {
      if (block.category != AgendaCategory.tutoring ||
          block.meta?.orphanSession == true) {
        continue;
      }
      final scheduleId = block.meta?.scheduleId;
      final occurrenceDate = block.meta?.occurrenceDate;
      if (scheduleId == null || occurrenceDate == null) continue;
      final occurrenceKey = block.meta?.occurrenceKey ??
          buildOccurrenceKey(scheduleId, occurrenceDate);
      for (final session in allSessions) {
        if (session.status == TutoringSessionStatus.cancelled ||
            session.lessonType == LessonType.trial) {
          continue;
        }
        if (sessionCoversScheduleOccurrence(
          [session],
          scheduleId,
          occurrenceDate,
          occurrenceKey,
        )) {
          ids.add(session.id);
        }
      }
    }
  }
  return ids;
}

bool isScheduleOccurrenceBlockRendered(
  List<WeekAgendaDay> days,
  String scheduleId,
  String occurrenceDate,
  String occurrenceKey,
) {
  return days.any(
    (day) => day.blocks.any(
      (block) =>
          block.category == AgendaCategory.tutoring &&
          block.meta?.orphanSession != true &&
          (block.meta?.occurrenceKey == occurrenceKey ||
              (block.meta?.scheduleId == scheduleId &&
                  block.meta?.occurrenceDate == occurrenceDate)),
    ),
  );
}

int computeWeekIndexFromDate(DateTime date, Semester semester) {
  final week1Start = parseDateOnly(semester.week1StartDate);
  // weekStart 存的是 UTC。东八区周一 0 点会落在周日，须先转本地再取日历日。
  final dayOffset = calendarDaysBetween(week1Start, _localCalendarDate(date));
  // 学期开始前 offset 为负：须向下取整，不能用 ~/（朝零截断，会把上周三算成第 1 周）。
  return (dayOffset / 7).floor() + 1;
}

int? resolveTeachingWeekFromIndex(int weekIndex, int totalTeachingWeeks) {
  if (weekIndex < 1 || weekIndex > totalTeachingWeeks) return null;
  return weekIndex;
}

/// 自然周（周一～周日）起点；[DateTime.weekday] 周一为 1。
DateTime startOfWeekMonday(DateTime date) {
  final day = _localCalendarDate(date);
  return addCalendarDays(day, 1 - day.weekday);
}

/// UTC 时刻先转到本地，再取本地日历日。避免把周一 0 点读成周日。
DateTime _localCalendarDate(DateTime date) {
  final local = date.isUtc ? date.toLocal() : date;
  return DateTime(local.year, local.month, local.day);
}

WeekAgenda buildWeekAgenda({
  required WeekAgendaSnapshot snapshot,
  DateTime? anchor,
  int? teachingWeek,
  int gridStartHour = defaultAgendaGridStartHour,
  int gridEndHour = defaultAgendaGridEndHour,
}) {
  final semester = snapshot.semester;
  final usedAnchor = anchor ?? DateTime.now();

  final int? weekIndex;
  final int? resolvedTeachingWeek;
  final DateTime? week1Start;
  final DateTime weekStart;

  if (semester == null) {
    // 无活动学期：按自然周展示辅导/自定义，不要求老师先设学期。
    weekIndex = null;
    resolvedTeachingWeek = null;
    week1Start = null;
    weekStart = startOfWeekMonday(usedAnchor);
  } else {
    weekIndex = teachingWeek ?? computeWeekIndexFromDate(usedAnchor, semester);
    resolvedTeachingWeek = resolveTeachingWeekFromIndex(
      weekIndex,
      semester.totalTeachingWeeks,
    );
    week1Start = parseDateOnly(semester.week1StartDate);
    weekStart = addCalendarDays(week1Start, (weekIndex - 1) * 7);
  }

  final weekEnd = addCalendarDays(weekStart, 7);
  final weekEndDisplay = addCalendarDays(weekStart, 6);
  final weekStartKey = toLocalDateString(weekStart);
  final alignments = alignWeekDays(weekStartKey);
  final alignmentByDate = {for (final item in alignments) item.date: item};

  final days = <WeekAgendaDay>[];
  final dayIndexByDate = <String, int>{};
  for (var index = 0; index < 7; index++) {
    final date = addCalendarDays(weekStart, index);
    final dateStr = toLocalDateString(date);
    final alignment = alignmentByDate[dateStr];
    dayIndexByDate[dateStr] = index;
    days.add(
      WeekAgendaDay(
        date: dateStr,
        label: formatWeekdayDateLabel(date),
        dayOfWeek: jsDateToDayOfWeek(date),
        expectedDayOfWeek: alignment?.expectedDayOfWeek ?? index + 1,
        weekdayMismatch: alignment?.weekdayMismatch ?? false,
        blocks: [],
      ),
    );
  }

  final settledSessionIds = {
    for (final record in snapshot.salaryRecords)
      if (record.isSettled) record.sessionId,
  };
  final recordBySessionId = {
    for (final record in snapshot.salaryRecords) record.sessionId: record,
  };
  final classById = {for (final item in snapshot.classes) item.id: item};
  final scheduleById = {for (final item in snapshot.schedules) item.id: item};
  final lookup = buildInstitutionRateLookup(snapshot.institutions);
  final trialLookup = buildInstitutionTrialRateLookup(snapshot.institutions);

  if (resolvedTeachingWeek != null && week1Start != null) {
    for (final entry in snapshot.schoolEntries) {
      if (entry.isCancelled) continue;
      final calendarDate = addCalendarDays(
        week1Start,
        (resolvedTeachingWeek - 1) * 7 + (entry.dayOfWeek - 1),
      );
      final start = parseTimeOnDate(calendarDate, entry.startTime);
      final end = parseTimeOnDate(calendarDate, entry.endTime);
      final dayIndex = dayIndexByDate[toLocalDateString(start)];
      if (dayIndex == null) continue;
      days[dayIndex].blocks.add(
            AgendaBlock(
              id: 'school:${entry.id}',
              title: entry.courseName,
              start: start.toUtc().toIso8601String(),
              end: end.toUtc().toIso8601String(),
              category: AgendaCategory.school,
              meta: AgendaBlockMeta(
                className: entry.className,
                location: entry.location,
                courseId: entry.courseId,
                taskColor: entry.color,
                blockFillColor: entry.blockFillColor,
                blockAccentColor: entry.blockAccentColor,
              ),
            ),
          );
    }
  }

  for (final block in snapshot.tutoringBlocks) {
    final start = DateTime.parse(block.start);
    final occurrenceDate = toLocalDateString(start);
    final schedule = scheduleById[block.sourceEntityId];
    final tutoringClass = schedule == null ? null : classById[schedule.classId];
    final occurrenceKey =
        buildOccurrenceKey(block.sourceEntityId, occurrenceDate);
    if (isOccurrenceSkipped(
          snapshot.allSessions,
          occurrenceKey,
          block.sourceEntityId,
          occurrenceDate,
        ) ||
        isOccurrenceRelocated(
          snapshot.allSessions,
          block.sourceEntityId,
          occurrenceDate,
        )) {
      continue;
    }
    final occurrenceSession = resolveOccurrenceSession(
      snapshot.allSessions,
      occurrenceKey,
      block.sourceEntityId,
      occurrenceDate,
    );
    final blockTimes = occurrenceSession == null
        ? (start: block.start, end: block.end)
        : occurrenceTimeRange(occurrenceSession, block.start, block.end);
    final displayDate = toLocalDateString(DateTime.parse(blockTimes.start));
    if (occurrenceSession != null && displayDate != occurrenceDate) {
      continue;
    }
    final dayIndex = dayIndexByDate[displayDate];
    if (dayIndex == null) continue;
    final completedSession = occurrenceSession?.status ==
            TutoringSessionStatus.completed
        ? occurrenceSession
        : resolveCompletedSession(
            snapshot.allSessions
                .where((item) => item.status == TutoringSessionStatus.completed)
                .toList(),
            occurrenceKey,
            block.sourceEntityId,
            occurrenceDate,
          );
    final completionStatus = completedSession != null ? 'completed' : 'pending';
    var durationMinutes = occurrenceSession?.durationMinutes ?? 0;
    if (durationMinutes <= 0) {
      durationMinutes = completedSession?.durationMinutes ?? 0;
    }
    if (durationMinutes <= 0) {
      durationMinutes =
          durationMinutesFromRange(blockTimes.start, blockTimes.end);
      if (durationMinutes <= 0) durationMinutes = 60;
    }
    double? salaryAmount;
    final pendingManual = occurrenceSession == null
        ? null
        : recordBySessionId[occurrenceSession.id];
    if (completedSession != null) {
      salaryAmount = salaryForSession(
        session: completedSession,
        tutoringClass: tutoringClass,
        lookup: lookup,
        trialLookup: trialLookup,
        institutions: snapshot.institutions,
        salaryRecord: recordBySessionId[completedSession.id],
        priorCompletedHours: priorCompletedRegularHoursFromList(
          sessions: snapshot.allSessions,
          current: completedSession,
        ),
      );
    } else if (pendingManual?.adjustedAmount != null) {
      salaryAmount = effectiveRecordAmount(
        pendingManual!.calculatedAmount,
        pendingManual.adjustedAmount,
      );
    } else if (tutoringClass != null &&
        durationMinutes > 0 &&
        (tutoringClass.gradeLevel.isNotEmpty ||
            hasCustomHourlyRate(tutoringClass.customHourlyRate))) {
      final institutionHourlyRate =
          hasCustomHourlyRate(tutoringClass.customHourlyRate)
              ? null
              : resolveInstitutionHourlyRate(
                  tutoringClass.gradeLevel,
                  tutoringClass.institutionId,
                  lookup,
                );
      final institution =
          institutionById(snapshot.institutions)[tutoringClass.institutionId];
      final phantom = TutoringSession(
        id: 'pending:${occurrenceKey}',
        classId: tutoringClass.id,
        scheduledAt: blockTimes.start,
        actualStart: null,
        actualEnd: null,
        status: TutoringSessionStatus.scheduled,
        durationMinutes: durationMinutes,
        lessonType: LessonType.regular,
        occurrenceKey: occurrenceKey,
        notes: '',
        linkedScheduleId: block.sourceEntityId,
        completionSnapshot: null,
      );
      salaryAmount = calculateSessionSalary(
        gradeLevel: tutoringClass.gradeLevel,
        lessonType: 'regular',
        durationMinutes: durationMinutes,
        customHourlyRate: tutoringClass.customHourlyRate,
        institutionHourlyRate: institutionHourlyRate,
        studentHourBonusRule: institution?.studentHourBonusRule,
        priorCompletedHours: priorCompletedRegularHoursFromList(
          sessions: snapshot.allSessions,
          current: phantom,
        ),
      );
    }
    final activeSession =
        occurrenceSession?.status == TutoringSessionStatus.completed
            ? occurrenceSession
            : (completedSession ?? occurrenceSession);
    final isRescheduled =
        activeSession?.status == TutoringSessionStatus.rescheduled ||
            (activeSession != null && displayDate != occurrenceDate);
    final displaySession = completedSession ?? activeSession;
    final display = tutoringAgendaDisplayFields(
      displaySession,
      tutoringClass,
      completionStatus,
    );
    days[dayIndex].blocks.add(
          AgendaBlock(
            id: 'tutoring:${block.id}',
            title: tutoringTitleWithInstitution(
              display.className,
              tutoringClass,
              snapshot.institutions,
            ),
            start: blockTimes.start,
            end: blockTimes.end,
            category: AgendaCategory.tutoring,
            meta: AgendaBlockMeta(
              className: display.className,
              gradeLevel: display.gradeLevel,
              subject: display.subject,
              location: display.location,
              scheduleId: block.sourceEntityId,
              classId: tutoringClass?.id ?? schedule?.classId,
              occurrenceDate:
                  activeSession != null ? displayDate : occurrenceDate,
              occurrenceKey: completedSession?.occurrenceKey ??
                  occurrenceSession?.occurrenceKey ??
                  occurrenceKey,
              lessonType: 'regular',
              completionStatus: completionStatus,
              sessionId: activeSession?.id,
              sessionStatus: activeSession == null
                  ? null
                  : activeSession.isNoShow
                      ? 'no_show'
                      : sessionStatusToSql(activeSession.status),
              rescheduledSession: isRescheduled,
              salaryAmount: salaryAmount,
              durationMinutes: durationMinutes,
              salarySettled: settledSessionIds.contains(completedSession?.id),
              toggleable: true,
            )
                .merge(institutionGradeMeta(
                    tutoringClass, snapshot.institutions, display.gradeLevel))
                .merge(display.profile.toAgendaMeta())
                .merge(studentColorMeta(tutoringClass)),
          ),
        );
  }

  for (final session in snapshot.weekSessions) {
    if (session.lessonType != LessonType.trial ||
        session.status == TutoringSessionStatus.cancelled) {
      continue;
    }
    final start = DateTime.parse(session.actualStart ?? session.scheduledAt);
    final minutes = session.durationMinutes ?? 40;
    final end = session.actualEnd != null
        ? DateTime.parse(session.actualEnd!)
        : start.add(Duration(minutes: minutes));
    final dayIndex = dayIndexByDate[toLocalDateString(start)];
    if (dayIndex == null) continue;
    final tutoringClass = classById[session.classId];
    TrialLessonDetail? trialDetail;
    for (final item in snapshot.trialLessons) {
      if (item.sessionId == session.id) {
        trialDetail = item;
        break;
      }
    }
    final completionStatus = session.status == TutoringSessionStatus.completed
        ? 'completed'
        : 'pending';
    final durationMinutes =
        (session.durationMinutes != null && session.durationMinutes! > 0)
            ? session.durationMinutes!
            : (end.difference(start).inMinutes.abs().clamp(1, 24 * 60));
    final salaryAmount = salaryForSession(
      session: TutoringSession(
        id: session.id,
        classId: session.classId,
        scheduledAt: session.scheduledAt,
        actualStart: session.actualStart,
        actualEnd: session.actualEnd,
        status: session.status,
        durationMinutes: durationMinutes,
        lessonType: session.lessonType,
        occurrenceKey: session.occurrenceKey,
        notes: session.notes,
        linkedScheduleId: session.linkedScheduleId,
        completionSnapshot: session.completionSnapshot,
        trialKind: session.trialKind,
      ),
      tutoringClass: tutoringClass,
      lookup: lookup,
      trialLookup: trialLookup,
      institutions: snapshot.institutions,
      institutionId: trialDetail?.institutionId,
      gradeLevel: trialDetail?.gradeLevel,
      salaryRecord: recordBySessionId[session.id],
      priorCompletedHours: priorCompletedRegularHoursFromList(
        sessions: snapshot.allSessions,
        current: session,
      ),
    );
    final display =
        tutoringAgendaDisplayFields(session, tutoringClass, completionStatus);
    final studentName = extractTrialStudentName(session.notes);
    days[dayIndex].blocks.add(
          AgendaBlock(
            id: 'tutoring:trial:${session.id}',
            title: tutoringTitleWithInstitution(
              studentName.isEmpty
                  ? trialSessionTitle(notes: session.notes)
                  : studentName,
              tutoringClass,
              snapshot.institutions,
              '试听课',
            ),
            start: start.toUtc().toIso8601String(),
            end: end.toUtc().toIso8601String(),
            category: AgendaCategory.tutoring,
            meta: AgendaBlockMeta(
              className: studentName.isEmpty ? display.className : studentName,
              classId: session.classId,
              gradeLevel: display.gradeLevel,
              subject: display.subject,
              location: display.location,
              lessonType: 'trial',
              completionStatus: completionStatus,
              sessionId: session.id,
              trialKind: session.trialKind,
              trialConverted: isTrialSessionConverted(session.notes),
              trialRewardPending: isTrialConversionRewardPending(session.notes),
              trialRewardGranted: isTrialConversionRewardGranted(session.notes),
              salaryAmount: salaryAmount,
              durationMinutes: durationMinutes,
              salarySettled:
                  session.status == TutoringSessionStatus.completed &&
                      settledSessionIds.contains(session.id),
              toggleable: true,
            )
                .merge(institutionGradeMeta(
                    tutoringClass, snapshot.institutions, display.gradeLevel))
                .merge(display.profile.toAgendaMeta())
                .merge(studentColorMeta(tutoringClass)),
          ),
        );
  }

  var rendered = expandRenderedTutoringSessionIds(days, snapshot.allSessions);

  for (final session in snapshot.weekSessions) {
    if (rendered.contains(session.id)) continue;
    if (!isWeekAgendaScheduleSession(session)) continue;
    final schedule = session.linkedScheduleId == null
        ? null
        : scheduleById[session.linkedScheduleId];
    final scheduleMissing =
        session.linkedScheduleId != null && schedule == null;
    if (session.linkedScheduleId != null && !scheduleMissing) {
      final templateDate = occurrenceKeyTemplateDate(session.occurrenceKey) ??
          toLocalDateString(DateTime.parse(session.scheduledAt));
      final occurrenceKey = session.occurrenceKey ??
          buildOccurrenceKey(session.linkedScheduleId!, templateDate);
      if (session.status != TutoringSessionStatus.completed &&
          hasCompletedSiblingSession(snapshot.allSessions, session)) {
        // 同 occurrence / 同显示日已有记课完成时，不再挂 rescheduled/scheduled。
        continue;
      }
      if (isScheduleOccurrenceBlockRendered(
        days,
        session.linkedScheduleId!,
        templateDate,
        occurrenceKey,
      )) {
        continue;
      }
    }
    _appendTutoringSessionBlock(
      days: days,
      dayIndexByDate: dayIndexByDate,
      session: session,
      classById: classById,
      scheduleById: scheduleById,
      lookup: lookup,
      trialLookup: trialLookup,
      institutions: snapshot.institutions,
      allSessions: snapshot.allSessions,
      settledSessionIds: settledSessionIds,
      recordBySessionId: recordBySessionId,
      orphanSession: true,
    );
  }

  for (final task in snapshot.customTasks) {
    if (task.status == CustomTaskStatus.skipped) continue;
    final start = DateTime.tryParse(task.scheduledAt);
    if (start == null ||
        start.isBefore(weekStart) ||
        !start.isBefore(weekEnd)) {
      continue;
    }
    final dayIndex = dayIndexByDate[toLocalDateString(start)];
    if (dayIndex == null) continue;
    final end = start.add(Duration(minutes: task.durationMinutes));
    final typePrefix = task.typeLabel.trim();
    final title =
        typePrefix.isEmpty ? task.title : '$typePrefix · ${task.title}';
    days[dayIndex].blocks.add(
          AgendaBlock(
            id: 'custom:${task.id}',
            title: title,
            start: start.toUtc().toIso8601String(),
            end: end.toUtc().toIso8601String(),
            category: AgendaCategory.custom,
            meta: AgendaBlockMeta(
              customTaskId: task.id,
              typeLabel: task.typeLabel,
              taskTitle: task.title,
              taskColor: task.color,
              blockFillColor: snapshot.customCompletedFill,
              blockAccentColor: snapshot.customCompletedAccent,
              completionStatus: task.status == CustomTaskStatus.done
                  ? 'completed'
                  : 'pending',
              salaryAmount: task.payableSalary > 0 ? task.payableSalary : null,
              className: task.notes.isEmpty ? null : task.notes,
              toggleable: true,
            ),
          ),
        );
  }

  for (final day in days) {
    day.blocks.sort((left, right) => left.start.compareTo(right.start));
  }

  return WeekAgenda(
    weekIndex: weekIndex,
    teachingWeek: resolvedTeachingWeek,
    weekStart: weekStart.toUtc().toIso8601String(),
    weekEnd: weekEnd.toUtc().toIso8601String(),
    rangeLabel:
        '${toLocalDateString(weekStart)} — ${toLocalDateString(weekEndDisplay)}',
    days: days,
    gridStartHour: gridStartHour,
    gridEndHour: gridEndHour,
    alignmentWarning: semester == null
        ? null
        : buildWeekAlignmentWarning(semester, weekStartKey),
  );
}

void _appendTutoringSessionBlock({
  required List<WeekAgendaDay> days,
  required Map<String, int> dayIndexByDate,
  required TutoringSession session,
  required Map<String, TutoringClass> classById,
  required Map<String, TutoringSchedule> scheduleById,
  required InstitutionRateLookup lookup,
  required InstitutionRateLookup trialLookup,
  required List<SalaryInstitution> institutions,
  required List<TutoringSession> allSessions,
  required Set<String> settledSessionIds,
  required Map<String, SalaryRecord> recordBySessionId,
  required bool orphanSession,
}) {
  if (isConversionRewardSession(
    lessonType: lessonTypeToSql(session.lessonType),
    notes: session.notes,
  )) {
    return;
  }
  final start = DateTime.tryParse(session.actualStart ?? session.scheduledAt);
  if (start == null) return;
  final dayIndex = dayIndexByDate[toLocalDateString(start)];
  if (dayIndex == null) return;
  final tutoringClass = classById[session.classId];
  final schedule = session.linkedScheduleId == null
      ? null
      : scheduleById[session.linkedScheduleId];
  final scheduleMissing = session.linkedScheduleId != null && schedule == null;
  final fallbackEnd = start.add(
    Duration(minutes: session.durationMinutes ?? 40),
  );
  final blockTimes = occurrenceTimeRange(
    session,
    session.scheduledAt,
    fallbackEnd.toUtc().toIso8601String(),
  );
  final displayDate = toLocalDateString(DateTime.parse(blockTimes.start));
  final templateDate =
      session.occurrenceKey != null && session.occurrenceKey!.contains(':')
          ? session.occurrenceKey!.split(':').skip(1).join(':')
          : null;
  final completionStatus = session.status == TutoringSessionStatus.completed
      ? 'completed'
      : 'pending';
  final display =
      tutoringAgendaDisplayFields(session, tutoringClass, completionStatus);
  var durationMinutes = session.durationMinutes ?? 0;
  if (durationMinutes <= 0) {
    durationMinutes =
        durationMinutesFromRange(blockTimes.start, blockTimes.end);
  }
  final salaryAmount = salaryForSession(
    session: TutoringSession(
      id: session.id,
      classId: session.classId,
      scheduledAt: session.scheduledAt,
      actualStart: session.actualStart,
      actualEnd: session.actualEnd,
      status: session.status,
      durationMinutes: durationMinutes,
      lessonType: session.lessonType,
      occurrenceKey: session.occurrenceKey,
      notes: session.notes,
      linkedScheduleId: session.linkedScheduleId,
      completionSnapshot: session.completionSnapshot,
      trialKind: session.trialKind,
    ),
    tutoringClass: tutoringClass,
    lookup: lookup,
    trialLookup: trialLookup,
    institutions: institutions,
    salaryRecord: recordBySessionId[session.id],
    priorCompletedHours: priorCompletedRegularHoursFromList(
      sessions: allSessions,
      current: session,
    ),
  );
  days[dayIndex].blocks.add(
        AgendaBlock(
          id: 'tutoring:session:${session.id}',
          title: tutoringTitleWithInstitution(
            display.className,
            tutoringClass,
            institutions,
          ),
          start: blockTimes.start,
          end: blockTimes.end,
          category: AgendaCategory.tutoring,
          meta: AgendaBlockMeta(
            className: display.className,
            gradeLevel: display.gradeLevel,
            subject: display.subject,
            location: display.location,
            scheduleId: session.linkedScheduleId,
            classId: session.classId,
            occurrenceDate: displayDate,
            occurrenceKey: session.occurrenceKey ??
                (session.linkedScheduleId == null
                    ? null
                    : buildOccurrenceKey(
                        session.linkedScheduleId!,
                        templateDate ?? displayDate,
                      )),
            lessonType: lessonTypeToSql(session.lessonType),
            completionStatus: completionStatus,
            sessionId: session.id,
            sessionStatus: session.isNoShow
                ? 'no_show'
                : sessionStatusToSql(session.status),
            rescheduledSession:
                session.status == TutoringSessionStatus.rescheduled ||
                    (templateDate != null && templateDate != displayDate),
            salaryAmount: salaryAmount,
            durationMinutes: durationMinutes,
            salarySettled: completionStatus == 'completed' &&
                settledSessionIds.contains(session.id),
            toggleable: true,
            orphanSession: orphanSession &&
                (session.linkedScheduleId == null || scheduleMissing),
            scheduleMissing: scheduleMissing,
          )
              .merge(institutionGradeMeta(
                  tutoringClass, institutions, display.gradeLevel))
              .merge(display.profile.toAgendaMeta())
              .merge(studentColorMeta(tutoringClass)),
        ),
      );
}
