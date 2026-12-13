import 'package:teacher_time_manager/domain/models/stats_center.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/institution_salary.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';
import 'package:teacher_time_manager/domain/services/schedule_occurrences.dart';
import 'package:teacher_time_manager/domain/services/stats_center_period.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/week_agenda_aggregator.dart';

const _historyLimit = 12;
const _futureMonths = 18;

class StatsCenterService {
  const StatsCenterService();

  StatsCenterBundle build({
    required StatsCenterSource source,
    required StatsCenterPeriodKind kind,
    StatsDetailTarget? focus,
  }) {
    final bounds = statsCenterBounds(
      kind: kind,
      anchor: source.now,
      semester: source.semester,
    );
    final current = _slice(source, bounds, focus);
    final previousBounds = previousStatsCenterBounds(
      bounds,
      semester: source.semester,
    );
    final previous =
        previousBounds == null ? null : _slice(source, previousBounds, focus);
    return StatsCenterBundle(
      kind: kind,
      periodLabel: statsCenterPeriodKindLabel(kind),
      current: current,
      previous: previous,
      history: _history(source, bounds, previousBounds, focus),
      forecast: _forecast(source, bounds, focus),
      openInPeriod: _booked(
        source: source,
        start: bounds.start,
        end: bounds.end,
        label: '本周期未完成',
        now: source.now,
        focus: focus,
        dropPastOccurrences: true,
      ),
    );
  }
}

double statsSeriesValue(StatsSlice slice, StatsCenterSeries series) {
  return switch (series) {
    StatsCenterSeries.income => slice.adjusted,
    StatsCenterSeries.sessions => slice.sessionsCount.toDouble(),
    StatsCenterSeries.countedHours => slice.countedHours,
    StatsCenterSeries.duration => slice.durationMinutes / 60,
    StatsCenterSeries.students => slice.studentCount.toDouble(),
    StatsCenterSeries.institutions => slice.institutionCount.toDouble(),
    StatsCenterSeries.conversion => (slice.conversion.rate ?? 0) * 100,
  };
}

double? statsForecastValue(
    StatsBookedSummary booked, StatsCenterSeries series) {
  if (booked.none) return null;
  return switch (series) {
    StatsCenterSeries.income => booked.estimatedSalary,
    StatsCenterSeries.sessions => booked.sessions.toDouble(),
    StatsCenterSeries.countedHours => booked.countedHours,
    StatsCenterSeries.duration => booked.durationMinutes / 60,
    StatsCenterSeries.students => null,
    StatsCenterSeries.institutions => null,
    StatsCenterSeries.conversion => null,
  };
}

bool statsForecastApplies(StatsCenterSeries series) {
  return series != StatsCenterSeries.students &&
      series != StatsCenterSeries.institutions &&
      series != StatsCenterSeries.conversion;
}

List<StatsSlice> _history(
  StatsCenterSource source,
  StatsCenterBounds current,
  StatsCenterBounds? previous,
  StatsDetailTarget? focus,
) {
  if (current.kind == StatsCenterPeriodKind.all) {
    return _yearlyHistory(source, current, focus);
  }
  final earliest = _earliestCompleted(source);
  if (earliest == null) return const [];
  final found = <StatsSlice>[];
  var cursor = previous == null
      ? null
      : previousStatsCenterBounds(previous, semester: source.semester);
  for (var step = 0;
      cursor != null && step < 260 && found.length < _historyLimit;
      step++) {
    if (!cursor.end.isAfter(earliest)) break;
    final slice = _slice(source, cursor, focus);
    if (!slice.empty) found.add(slice);
    cursor = previousStatsCenterBounds(cursor, semester: source.semester);
  }
  return found;
}

DateTime? _earliestCompleted(StatsCenterSource source) {
  DateTime? earliest;
  for (final session in source.sessions) {
    final at = _completedAt(session);
    if (at == null) continue;
    if (earliest == null || at.isBefore(earliest)) earliest = at;
  }
  return earliest;
}

