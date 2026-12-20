import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/student_block_colors.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';

class MonthAgendaSnapshot {
  const MonthAgendaSnapshot({
    required this.tutoringBlocks,
    required this.classes,
    required this.schedules,
    required this.sessions,
    required this.allSessions,
    required this.institutions,
    required this.salaryRecords,
    this.customTasks = const [],
  });

  final List<TimeBlock> tutoringBlocks;
  final List<TutoringClass> classes;
  final List<TutoringSchedule> schedules;
  final List<TutoringSession> sessions;

  /// 含历史课时，供累计课时加价计算 prior hours。
  final List<TutoringSession> allSessions;
  final List<SalaryInstitution> institutions;
  final List<SalaryRecord> salaryRecords;
  final List<CustomTask> customTasks;
}

bool _canEstimateSessionSalary(
    TutoringClass? tutoringClass, int durationMinutes) {
  if (tutoringClass == null || durationMinutes <= 0) return false;
  return tutoringClass.gradeLevel.isNotEmpty ||
      hasCustomHourlyRate(tutoringClass.customHourlyRate);
}

String resolveYearMonth({String? yearMonth, DateTime? anchor}) {
  if (yearMonth != null && RegExp(r'^\d{4}-\d{2}$').hasMatch(yearMonth)) {
    return yearMonth;
  }
  final date = anchor ?? DateTime.now();
  return '${date.year}-${date.month.toString().padLeft(2, '0')}';
}

({int durationMinutes, double? salaryAmount}) _metrics({
  required String startIso,
  required String endIso,
  required TutoringSession? session,
  required TutoringClass? tutoringClass,
  required String lessonType,
  required bool completed,
  required InstitutionRateLookup lookup,
  required InstitutionRateLookup trialLookup,
  required List<SalaryInstitution> institutions,
  required Map<String, SalaryRecord> recordBySessionId,
  required List<TutoringSession> allSessions,
}) {
  var durationMinutes = session?.durationMinutes ?? 0;
  if (durationMinutes <= 0) {
    durationMinutes = durationMinutesFromRange(startIso, endIso);
  }
  if (durationMinutes <= 0) {
    durationMinutes = lessonType == 'trial' ? trialDurationMinutes : 60;
  }
  double? salaryAmount;
  final pricingClass = tutoringClass;
  final record = session == null ? null : recordBySessionId[session.id];
  if (record != null && (completed || record.adjustedAmount != null)) {
    salaryAmount = effectiveRecordAmount(
      record.calculatedAmount,
      record.adjustedAmount,
    );
  } else if (completed &&
      record == null &&
      pricingClass != null &&
      institutionById(institutions)[pricingClass.institutionId]?.rulesMode ==
          true) {
    salaryAmount = null;
  } else if (pricingClass != null &&
      _canEstimateSessionSalary(pricingClass, durationMinutes) &&
      (!completed || session != null)) {
    salaryAmount = _projectedSessionSalary(
      session: session,
      tutoringClass: pricingClass,
      lessonType: lessonType,
      durationMinutes: durationMinutes,
      lookup: lookup,
      trialLookup: trialLookup,
      institutions: institutions,
      allSessions: allSessions,
      fallbackStartIso: completed ? null : startIso,
    );
  }
  return (durationMinutes: durationMinutes, salaryAmount: salaryAmount);
}

double _projectedSessionSalary({
  required TutoringSession? session,
  required TutoringClass tutoringClass,
  required String lessonType,
  required int durationMinutes,
  required InstitutionRateLookup lookup,
  required InstitutionRateLookup trialLookup,
  required List<SalaryInstitution> institutions,
  required List<TutoringSession> allSessions,
  String? fallbackStartIso,
}) {
  final institution =
      institutionById(institutions)[tutoringClass.institutionId];
  final bonusRule = institution?.studentHourBonusRule;
  final priorHours =
      lessonType == 'regular' && bonusRule != null && bonusRule.isUsable
          ? priorCompletedRegularHoursFromList(
              sessions: allSessions,
              current: session ??
                  TutoringSession(
                    id: 'pending:${tutoringClass.id}:$fallbackStartIso',
                    classId: tutoringClass.id,
                    scheduledAt: fallbackStartIso ?? '',
                    actualStart: null,
                    actualEnd: null,
                    status: TutoringSessionStatus.scheduled,
                    durationMinutes: durationMinutes,
                    lessonType: LessonType.regular,
                    occurrenceKey: null,
                    notes: '',
                    linkedScheduleId: null,
                    completionSnapshot: null,
                  ),
            )
          : 0.0;
  return calculateSessionSalary(
    gradeLevel: tutoringClass.gradeLevel,
    lessonType: lessonType,
    durationMinutes: durationMinutes,
    customHourlyRate: tutoringClass.customHourlyRate,
    institutionHourlyRate: hasCustomHourlyRate(tutoringClass.customHourlyRate)
        ? null
        : resolveInstitutionHourlyRate(
            tutoringClass.gradeLevel,
            tutoringClass.institutionId,
            lookup,
          ),
    institutionTrialRate: hasCustomHourlyRate(tutoringClass.customHourlyRate)
        ? null
        : resolveInstitutionTrialRate(
            tutoringClass.gradeLevel,
            tutoringClass.institutionId,
            trialLookup,
          ),
    studentHourBonusRule: bonusRule,
    priorCompletedHours: priorHours,
    trialKind: session?.trialKind,
    trialConverted:
        session == null ? false : isTrialSessionConverted(session.notes),
  );
}

