import 'package:teacher_time_manager/official/salary/official_salary_operations.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/domain/services/agenda_edit_service.dart';
import 'package:flutter/material.dart';

import 'package:teacher_time_manager/app/app_services.dart';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/llm_settings.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule_context.dart';
import 'package:teacher_time_manager/domain/services/ai_schedule_prompts.dart';
import 'package:teacher_time_manager/domain/services/agenda_conflict_policy.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/lesson_duration_presets.dart';
import 'package:teacher_time_manager/domain/services/openai_compatible_client.dart';
import 'package:teacher_time_manager/domain/services/semester_calendar.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';
import 'package:teacher_time_manager/domain/services/tutoring_service.dart';
import 'package:teacher_time_manager/modules/home/ui/schedule_dates_picker.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/lesson_duration_field.dart';
import 'package:teacher_time_manager/modules/tutoring/ui/rules_institution_dialogs.dart';

class AiScheduleChat extends StatefulWidget {
  const AiScheduleChat({
    super.key,
    required this.tutoring,
    required this.settings,
    required this.clock,
    this.onSaved,
    this.client,
  });

  final TutoringService tutoring;
  final UserSettingsRepository settings;
  final AppClock clock;
  final VoidCallback? onSaved;
  final OpenAiCompatibleClient? client;

  @override
  State<AiScheduleChat> createState() => _AiScheduleChatState();
}

class _AiScheduleChatState extends State<AiScheduleChat> {
  final _input = TextEditingController();
  final _turns = <({bool fromUser, String text, String? protocol})>[];
  List<ResolvedScheduleDraft> _drafts = const [];
  var _busy = false;
  String? _error;
  String? _lastSlotPack;

  String _slotPack({
    required DateTime now,
    required List<TutoringClass> students,
    required AiScheduleSlotQuery query,
  }) {
    final dates = resolveAiSlotDates(
      today: now,
      dates: query.dates,
      weekdays: query.weekdays,
      nextWeek: query.nextWeek,
    );
    final semester = widget.tutoring.repo.activeSemester();
    final from = dates.isEmpty
        ? DateTime(now.year, now.month, now.day)
        : parseDateOnly(dates.first);
    final to = dates.isEmpty
        ? addCalendarDays(from, 8)
        : addCalendarDays(parseDateOnly(dates.last), 1);
    return buildAiScheduleSlotPack(
      today: now,
      query: query,
      students: students,
      schedules: widget.tutoring.repo.listSchedules(),
      schoolEntries: semester == null
          ? const []
          : widget.tutoring.repo.listAllEntries(
              maxTeachingWeek: semester.totalTeachingWeeks,
            ),
      customTasks: widget.tutoring.repo.listCustomTasks(
        fromIso: from.toUtc().toIso8601String(),
        toIso: to.toUtc().toIso8601String(),
      ),
      sessions: widget.tutoring.repo.listSessions(),
      semester: semester,
      schoolOverrides:
          AgendaEditService(widget.tutoring.repo, salary: OfficialSalaryOperations(widget.tutoring.repo)).activeSchoolBlocks(),
      hiddenSchoolKeys:
          AgendaEditService(widget.tutoring.repo, salary: OfficialSalaryOperations(widget.tutoring.repo)).hiddenSchoolKeys(),
    );
  }

  List<AiFreeGap> _gapsOn({required String date}) {
    final day = parseDateOnly(date);
    final semester = widget.tutoring.repo.activeSemester();
    final occupied = collectOccupiedOnDate(
      date: day,
      students: widget.tutoring.listActiveStudents(),
      schedules: widget.tutoring.repo.listSchedules(),
      schoolEntries: semester == null
          ? const []
          : widget.tutoring.repo.listAllEntries(
              maxTeachingWeek: semester.totalTeachingWeeks,
            ),
      customTasks: widget.tutoring.repo.listCustomTasks(
        fromIso: day.toUtc().toIso8601String(),
        toIso: addCalendarDays(day, 1).toUtc().toIso8601String(),
      ),
      sessions: widget.tutoring.repo.listSessions(),
      semester: semester,
      schoolOverrides:
          AgendaEditService(widget.tutoring.repo, salary: OfficialSalaryOperations(widget.tutoring.repo)).activeSchoolBlocks(),
      hiddenSchoolKeys:
          AgendaEditService(widget.tutoring.repo, salary: OfficialSalaryOperations(widget.tutoring.repo)).hiddenSchoolKeys(),
    );
    return listUncutGaps(occupied: occupied, date: date);
  }