List<StatsSlice> _yearlyHistory(
  StatsCenterSource source,
  StatsCenterBounds current,
  StatsDetailTarget? focus,
) {
  final years = <int>{};
  for (final session in source.sessions) {
    final at = _completedAt(session);
    if (at == null) continue;
    if (at.isBefore(current.start) || !at.isBefore(current.end)) continue;
    years.add(at.year);
  }
  final ordered = years.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final year in ordered.take(_historyLimit))
      _slice(
        source,
        statsCenterBounds(
          kind: StatsCenterPeriodKind.year,
          anchor: DateTime(year, 6, 1),
          semester: source.semester,
        ),
        focus,
      ),
  ];
}

StatsBookedSummary _forecast(
  StatsCenterSource source,
  StatsCenterBounds current,
  StatsDetailTarget? focus,
) {
  final next = nextStatsCenterBounds(current, semester: source.semester);
  if (next != null) {
    return _booked(
      source: source,
      start: next.start,
      end: next.end,
      label: '${next.label}已排课程',
      now: source.now,
      focus: focus,
      dropPastOccurrences: false,
    );
  }
  final start = current.end;
  final end = DateTime(start.year, start.month + _futureMonths, start.day);
  return _booked(
    source: source,
    start: start,
    end: end,
    label: '未来已排课程（明日起 $_futureMonths 个月内）',
    now: source.now,
    focus: focus,
    dropPastOccurrences: false,
  );
}

StatsSlice _slice(
  StatsCenterSource source,
  StatsCenterBounds bounds,
  StatsDetailTarget? focus,
) {
  final classById = {for (final item in source.classes) item.id: item};
  final institutions = institutionById(source.institutions);
  final records = {for (final item in source.records) item.sessionId: item};
  final buckets = _emptyBuckets(bounds);
  final byInstitution = <String, _Party>{};
  final byStudent = <String, _Party>{};
  final lines = <StatsSessionLine>[];
  final students = <String>{};
  final trials = <String>{};
  final converted = <String>{};
  final hourMinutes = List<int>.filled(24, 0);
  var sessionsCount = 0;
  var teachingSessions = 0;
  var countedHours = 0.0;
  var durationMinutes = 0;
  var calculated = 0.0;
  var adjusted = 0.0;
  var settled = 0.0;
  var unsettled = 0.0;
  var weekdayMinutes = 0;
  var weekendMinutes = 0;

  for (final session in source.sessions) {
    final at = _completedAt(session);
    if (at == null) continue;
    if (at.isBefore(bounds.start) || !at.isBefore(bounds.end)) continue;
    if (isConversionRewardSession(
      lessonType: lessonTypeToSql(session.lessonType),
      notes: session.notes,
    )) {
      continue;
    }
    final tutoringClass = classById[session.classId];
    final institutionId = _institutionId(source, session, tutoringClass);
    final studentKey =
        _studentKey(session, tutoringClass, institutionId, classById);
    if (!_matches(focus, institutionId, studentKey)) continue;
    final institution = institutions[institutionId];
    final record = records[session.id];
    final calculatedAmount = record?.calculatedAmount ?? 0;
    final adjustedAmount = record == null
        ? calculatedAmount
        : effectiveRecordAmount(record.calculatedAmount, record.adjustedAmount);
    final isSettled = record?.isSettled ?? false;
    final minutes = session.isNoShow ? 0 : (session.durationMinutes ?? 0);
    final hours = _countedHours(session, institution);
    final studentName = _studentName(session, tutoringClass, classById);
    final institutionName = _institutionName(institutionId, institutions);

    sessionsCount += 1;
    countedHours += hours;
    calculated += calculatedAmount;
    adjusted += adjustedAmount;
    if (isSettled) {
      settled += adjustedAmount;
    } else {
      unsettled += adjustedAmount;
    }
    if (!session.isNoShow) {
      teachingSessions += 1;
      durationMinutes += minutes;
      if (at.weekday >= DateTime.saturday) {
        weekendMinutes += minutes;
      } else {
        weekdayMinutes += minutes;
      }
      hourMinutes[at.hour] += minutes;
    }
    students.add(studentKey);
    final trial = session.lessonType == LessonType.trial;
    final didConvert = trial && isTrialSessionConverted(session.notes);
    if (trial) trials.add(studentKey);
    if (didConvert) converted.add(studentKey);

    final line = StatsSessionLine(
      id: session.id,
      date: toLocalDateString(at),
      studentKey: studentKey,
      studentName: studentName,
      institutionId: institutionId,
      institutionName: institutionName,
      durationMinutes: session.durationMinutes ?? 0,
      countedHours: roundMoney(hours),
      calculated: roundMoney(calculatedAmount),
      adjusted: roundMoney(adjustedAmount),
      settled: isSettled,
      notes: session.notes,
      isTrial: trial,
      converted: didConvert,
      isNoShow: session.isNoShow,
    );
    lines.add(line);
    _addParty(
      byInstitution,
      institutionId,
      institutionName,
      line,
      studentKey,
      trial,
      didConvert,
      institutionName,
    );
    _addParty(
      byStudent,
      studentKey,
      studentName,
      line,
      studentKey,
      trial,
      didConvert,
      institutionName,
    );
    _addBucket(buckets, at, hours, minutes, adjustedAmount);
  }
  if (bounds.kind == StatsCenterPeriodKind.all) {
    _fillMonthGaps(buckets);
  }

  final linked = lines
      .where((line) => converted.contains(line.studentKey))
      .fold<double>(0, (sum, line) => sum + line.adjusted);
  lines.sort((a, b) {
    final byDate = b.date.compareTo(a.date);
    return byDate != 0 ? byDate : a.studentName.compareTo(b.studentName);
  });

  return StatsSlice(
    label: bounds.label,
    start: bounds.start,
    end: bounds.end,
    sessionsCount: sessionsCount,
    teachingSessions: teachingSessions,
    countedHours: roundMoney(countedHours),
    durationMinutes: durationMinutes,
    calculated: roundMoney(calculated),
    adjusted: roundMoney(adjusted),
    settled: roundMoney(settled),
    unsettled: roundMoney(unsettled),
    studentCount: students.length,
    institutionCount: byInstitution.length,
    institutions: _partyRows(byInstitution),
    students: _partyRows(byStudent),
    sessions: lines,
    buckets: [
      for (final bucket in buckets)
        StatsBucket(
          label: bucket.label,
          sessions: bucket.sessions,
          countedHours: roundMoney(bucket.countedHours),
          durationMinutes: bucket.durationMinutes,
          adjusted: roundMoney(bucket.adjusted),
        ),
    ],
    conversion: StatsConversion(
      trialPeople: trials.length,
      convertedPeople: converted.length,
      rate: trials.isEmpty ? null : converted.length / trials.length,
      linkedAdjusted: roundMoney(linked),
    ),
    time: StatsTimePortrait(
      weekdayMinutes: weekdayMinutes,
      weekendMinutes: weekendMinutes,
      averageMinutes: teachingSessions == 0
          ? null
          : (durationMinutes / teachingSessions).round(),
      busiestLabel: _busiest(hourMinutes),
    ),
    empty: sessionsCount == 0,
  );
}