MonthAgenda buildMonthAgenda({
  required MonthAgendaSnapshot snapshot,
  String? yearMonth,
  DateTime? anchor,
  required String todayDateOnly,
}) {
  final resolved = resolveYearMonth(yearMonth: yearMonth, anchor: anchor);
  final parts = resolved.split('-').map(int.parse).toList();
  final year = parts[0];
  final month = parts[1];
  final monthStart = DateTime(year, month, 1);
  final monthEnd = DateTime(year, month + 1, 1);
  final startOffset = (monthStart.weekday + 6) % 7;
  final gridStart = addCalendarDays(monthStart, -startOffset);

  final days = List.generate(42, (index) {
    final date = addCalendarDays(gridStart, index);
    final dateKey = toLocalDateString(date);
    return MonthAgendaDay(
      date: dateKey,
      day: date.day,
      inMonth: date.month == month,
      isToday: dateKey == todayDateOnly,
      blocks: [],
    );
  });
  final dayIndexByDate = {
    for (var i = 0; i < days.length; i++) days[i].date: i,
  };
  final classById = {for (final item in snapshot.classes) item.id: item};
  final scheduleById = {for (final item in snapshot.schedules) item.id: item};
  final lookup = buildInstitutionRateLookup(snapshot.institutions);
  final trialLookup = buildInstitutionTrialRateLookup(snapshot.institutions);
  final recordBySessionId = {
    for (final record in snapshot.salaryRecords) record.sessionId: record,
  };
  final settledSessionIds = {
    for (final record in snapshot.salaryRecords)
      if (record.isSettled) record.sessionId,
  };
  final studentIds = <String>{};

  void pushBlock(String dateKey, AgendaBlock block) {
    final index = dayIndexByDate[dateKey];
    if (index == null) return;
    days[index].blocks.add(block);
    final classId = block.meta?.classId;
    if (classId != null) studentIds.add(classId);
  }

  for (final block in snapshot.tutoringBlocks) {
    final start = DateTime.parse(block.start);
    final occurrenceDate = toLocalDateString(start);
    final schedule = scheduleById[block.sourceEntityId];
    final tutoringClass = schedule == null ? null : classById[schedule.classId];
    final occurrenceKey =
        buildOccurrenceKey(block.sourceEntityId, occurrenceDate);
    if (isOccurrenceSkipped(
          snapshot.sessions,
          occurrenceKey,
          block.sourceEntityId,
          occurrenceDate,
        ) ||
        isOccurrenceRelocated(
          snapshot.sessions,
          block.sourceEntityId,
          occurrenceDate,
        )) {
      continue;
    }
    final occurrenceSession = resolveOccurrenceSession(
      snapshot.sessions,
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
    final completedSession =
        occurrenceSession?.status == TutoringSessionStatus.completed
            ? occurrenceSession
            : resolveCompletedSession(
                snapshot.sessions,
                occurrenceKey,
                block.sourceEntityId,
                occurrenceDate,
              );
    final completed = completedSession != null;
    final metrics = _metrics(
      startIso: blockTimes.start,
      endIso: blockTimes.end,
      session: completedSession ?? occurrenceSession,
      tutoringClass: tutoringClass,
      lessonType: 'regular',
      completed: completed,
      lookup: lookup,
      trialLookup: trialLookup,
      institutions: snapshot.institutions,
      recordBySessionId: recordBySessionId,
      allSessions: snapshot.allSessions,
    );
    pushBlock(
      displayDate,
      AgendaBlock(
        id: 'tutoring:${block.id}',
        title: tutoringTitleWithInstitution(
          tutoringClass?.name,
          tutoringClass,
          snapshot.institutions,
        ),
        start: blockTimes.start,
        end: blockTimes.end,
        category: AgendaCategory.tutoring,
        meta: AgendaBlockMeta(
          className: tutoringClass?.name,
          classId: tutoringClass?.id ?? schedule?.classId,
          gradeLevel: tutoringClass?.gradeLevel,
          subject: tutoringClass?.subject,
          scheduleId: block.sourceEntityId,
          occurrenceDate: displayDate,
          occurrenceKey: completedSession?.occurrenceKey ??
              occurrenceSession?.occurrenceKey ??
              occurrenceKey,
          lessonType: 'regular',
          completionStatus: completed ? 'completed' : 'pending',
          sessionId: (completedSession ?? occurrenceSession)?.id,
          sessionStatus: (completedSession ?? occurrenceSession) == null
              ? null
              : (completedSession ?? occurrenceSession)!.isNoShow
                  ? 'no_show'
                  : sessionStatusToSql(
                      (completedSession ?? occurrenceSession)!.status,
                    ),
          toggleable: true,
          durationMinutes: metrics.durationMinutes,
          salaryAmount: metrics.salaryAmount,
          salarySettled: completedSession != null &&
              settledSessionIds.contains(completedSession.id),
        )
            .merge(
              institutionGradeMeta(
                tutoringClass,
                snapshot.institutions,
                tutoringClass?.gradeLevel,
              ),
            )
            .merge(studentColorMeta(tutoringClass)),
      ),
    );
  }

  final renderedSessionIds = {
    for (final day in days)
      for (final block in day.blocks)
        if (block.meta?.sessionId != null) block.meta!.sessionId!,
  };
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
      for (final session in snapshot.sessions) {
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
          renderedSessionIds.add(session.id);
        }
      }
    }
  }

  for (final session in snapshot.sessions) {
    if (renderedSessionIds.contains(session.id) ||
        session.status == TutoringSessionStatus.cancelled) {
      continue;
    }
    if (session.lessonType == LessonType.trial) {
      final start = DateTime.parse(session.actualStart ?? session.scheduledAt);
      final end = session.actualEnd != null
          ? DateTime.parse(session.actualEnd!)
          : start.add(Duration(minutes: session.durationMinutes ?? 40));
      final tutoringClass = classById[session.classId];
      final studentName = extractTrialStudentName(session.notes);
      final titleName = studentName.isEmpty
          ? trialSessionTitle(notes: session.notes)
          : studentName;
      final completed = session.status == TutoringSessionStatus.completed;
      final metrics = _metrics(
        startIso: start.toUtc().toIso8601String(),
        endIso: end.toUtc().toIso8601String(),
        session: session,
        tutoringClass: tutoringClass,
        lessonType: 'trial',
        completed: completed,
        lookup: lookup,
        trialLookup: trialLookup,
        institutions: snapshot.institutions,
        recordBySessionId: recordBySessionId,
        allSessions: snapshot.allSessions,
      );
      pushBlock(
        toLocalDateString(start),
        AgendaBlock(
          id: 'tutoring:trial:${session.id}',
          title: tutoringTitleWithInstitution(
            titleName,
            tutoringClass,
            snapshot.institutions,
            '试听课',
          ),
          start: start.toUtc().toIso8601String(),
          end: end.toUtc().toIso8601String(),
          category: AgendaCategory.tutoring,
          meta: AgendaBlockMeta(
            className: titleName,
            classId: session.classId,
            gradeLevel: tutoringClass?.gradeLevel,
            lessonType: 'trial',
            completionStatus: completed ? 'completed' : 'pending',
            sessionId: session.id,
            trialKind: session.trialKind,
            trialConverted: isTrialSessionConverted(session.notes),
            toggleable: true,
            durationMinutes: metrics.durationMinutes,
            salaryAmount: metrics.salaryAmount,
            salarySettled: completed && settledSessionIds.contains(session.id),
          )
              .merge(
                institutionGradeMeta(
                  tutoringClass,
                  snapshot.institutions,
                  tutoringClass?.gradeLevel,
                ),
              )
              .merge(studentColorMeta(tutoringClass)),
        ),
      );
      continue;
    }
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
      final occurrenceAlreadyRendered = days.any(
        (day) => day.blocks.any(
          (block) =>
              block.category == AgendaCategory.tutoring &&
              block.meta?.orphanSession != true &&
              (block.meta?.occurrenceKey == occurrenceKey ||
                  (block.meta?.scheduleId == session.linkedScheduleId &&
                      block.meta?.occurrenceDate == templateDate)),
        ),
      );
      if (occurrenceAlreadyRendered) continue;
    }
    if (session.status != TutoringSessionStatus.completed &&
        hasCompletedSiblingSession(snapshot.sessions, session)) {
      continue;
    }
    final tutoringClass = classById[session.classId];
    final times = occurrenceTimeRange(
      session,
      session.scheduledAt,
      DateTime.parse(session.scheduledAt)
          .add(Duration(minutes: session.durationMinutes ?? 60))
          .toUtc()
          .toIso8601String(),
    );
    final dateKey = toLocalDateString(DateTime.parse(times.start));
    if (!dayIndexByDate.containsKey(dateKey)) continue;
    final templateDate = occurrenceKeyTemplateDate(session.occurrenceKey);
    final completed = session.status == TutoringSessionStatus.completed;
    final metrics = _metrics(
      startIso: times.start,
      endIso: times.end,
      session: session,
      tutoringClass: tutoringClass,
      lessonType: 'regular',
      completed: completed,
      lookup: lookup,
      trialLookup: trialLookup,
      institutions: snapshot.institutions,
      recordBySessionId: recordBySessionId,
      allSessions: snapshot.allSessions,
    );
    pushBlock(
      dateKey,
      AgendaBlock(
        id: 'tutoring:session:${session.id}',
        title: tutoringTitleWithInstitution(
          tutoringClass?.name,
          tutoringClass,
          snapshot.institutions,
        ),
        start: times.start,
        end: times.end,
        category: AgendaCategory.tutoring,
        meta: AgendaBlockMeta(
          className: tutoringClass?.name,
          classId: session.classId,
          gradeLevel: tutoringClass?.gradeLevel,
          subject: tutoringClass?.subject,
          scheduleId: session.linkedScheduleId,
          occurrenceDate: dateKey,
          occurrenceKey: session.occurrenceKey ??
              (session.linkedScheduleId == null
                  ? null
                  : buildOccurrenceKey(
                      session.linkedScheduleId!,
                      templateDate ?? dateKey,
                    )),
          lessonType: 'regular',
          completionStatus: completed ? 'completed' : 'pending',
          sessionId: session.id,
          sessionStatus:
              session.isNoShow ? 'no_show' : sessionStatusToSql(session.status),
          rescheduledSession:
              session.status == TutoringSessionStatus.rescheduled ||
                  (templateDate != null && templateDate != dateKey),
          toggleable: true,
          durationMinutes: metrics.durationMinutes,
          salaryAmount: metrics.salaryAmount,
          salarySettled: completed && settledSessionIds.contains(session.id),
          orphanSession: session.linkedScheduleId == null || scheduleMissing,
          scheduleMissing: scheduleMissing,
        )
            .merge(
              institutionGradeMeta(
                tutoringClass,
                snapshot.institutions,
                tutoringClass?.gradeLevel,
              ),
            )
            .merge(studentColorMeta(tutoringClass)),
      ),
    );
  }

  for (final task in snapshot.customTasks) {
    if (task.status == CustomTaskStatus.skipped) continue;
    final start = DateTime.tryParse(task.scheduledAt)?.toLocal();
    if (start == null) continue;
    final end = start.add(Duration(minutes: task.durationMinutes));
    final typePrefix = task.typeLabel.trim();
    pushBlock(
      toLocalDateString(start),
      AgendaBlock(
        id: 'custom:${task.id}',
        title: typePrefix.isEmpty ? task.title : '$typePrefix · ${task.title}',
        start: start.toUtc().toIso8601String(),
        end: end.toUtc().toIso8601String(),
        category: AgendaCategory.custom,
        meta: AgendaBlockMeta(
          customTaskId: task.id,
          typeLabel: task.typeLabel,
          taskTitle: task.title,
          taskColor: task.color,
          completionStatus:
              task.status == CustomTaskStatus.done ? 'completed' : 'pending',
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

  final students = [
    for (final id in studentIds)
      MonthAgendaStudent(
        id: id,
        name: classById[id]?.name.trim().isNotEmpty == true
            ? classById[id]!.name.trim()
            : id,
      ),
  ]..sort((left, right) => left.name.compareTo(right.name));

  return MonthAgenda(
    yearMonth: resolved,
    rangeLabel: '$year年$month月',
    monthStart: toLocalDateString(monthStart),
    monthEnd: toLocalDateString(addCalendarDays(monthEnd, -1)),
    days: days,
    students: students,
  );
}