  String? _draftSlotProblems({
    required List<AiScheduleItem> items,
    required DateTime now,
    required List<TutoringClass> students,
    required String userText,
    LocalScheduleUnderstanding? understanding,
  }) {
    try {
      final normalized = [
        for (final item in items) normalizeAiScheduleItem(item),
      ];
      final targetLocked = understanding?.hasTargetDay ?? false;
      final dates = <String>{
        for (final item in normalized) item.effectiveFrom,
        if (understanding?.date != null) understanding!.date!,
      };
      if (!targetLocked) {
        final today = DateTime(now.year, now.month, now.day);
        final sunday = addCalendarDays(today, 7 - today.weekday);
        dates.addAll([
          for (var cursor = today;
              !cursor.isAfter(sunday);
              cursor = addCalendarDays(cursor, 1))
            toLocalDateString(cursor),
        ]);
      }
      final gapsByDate = {
        for (final date in dates) date: _gapsOn(date: date),
      };
      final slotProblems = explainAiDraftSlotProblems(
        items: normalized,
        gapsByDate: gapsByDate,
        userSpecifiedTime: userExplicitlySpecifiedTime(userText),
        sandwichSameDayOnly: targetLocked,
        expectedMinutesFor: (item) {
          final matched = matchAiScheduleStudent(
            students: students,
            name: item.studentName,
            classId: item.classId,
          );
          final minutes = matched?.defaultDurationMinutes ?? 60;
          return minutes > 0 ? minutes : 60;
        },
      );
      final missing = explainMissingAiDraftStudents(
        userText: userText,
        items: normalized,
        students: students,
      );
      if (slotProblems == null) return missing;
      if (missing == null) return slotProblems;
      return '$slotProblems\n$missing';
    } on AppException catch (error) {
      return userErrorMessage(error);
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _turns.add((fromUser: true, text: text, protocol: null));
      _input.clear();
      _busy = true;
      _error = null;
      _drafts = const [];
    });
    try {
      final settings = LlmSettings.fromJsonString(
        widget.settings.getPreferences().llmSettingsJson,
      );
      final history =
          _turns.length > 9 ? _turns.sublist(_turns.length - 8) : _turns;
      final now = widget.clock.now();
      final students = widget.tutoring.listActiveStudents();
      final userTexts = [
        for (final turn in _turns)
          if (turn.fromUser) turn.text,
      ];
      final previousUserTexts = userTexts.length > 1
          ? userTexts.sublist(0, userTexts.length - 1)
          : const <String>[];
      if (isNewAiScheduleIntent(text, students: students) ||
          isScheduleDateChangeIntent(text)) {
        _lastSlotPack = null;
      }
      final understanding = resolveLocalScheduleUnderstanding(
        currentText: text,
        previousUserTexts: previousUserTexts,
        today: now,
        students: students,
      );
      if (_lastSlotPack == null &&
          !understanding.hasClockTime &&
          understanding.hasTargetDay) {
        _lastSlotPack = _slotPack(
          now: now,
          students: students,
          query: overlaySlotQueryWithLocal(
            query: const AiScheduleSlotQuery(),
            understanding: understanding,
          ),
        );
      }
      final client = widget.client ?? OpenAiCompatibleClient();
      final messages = buildAiScheduleMessages(
        today: toLocalDateString(now),
        students: students,
        institutions: widget.tutoring.repo.listSalaryInstitutions(),
        history: history,
        windowContext: understanding.summary,
        systemPrompt: resolveAiScheduleSystemPrompt(settings),
        lastSlotPack: understanding.hasClockTime ? null : _lastSlotPack,
      );
      Future<String> complete() {
        return client.completeChat(
          settings: settings,
          messages: messages,
          maxTokens: 2000,
          temperature: 0.2,
          extraBody: const {
            'thinking': {'type': 'disabled'},
          },
        );
      }

      Future<({String raw, AiScheduleReply parsed})> completeParsed() async {
        var raw = await complete();
        try {
          return (raw: raw, parsed: parseAiScheduleReply(raw));
        } catch (_) {
          messages
            ..add({'role': 'assistant', 'content': raw})
            ..add({'role': 'user', 'content': aiScheduleJsonRetryHint});
          raw = await complete();
          return (raw: raw, parsed: parseAiScheduleReply(raw, lenient: true));
        }
      }

      var result = await completeParsed();
      var raw = result.raw;
      var parsed = result.parsed;

      Future<void> fillSlots() async {
        var fills = 0;
        while (parsed.needsSlots && fills < 2) {
          fills += 1;
          final query = overlaySlotQueryWithLocal(
            query: parsed.slotQuery ?? const AiScheduleSlotQuery(),
            understanding: understanding,
          );
          final pack = query.hasDays
              ? _slotPack(now: now, students: students, query: query)
              : '课表查询失败：dates 与 weekdays 都空。请重发 need_slots。';
          if (query.hasDays) _lastSlotPack = pack;
          messages
            ..add({'role': 'assistant', 'content': raw})
            ..add({'role': 'user', 'content': pack});
          result = await completeParsed();
          raw = result.raw;
          parsed = result.parsed;
        }
      }

      List<AiScheduleItem> pinnedItemsOf(AiScheduleReply reply) {
        if (!reply.isDraft) return reply.items;
        var items = pinAiScheduleItemsToLocalDate(
          items: reply.items,
          date: understanding.date,
          weekday: understanding.weekday,
        );
        if (understanding.hasTargetDay && !understanding.hasClockTime) {
          final gaps = _gapsOn(date: understanding.date!);
          items = fitAiScheduleItemsOnDate(
            items: items,
            date: understanding.date!,
            weekday: understanding.weekday!,
            gaps: gaps,
            userSpecifiedTime: false,
            expectedMinutesFor: (item) {
              final matched = matchAiScheduleStudent(
                students: students,
                name: item.studentName,
                classId: item.classId,
              );
              final minutes = matched?.defaultDurationMinutes ?? 60;
              return minutes > 0 ? minutes : 60;
            },
          );
        }
        return items;
      }

      if (parsed.isDraft &&
          _lastSlotPack == null &&
          !understanding.hasClockTime) {
        messages
          ..add({'role': 'assistant', 'content': raw})
          ..add({'role': 'user', 'content': aiScheduleNeedSlotsFirstHint});
        result = await completeParsed();
        raw = result.raw;
        parsed = result.parsed;
      }
      var asks = 0;
      while (asks < 2 &&
          !parsed.isDraft &&
          !parsed.needsSlots &&
          ((replyAsksForClockTime(parsed.reply) &&
                  understanding.hasTargetDay) ||
              (replyAsksWhichStudent(parsed.reply) &&
                  understanding.student != null))) {
        asks += 1;
        if (replyAsksForClockTime(parsed.reply) &&
            understanding.hasTargetDay &&
            _lastSlotPack == null) {
          _lastSlotPack = _slotPack(
            now: now,
            students: students,
            query: overlaySlotQueryWithLocal(
              query: const AiScheduleSlotQuery(),
              understanding: understanding,
            ),
          );
          messages.add({'role': 'user', 'content': _lastSlotPack!});
        }
        final hint =
            replyAsksWhichStudent(parsed.reply) && understanding.student != null
                ? aiScheduleDontAskStudentHint
                : aiScheduleDontAskTimeHint;
        messages
          ..add({'role': 'assistant', 'content': raw})
          ..add({'role': 'user', 'content': hint});
        result = await completeParsed();
        raw = result.raw;
        parsed = result.parsed;
      }
      await fillSlots();
      if (parsed.needsSlots) {
        throw const AppException('模型仍在索取课表，请把需求再说具体一点');
      }
      var items = pinnedItemsOf(parsed);
      String? slotProblems;
      if (parsed.isDraft) {
        slotProblems = _draftSlotProblems(
          items: items,
          now: now,
          students: students,
          userText: understanding.hasClockTime
              ? '${previousUserTexts.join('\n')}\n$text'
              : text,
          understanding: understanding,
        );
        if (slotProblems != null) {
          messages
            ..add({'role': 'assistant', 'content': raw})
            ..add({
              'role': 'user',
              'content': aiScheduleInvalidDraftHint(
                slotProblems,
                targetDayLocked: understanding.hasTargetDay,
              ),
            });
          result = await completeParsed();
          raw = result.raw;
          parsed = result.parsed;
          await fillSlots();
          if (parsed.needsSlots) {
            throw const AppException('模型仍在索取课表，请把需求再说具体一点');
          }
          items = pinnedItemsOf(parsed);
          if (parsed.isDraft) {
            slotProblems = _draftSlotProblems(
              items: items,
              now: now,
              students: students,
              userText: understanding.hasClockTime
                  ? '${previousUserTexts.join('\n')}\n$text'
                  : text,
              understanding: understanding,
            );
          }
        }
      }
      if (!mounted) return;
      var displayReply = parsed.reply;
      if (parsed.isDraft) {
        displayReply = alignAiScheduleReplyDates(displayReply, items);
      } else if (replyAsksForClockTime(displayReply) &&
          understanding.hasTargetDay) {
        displayReply =
            '日期已定为 ${understanding.date} ${dayOfWeekLabel(understanding.weekday!)}。'
            '请直接说开始时间（如 16:20），或再说「你安排」。';
      } else if (replyAsksWhichStudent(displayReply) &&
          understanding.student != null) {
        displayReply = '按花名册已匹配「${understanding.student!.name}」。请补充时间，或再说一次需求。';
      }
      setState(() {
        _turns.add((fromUser: false, text: displayReply, protocol: raw));
        _drafts = parsed.isDraft
            ? resolveAiScheduleDrafts(
                items: items,
                students: widget.tutoring.listActiveStudents(),
              )
            : const [];
        _busy = false;
        _error = parsed.isDraft && slotProblems != null
            ? '草案时间仍不合适，请点卡片改时间或再说一次。\n$slotProblems'
            : null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _confirm({int? index, bool skipSchoolCheck = false}) async {
    if (_drafts.isEmpty) return;
    if (_busy && !skipSchoolCheck) return;
    if (index != null && (index < 0 || index >= _drafts.length)) return;
    final license = AppServicesScope.maybeOf(context)?.license.getStatus();
    if (license != null && !license.canWriteSchedule) {
      setState(() => _error = '当前授权不能写入排课');
      return;
    }
    final targets = index == null ? List.of(_drafts) : [_drafts[index]];
    if (targets.any((item) => item.existing == null)) {
      if (!await ensureCanAddStudent(context, widget.tutoring.repo.db) || !mounted) {
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final count = await applyAiScheduleDrafts(
        tutoring: widget.tutoring,
        drafts: targets,
        skipSchoolCheck: skipSchoolCheck,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (index == null) {
          _drafts = const [];
        } else {
          _drafts = [..._drafts]..removeAt(index);
        }
        _turns.add((fromUser: false, text: '已写入 $count 条排课。', protocol: null));
      });
      widget.onSaved?.call();
    } on AppException catch (error) {
      if (error.code == 'T-003' && mounted) {
        if (AgendaConflictPolicy.strict) {
          setState(() {
            _busy = false;
            _error = userErrorMessage(error);
          });
          return;
        }
        final go = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('时间冲突'),
            content: Text(
              error.message.isEmpty
                  ? '该时段与已有课程存在硬冲突，确认仍要保存？'
                  : '${error.message}\n\n确认仍要保存？',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('仍要保存'),
              ),
            ],
          ),
        );
        if (go == true && mounted) {
          await _confirm(index: index, skipSchoolCheck: true);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = userErrorMessage(error);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = userErrorMessage(error);
      });
    }
  }