StatsBookedSummary _booked({
  required StatsCenterSource source,
  required DateTime start,
  required DateTime end,
  required String label,
  required DateTime now,
  required StatsDetailTarget? focus,
  required bool dropPastOccurrences,
}) {
  final classById = {for (final item in source.classes) item.id: item};
  final institutions = institutionById(source.institutions);
  final lines = <StatsSessionLine>[];
  final students = <String>{};
  var countedHours = 0.0;
  var durationMinutes = 0;
  var priced = 0.0;
  var pricedCount = 0;
  var unpriced = 0;
  final seen = <String>{};

  void add({
    required String id,
    required DateTime at,
    required TutoringClass? tutoringClass,
    required int minutes,
    required LessonType lessonType,
    required String notes,
    required String? trialKind,
    required String? occurrenceKey,
  }) {
    if (!seen.add(id)) return;
    final institutionId = tutoringClass == null
        ? unassignedInstitutionId
        : _classInstitutionId(tutoringClass);
    final studentKey = tutoringClass == null
        ? 'missing:$id'
        : _studentKey(
            TutoringSession(
              id: id,
              classId: tutoringClass.id,
              scheduledAt: at.toUtc().toIso8601String(),
              actualStart: null,
              actualEnd: null,
              status: TutoringSessionStatus.scheduled,
              durationMinutes: minutes,
              lessonType: lessonType,
              occurrenceKey: occurrenceKey,
              notes: notes,
              linkedScheduleId: null,
              completionSnapshot: null,
              trialKind: trialKind,
            ),
            tutoringClass,
            institutionId,
            classById,
          );
    if (!_matches(focus, institutionId, studentKey)) return;
    final known = _estimateSalary(
      source: source,
      tutoringClass: tutoringClass,
      institutionId: institutionId,
      at: at,
      minutes: minutes,
      lessonType: lessonType,
      notes: notes,
      trialKind: trialKind,
      id: id,
    );
    final hours = _bookedHours(
      lessonType: lessonType,
      minutes: minutes,
      institution: institutions[institutionId],
    );
    if (known == null) {
      unpriced += 1;
    } else {
      priced += known;
      pricedCount += 1;
    }
    countedHours += hours;
    durationMinutes += minutes;
    students.add(studentKey);
    lines.add(
      StatsSessionLine(
        id: id,
        date: toLocalDateString(at),
        studentKey: studentKey,
        studentName: tutoringClass == null
            ? '未关联学生'
            : _studentName(
                TutoringSession(
                  id: id,
                  classId: tutoringClass.id,
                  scheduledAt: at.toUtc().toIso8601String(),
                  actualStart: null,
                  actualEnd: null,
                  status: TutoringSessionStatus.scheduled,
                  durationMinutes: minutes,
                  lessonType: lessonType,
                  occurrenceKey: occurrenceKey,
                  notes: notes,
                  linkedScheduleId: null,
                  completionSnapshot: null,
                  trialKind: trialKind,
                ),
                tutoringClass,
                classById,
              ),
        institutionId: institutionId,
        institutionName: _institutionName(institutionId, institutions),
        durationMinutes: minutes,
        countedHours: roundMoney(hours),
        calculated: known == null ? 0 : roundMoney(known),
        adjusted: known == null ? 0 : roundMoney(known),
        settled: false,
        notes: notes,
        isTrial: lessonType == LessonType.trial,
        converted: false,
        isNoShow: false,
        salaryKnown: known != null,
      ),
    );
  }

  for (final session in source.sessions) {
    if (session.status != TutoringSessionStatus.scheduled) continue;
    if (isConversionRewardSession(
      lessonType: lessonTypeToSql(session.lessonType),
      notes: session.notes,
    )) {
      continue;
    }
    if (hasCompletedSiblingSession(source.sessions, session)) continue;
    final at = DateTime.tryParse(session.scheduledAt)?.toLocal();
    if (at == null || at.isBefore(start) || !at.isBefore(end)) continue;
    final tutoringClass = classById[session.classId];
    add(
      id: session.id,
      at: at,
      tutoringClass: tutoringClass,
      minutes: session.durationMinutes ??
          tutoringClass?.defaultDurationMinutes ??
          60,
      lessonType: session.lessonType,
      notes: session.notes,
      trialKind: session.trialKind,
      occurrenceKey: session.occurrenceKey,
    );
  }

  final occurrences = expandSchedulesInRange(
    source.schedules.where((item) {
      final tutoringClass = classById[item.classId];
      return tutoringClass != null && tutoringClass.isActive;
    }).toList(),
    start: start,
    end: end,
  );
  for (final occurrence in occurrences) {
    if (dropPastOccurrences && occurrence.start.isBefore(now)) continue;
    if (isOccurrenceSkipped(
          source.sessions,
          occurrence.occurrenceKey,
          occurrence.schedule.id,
          occurrence.dateOnly,
        ) ||
        isOccurrenceRelocated(
          source.sessions,
          occurrence.schedule.id,
          occurrence.dateOnly,
        ) ||
        isOccurrenceCompleted(
          source.sessions,
          occurrence.occurrenceKey,
          occurrence.schedule.id,
          occurrence.dateOnly,
        ) ||
        sessionCoversScheduleOccurrence(
          source.sessions,
          occurrence.schedule.id,
          occurrence.dateOnly,
          occurrence.occurrenceKey,
        )) {
      continue;
    }
    final minutes = occurrence.end.difference(occurrence.start).inMinutes;
    final tutoringClass = classById[occurrence.schedule.classId];
    add(
      id: 'schedule:${occurrence.occurrenceKey}',
      at: occurrence.start,
      tutoringClass: tutoringClass,
      minutes: minutes <= 0
          ? (tutoringClass?.defaultDurationMinutes ?? 60)
          : minutes,
      lessonType: LessonType.regular,
      notes: '',
      trialKind: null,
      occurrenceKey: occurrence.occurrenceKey,
    );
  }

  lines.sort((a, b) => a.date.compareTo(b.date));
  final salary = pricedCount == 0 ? null : roundMoney(priced);
  return StatsBookedSummary(
    label: label,
    sessions: lines.length,
    countedHours: roundMoney(countedHours),
    durationMinutes: durationMinutes,
    bookedStudents: students.length,
    estimatedSalary: salary,
    unpricedSessions: unpriced,
    lines: lines,
  );
}

double? _estimateSalary({
  required StatsCenterSource source,
  required TutoringClass? tutoringClass,
  required String institutionId,
  required DateTime at,
  required int minutes,
  required LessonType lessonType,
  required String notes,
  required String? trialKind,
  required String id,
}) {
  if (tutoringClass == null) return null;
  if (source.rulesClassIds.contains(tutoringClass.id)) return null;
  final institution = institutionById(source.institutions)[institutionId];
  final bonus = institution?.studentHourBonusRule;
  final lookup = buildInstitutionRateLookup(source.institutions);
  final trialLookup = buildInstitutionTrialRateLookup(source.institutions);
  final custom = tutoringClass.customHourlyRate;
  final phantom = TutoringSession(
    id: id,
    classId: tutoringClass.id,
    scheduledAt: at.toUtc().toIso8601String(),
    actualStart: null,
    actualEnd: null,
    status: TutoringSessionStatus.scheduled,
    durationMinutes: minutes,
    lessonType: lessonType,
    occurrenceKey: null,
    notes: notes,
    linkedScheduleId: null,
    completionSnapshot: null,
    trialKind: trialKind,
  );
  return calculateSessionSalary(
    gradeLevel: tutoringClass.gradeLevel,
    lessonType: lessonTypeToSql(lessonType),
    durationMinutes: minutes,
    customHourlyRate: custom,
    institutionHourlyRate: hasCustomHourlyRate(custom)
        ? null
        : resolveInstitutionHourlyRate(
            tutoringClass.gradeLevel,
            institutionId == unassignedInstitutionId ? null : institutionId,
            lookup,
          ),
    institutionTrialRate: hasCustomHourlyRate(custom)
        ? null
        : resolveInstitutionTrialRate(
            tutoringClass.gradeLevel,
            institutionId == unassignedInstitutionId ? null : institutionId,
            trialLookup,
          ),
    studentHourBonusRule: bonus,
    priorCompletedHours:
        bonus != null && bonus.isUsable && lessonType == LessonType.regular
            ? priorCompletedRegularHoursFromList(
                sessions: source.sessions,
                current: phantom,
              )
            : 0,
    trialKind: trialKind,
    trialConverted: isTrialSessionConverted(notes),
  );
}