  Future<void> _editDraft(int index) async {
    if (_busy || index < 0 || index >= _drafts.length) return;
    final draft = _drafts[index];
    final current = normalizeAiScheduleItem(draft.item);
    final result = await showDialog<({String date, String start, String end})>(
      context: context,
      builder: (context) {
        var date = current.effectiveFrom;
        var start = current.startTime;
        var durationMinutes =
            diffMinutesHhmm(current.startTime, current.endTime);
        if (durationMinutes <= 0) durationMinutes = 60;
        final student = widget.tutoring
            .listActiveStudents()
            .where(
              (item) =>
                  item.id == current.classId ||
                  item.name == current.studentName,
            )
            .firstOrNull;
        final presets = presetsForInstitutionId(
          student?.institutionId,
          widget.tutoring.repo.listSalaryInstitutions(),
        );
        String? error;
        return StatefulBuilder(
          builder: (context, setLocal) {
            final end = addMinutesToHhmm(start, durationMinutes);
            return AlertDialog(
              title: const Text('改时间'),
              content: SizedBox(
                width: 360,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppDateField(
                      label: '日期',
                      value: date,
                      onChanged: (value) => setLocal(() => date = value),
                    ),
                    const SizedBox(height: 8),
                    AppTimeField(
                      label: '开始',
                      value: start,
                      onChanged: (value) => setLocal(() => start = value),
                    ),
                    const SizedBox(height: 8),
                    LessonDurationField(
                      presets: presets,
                      valueMinutes: durationMinutes,
                      onChanged: (value) =>
                          setLocal(() => durationMinutes = value),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '结束时间 $end（由开始+课长自动计算）',
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFF64748B)),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        error!,
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFFB91C1C)),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () {
                    final dateErr = dateOnlyError(date);
                    final startErr = hhmmError(start);
                    if (dateErr != null || startErr != null) {
                      setLocal(() => error = dateErr ?? startErr);
                      return;
                    }
                    final startNorm = normalizeHhmm(start);
                    final endNorm =
                        addMinutesToHhmm(startNorm, durationMinutes);
                    if (diffMinutesHhmm(startNorm, endNorm) <= 0) {
                      setLocal(() => error = '结束时间须晚于开始时间');
                      return;
                    }
                    Navigator.pop(context, (
                      date: date.trim(),
                      start: startNorm,
                      end: endNorm,
                    ));
                  },
                  child: const Text('确定'),
                ),
              ],
            );
          },
        );
      },
    );
    if (result == null || !mounted) return;
    final weekday = jsDateToDayOfWeek(parseDateOnly(result.date));
    setState(() {
      _drafts = [
        for (var i = 0; i < _drafts.length; i++)
          if (i == index)
            ResolvedScheduleDraft(
              existing: draft.existing,
              item: current.copyWith(
                startTime: result.start,
                endTime: result.end,
                effectiveFrom: result.date,
                effectiveTo: current.recurrence == TutoringRecurrence.once
                    ? result.date
                    : current.effectiveTo,
                weekday: weekday,
              ),
            )
          else
            _drafts[i],
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('AI 排课',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final turn in _turns)
                    Align(
                      alignment: turn.fromUser
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: turn.fromUser
                              ? const Color(0xFFDCE8E4)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(turn.text,
                            style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                ],
              ),
            ),
            if (_drafts.isNotEmpty) ...[
              const SizedBox(height: 4),
              if (_drafts.any(
                (item) =>
                    item.willCreateStudent &&
                    !isGradeLevel(item.item.gradeLevel),
              ))
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text(
                    '有学生将新建，请先告诉我年级（初中/高一/高二/高三）。',
                    style: TextStyle(fontSize: 12, color: Color(0xFFB45309)),
                  ),
                ),
              for (var i = 0; i < _drafts.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFD5E3DE)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: _busy ? null : () => _editDraft(i),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  formatAiScheduleDraft(_drafts[i]),
                                  style: const TextStyle(fontSize: 12),
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  '点击改日期时间',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(0, 6, 6, 6),
                        child: FilledButton(
                          onPressed: _busy ? null : () => _confirm(index: i),
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            minimumSize: const Size(0, 32),
                          ),
                          child: const Text('确认'),
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy ? null : _confirm,
                      child: const Text('确认排课'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed:
                        _busy ? null : () => setState(() => _drafts = const []),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _error!,
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFFB91C1C)),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    enabled: !_busy,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: '输入排课需求',
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: _busy ? null : _send,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send, size: 18),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