double _countedHours(TutoringSession session, SalaryInstitution? institution) {
  if (session.isNoShow) return 0;
  final minutes = session.durationMinutes ?? 0;
  if (session.lessonType == LessonType.trial) {
    if (institution?.studentHourBonusRule?.hasTrialFlat == true) return 0;
    return trialCountedHours(minutes);
  }
  return minutes / 60;
}

double _bookedHours({
  required LessonType lessonType,
  required int minutes,
  required SalaryInstitution? institution,
}) {
  if (lessonType == LessonType.trial) {
    if (institution?.studentHourBonusRule?.hasTrialFlat == true) return 0;
    return trialCountedHours(minutes);
  }
  return minutes / 60;
}

DateTime? _completedAt(TutoringSession session) {
  if (session.status != TutoringSessionStatus.completed ||
      session.durationMinutes == null) {
    return null;
  }
  return DateTime.tryParse(session.actualStart ?? session.scheduledAt)
      ?.toLocal();
}

String _institutionId(
  StatsCenterSource source,
  TutoringSession session,
  TutoringClass? tutoringClass,
) {
  final own = source.sessionInstitutionIds[session.id]?.trim();
  if (own != null && own.isNotEmpty) return own;
  return _classInstitutionId(tutoringClass);
}

String _classInstitutionId(TutoringClass? tutoringClass) {
  final id = tutoringClass?.institutionId?.trim();
  if (id == null || id.isEmpty) return unassignedInstitutionId;
  return id;
}

String _institutionName(
  String institutionId,
  Map<String, SalaryInstitution> institutions,
) {
  if (institutionId == unassignedInstitutionId) {
    return unassignedInstitutionName;
  }
  return institutions[institutionId]?.name ?? '未知机构';
}

String _studentKey(
  TutoringSession session,
  TutoringClass? tutoringClass,
  String institutionId,
  Map<String, TutoringClass> classById,
) {
  if (session.lessonType == LessonType.trial) {
    final converted = extractConvertedClassId(session.notes);
    if (converted != null && classById.containsKey(converted)) {
      return 'class:$converted';
    }
    final name = extractTrialStudentName(session.notes);
    final label = name.isEmpty ? '未具名试听' : name;
    return 'trial:$institutionId:$label';
  }
  return 'class:${tutoringClass?.id ?? session.classId}';
}

String _studentName(
  TutoringSession session,
  TutoringClass? tutoringClass,
  Map<String, TutoringClass> classById,
) {
  if (session.lessonType == LessonType.trial) {
    final converted = extractConvertedClassId(session.notes);
    final convertedClass = converted == null ? null : classById[converted];
    if (convertedClass != null) return convertedClass.name;
    final name = extractTrialStudentName(session.notes);
    return name.isEmpty ? '未具名试听' : name;
  }
  return tutoringClass?.name ?? session.classId;
}

bool _matches(
    StatsDetailTarget? focus, String institutionId, String studentKey) {
  if (focus == null || focus.kind == StatsDetailKind.metric) return true;
  if (focus.kind == StatsDetailKind.institution) {
    return focus.id == institutionId;
  }
  return focus.id == studentKey;
}

void _addParty(
  Map<String, _Party> target,
  String id,
  String name,
  StatsSessionLine line,
  String studentKey,
  bool trial,
  bool converted,
  String institutionName,
) {
  final party = target.putIfAbsent(id, () => _Party(id, name));
  party.sessions += 1;
  party.hours += line.countedHours;
  if (!line.isNoShow) party.minutes += line.durationMinutes;
  party.calculated += line.calculated;
  party.adjusted += line.adjusted;
  if (line.settled) {
    party.settled += line.adjusted;
  } else {
    party.unsettled += line.adjusted;
  }
  party.students.add(studentKey);
  party.institutionNames.add(institutionName);
  if (trial) party.trials.add(studentKey);
  if (converted) party.converted.add(studentKey);
}

List<StatsPartyRow> _partyRows(Map<String, _Party> source) {
  final rows = [
    for (final party in source.values)
      StatsPartyRow(
        id: party.id,
        name: party.name,
        institutionName: party.institutionNames.join('、'),
        sessions: party.sessions,
        countedHours: roundMoney(party.hours),
        durationMinutes: party.minutes,
        calculated: roundMoney(party.calculated),
        adjusted: roundMoney(party.adjusted),
        settled: roundMoney(party.settled),
        unsettled: roundMoney(party.unsettled),
        studentCount: party.students.length,
        trialPeople: party.trials.length,
        convertedPeople: party.converted.length,
        conversionRate: party.trials.isEmpty
            ? null
            : party.converted.length / party.trials.length,
      ),
  ];
  rows.sort((a, b) {
    final byMoney = b.adjusted.compareTo(a.adjusted);
    return byMoney != 0 ? byMoney : a.name.compareTo(b.name);
  });
  return rows;
}

class _BucketAcc {
  _BucketAcc(this.label, this.start, this.end);
  final String label;
  final DateTime start;
  final DateTime end;
  int sessions = 0;
  double countedHours = 0;
  int durationMinutes = 0;
  double adjusted = 0;
}

List<_BucketAcc> _emptyBuckets(StatsCenterBounds bounds) {
  switch (bounds.kind) {
    case StatsCenterPeriodKind.week:
      return [
        for (var i = 0; i < 7; i++)
          _BucketAcc(
            _weekdayLabel(addCalendarDays(bounds.start, i)),
            addCalendarDays(bounds.start, i),
            addCalendarDays(bounds.start, i + 1),
          ),
      ];
    case StatsCenterPeriodKind.month:
      final days = bounds.end.difference(bounds.start).inDays;
      return [
        for (var i = 0; i < days; i++)
          _BucketAcc(
            '${addCalendarDays(bounds.start, i).day}',
            addCalendarDays(bounds.start, i),
            addCalendarDays(bounds.start, i + 1),
          ),
      ];
    case StatsCenterPeriodKind.year:
      return [
        for (var month = 1; month <= 12; month++)
          _BucketAcc(
            '$month月',
            DateTime(bounds.start.year, month, 1),
            DateTime(bounds.start.year, month + 1, 1),
          ),
      ];
    case StatsCenterPeriodKind.all:
      return [];
  }
}

void _addBucket(
  List<_BucketAcc> buckets,
  DateTime at,
  double hours,
  int minutes,
  double adjusted,
) {
  if (buckets.isEmpty) {
    final start = DateTime(at.year, at.month, 1);
    buckets.add(
      _BucketAcc(
        '${at.year}-${at.month.toString().padLeft(2, '0')}',
        start,
        DateTime(at.year, at.month + 1, 1),
      ),
    );
  }
  _BucketAcc? bucket;
  for (final item in buckets) {
    if (!at.isBefore(item.start) && at.isBefore(item.end)) {
      bucket = item;
      break;
    }
  }
  if (bucket == null) {
    final start = DateTime(at.year, at.month, 1);
    bucket = _BucketAcc(
      '${at.year}-${at.month.toString().padLeft(2, '0')}',
      start,
      DateTime(at.year, at.month + 1, 1),
    );
    buckets.add(bucket);
    buckets.sort((a, b) => a.start.compareTo(b.start));
  }
  bucket.sessions += 1;
  bucket.countedHours += hours;
  bucket.durationMinutes += minutes;
  bucket.adjusted += adjusted;
}

void _fillMonthGaps(List<_BucketAcc> buckets) {
  if (buckets.length < 2) return;
  buckets.sort((a, b) => a.start.compareTo(b.start));
  final filled = <_BucketAcc>[buckets.first];
  for (var i = 1; i < buckets.length; i++) {
    var cursor =
        DateTime(filled.last.start.year, filled.last.start.month + 1, 1);
    while (cursor.isBefore(buckets[i].start)) {
      filled.add(
        _BucketAcc(
          '${cursor.year}-${cursor.month.toString().padLeft(2, '0')}',
          cursor,
          DateTime(cursor.year, cursor.month + 1, 1),
        ),
      );
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
    filled.add(buckets[i]);
  }
  buckets
    ..clear()
    ..addAll(filled);
}

String? _busiest(List<int> hourMinutes) {
  var bestStart = 0;
  var best = 0;
  for (var hour = 0; hour < 24; hour += 2) {
    final total = hourMinutes[hour] + hourMinutes[(hour + 1) % 24];
    if (total > best) {
      best = total;
      bestStart = hour;
    }
  }
  if (best <= 0) return null;
  final end = (bestStart + 2).toString().padLeft(2, '0');
  final start = bestStart.toString().padLeft(2, '0');
  return '$start:00–$end:00';
}

String _weekdayLabel(DateTime date) {
  return switch (date.weekday) {
    DateTime.monday => '周一',
    DateTime.tuesday => '周二',
    DateTime.wednesday => '周三',
    DateTime.thursday => '周四',
    DateTime.friday => '周五',
    DateTime.saturday => '周六',
    _ => '周日',
  };
}

class _Party {
  _Party(this.id, this.name);

  final String id;
  final String name;
  final institutionNames = <String>{};
  int sessions = 0;
  double hours = 0;
  int minutes = 0;
  double calculated = 0;
  double adjusted = 0;
  double settled = 0;
  double unsettled = 0;
  final students = <String>{};
  final trials = <String>{};
  final converted = <String>{};
}
