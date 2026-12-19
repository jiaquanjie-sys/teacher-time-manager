import '../ports/salary_operations.dart';
import 'dart:convert';
import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/ids/id_generator.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/transaction.dart';
import 'package:teacher_time_manager/data/db/write_access.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/agenda.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/models/tutoring.dart';
import 'package:teacher_time_manager/domain/services/custom_task_service.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/trial_helpers.dart';
import 'package:teacher_time_manager/domain/services/tutoring_commands.dart';
import 'package:teacher_time_manager/domain/services/occurrence_helpers.dart';

DateTime snapAgendaTime(DateTime time) => DateTime(
    time.year, time.month, time.day, time.hour, (time.minute / 5).round() * 5);
bool canDragAgendaBlock(AgendaBlock block) =>
    block.category != AgendaCategory.tutoring ||
    block.meta?.completionStatus != 'completed' &&
        block.meta?.salarySettled != true;

class AgendaMutation {
  const AgendaMutation({required this.undo, required this.redo});
  final void Function() undo;
  final void Function() redo;
}

class AgendaEditService {
  AgendaEditService(this.repo, {required this.salary, this.clock = const SystemAppClock()});
  final AgendaRepository repo;
  final SalaryOperations salary;
  final AppClock clock;
  String get now => clock.now().toUtc().toIso8601String();
  String schoolKey(AgendaBlock block) => '${block.id}|${block.start}';

  List<Map<String, Object?>> schoolOverrides() => [
        for (final row
            in repo.db.select('SELECT * FROM school_agenda_overrides'))
          Map<String, Object?>.from(row)
      ];
  List<Map<String, Object?>> activeSchoolOverrides() =>
      schoolOverrides().where((row) {
        final data = jsonDecode(row['payload_json'] as String) as Map;
        if (repo.db.select(
            'SELECT 1 FROM courses WHERE id=?', [data['courseId']]).isEmpty)
          return false;
        final source = row['source_key'] as String?;
        if (source == null) return true;
        final entryId = source.split('|').first.replaceFirst('school:', '');
        return repo.db.select(
            'SELECT 1 FROM schedule_entries WHERE id=? AND is_cancelled=0',
            [entryId]).isNotEmpty;
      }).toList();
  List<AgendaBlock> activeSchoolBlocks() =>
      activeSchoolOverrides().map(schoolBlock).toList();
  Set<String> hiddenSchoolKeys() => {
        for (final row in activeSchoolOverrides())
          if (row['source_key'] != null) row['source_key'] as String
      };
  AgendaBlock schoolBlock(Map<String, Object?> row) {
    final data = jsonDecode(row['payload_json'] as String) as Map;
    final start = DateTime.parse(row['target_start'] as String);
    return AgendaBlock(
        id: 'school-override:${row['id']}',
        title: data['title'] as String,
        start: start.toUtc().toIso8601String(),
        end: start
            .add(Duration(minutes: row['duration_minutes'] as int))
            .toUtc()
            .toIso8601String(),
        category: AgendaCategory.school,
        meta: AgendaBlockMeta(
            className: data['className'] as String?,
            location: data['location'] as String?,
            courseId: data['courseId'] as String?,
            taskColor: data['taskColor'] as String?,
            blockFillColor: data['blockFillColor'] as String?,
            blockAccentColor: data['blockAccentColor'] as String?));
  }

  void applySchoolOverrides(List<WeekAgendaDay> days) {
    final rows = activeSchoolOverrides();
    final hidden = {
      for (final row in rows)
        if (row['source_key'] != null) row['source_key'] as String
    };
    for (final day in days) {
      day.blocks.removeWhere((b) =>
          b.category == AgendaCategory.school && hidden.contains(schoolKey(b)));
    }
    for (final row in rows) {
      final block = schoolBlock(row);
      final date = toLocalDateString(DateTime.parse(block.start));
      for (final day in days) {
        if (day.date == date) day.blocks.add(block);
      }
    }
    for (final day in days) {
      day.blocks.sort((a, b) => a.start.compareTo(b.start));
    }
  }

  Map<String, Object?> _schoolPayload(AgendaBlock block) => {
        'title': block.title,
        'courseId': block.meta?.courseId,
        'className': block.meta?.className,
        'location': block.meta?.location,
        'taskColor': block.meta?.taskColor,
        'blockFillColor': block.meta?.blockFillColor,
        'blockAccentColor': block.meta?.blockAccentColor,
      };
  void _insertRow(String table, Map<String, Object?> row) {
    final fields = row.keys.toList();
    repo.db.execute(
        'INSERT INTO $table (${fields.join(',')}) VALUES (${fields.map((_) => '?').join(',')})',
        fields.map((f) => row[f]).toList());
  }

  /// A move is reversible only while the affected row still matches its snapshot.
  AgendaMutation changeTaskTime(AgendaBlock block, String start, String end) {
    assertDatabaseWritable(repo.db);
    if (!canDragAgendaBlock(block)) throw const AppException('已记课的时间不能修改');
    final from = DateTime.parse(start), to = DateTime.parse(end);
    if (!to.isAfter(from)) throw const AppException('结束时间须晚于开始时间');
    return inTransaction(repo.db, () {
      final commands = TutoringCommands(repo, salary: salary, clock: clock);
      final custom = block.category == AgendaCategory.custom;
      final table = custom ? 'custom_tasks' : 'tutoring_sessions';
      final source = custom
          ? null
          : (block.meta?.sessionId != null
              ? repo.sessionById(block.meta!.sessionId!)
              : resolveOccurrenceSession(
                  repo.listSessions(),
                  block.meta?.occurrenceKey ?? '',
                  block.meta?.scheduleId ?? '',
                  block.meta?.occurrenceDate ?? ''));
      final beforeId = custom ? block.meta?.customTaskId : source?.id;
      Map<String, Object?>? row(String? id) {
        if (id == null) return null;
        final rows = repo.db.select('SELECT * FROM $table WHERE id=?', [id]);
        return rows.isEmpty ? null : Map<String, Object?>.from(rows.single);
      }

      final before = row(beforeId);
      String id;
      if (custom) {
        final task = repo.customTaskById(beforeId ?? '');
        if (task == null) throw const AppException('任务不存在');
        id = CustomTaskService(repo, clock: clock)
            .upsert(
                id: task.id,
                typeLabel: task.typeLabel,
                title: task.title,
                color: task.color,
                scheduledAt: start,
                durationMinutes: to.difference(from).inMinutes,
                status: task.status,
                notes: task.notes)
            .id;
      } else {
        if (source?.status == TutoringSessionStatus.completed) {
          throw const AppException('已记课的时间不能修改');
        }
        if (block.meta?.lessonType == 'trial' && source != null) {
          id = commands
              .updateTrialTime(
                  sessionId: source.id, startIso: start, endIso: end)
              .id;
        } else if (block.meta?.scheduleId != null &&
            block.meta?.scheduleMissing != true) {
          id = commands
              .updateOccurrenceTime(
                  scheduleId: block.meta!.scheduleId!,
                  occurrenceDate: block.meta!.occurrenceDate!,
                  startIso: start,
                  endIso: end,
                  sessionId: source?.id,
                  occurrenceKey: block.meta?.occurrenceKey)
              .id;
        } else if (source != null) {
          id = commands
              .updateOrphanSessionTime(
                  sessionId: source.id, startIso: start, endIso: end)
              .id;
        } else {
          throw const AppException('课次不存在，请刷新');
        }
      }
      final after = row(id)!;
      void restore(
              Map<String, Object?>? expected, Map<String, Object?>? target) =>
          inTransaction(repo.db, () {
            if (jsonEncode(row(id)) != jsonEncode(expected)) {
              throw const AppException('任务已有后续修改，无法撤销或重做，请先核对');
            }
            if (target == null) {
              repo.db.execute('DELETE FROM $table WHERE id=?', [id]);
            } else if (expected == null) {
              _insertRow(table, target);
            } else {
              final fields = target.keys.where((key) => key != 'id').toList();
              repo.db.execute(
                  'UPDATE $table SET ${fields.map((key) => '$key=?').join(',')} WHERE id=?',
                  [...fields.map((key) => target[key]), id]);
            }
          });
      return AgendaMutation(
          undo: () => restore(after, before),
          redo: () => restore(before, after));
    });
  }

  AgendaMutation moveSchool(AgendaBlock block, DateTime target) {
    assertDatabaseWritable(repo.db);
    final duration = DateTime.parse(block.end)
        .difference(DateTime.parse(block.start))
        .inMinutes;
    if (duration <= 0) throw const AppException('课次时长无效');
    final overrideId = block.id.startsWith('school-override:')
        ? block.id.substring('school-override:'.length)
        : null;
    final rows = overrideId == null
        ? repo.db.select(
            'SELECT * FROM school_agenda_overrides WHERE source_key=?',
            [schoolKey(block)])
        : repo.db.select(
            'SELECT * FROM school_agenda_overrides WHERE id=?', [overrideId]);
    if (overrideId != null && rows.isEmpty)
      throw const AppException('该课次已被移除，请刷新');
    final before = rows.isEmpty ? null : Map<String, Object?>.from(rows.first);
    final id = before?['id'] as String? ?? newUuid();
    final after = <String, Object?>{
      'id': id,
      'source_key': before == null ? schoolKey(block) : before['source_key'],
      'source_start': before == null ? block.start : before['source_start'],
      'target_start': snapAgendaTime(target).toUtc().toIso8601String(),
      'duration_minutes': duration,
      'payload_json':
          before?['payload_json'] ?? jsonEncode(_schoolPayload(block)),
      'updated_at': now,
    };
    void apply(Map<String, Object?>? row) => inTransaction(repo.db, () {
          repo.db
              .execute('DELETE FROM school_agenda_overrides WHERE id=?', [id]);
          if (row != null) _insertRow('school_agenda_overrides', row);
        });
    apply(after);
    return AgendaMutation(undo: () => apply(before), redo: () => apply(after));
  }

  /// Copies create fresh pending occurrences; no salary, feedback or conversion history is cloned.
  AgendaMutation paste(List<AgendaBlock> blocks, DateTime target) {
    if (blocks.isEmpty) throw const AppException('请先选择并复制任务');
    final ordered = [...blocks]..sort((a, b) => a.start.compareTo(b.start));
    final origin = DateTime.parse(ordered.first.start).toLocal();
    final anchor = snapAgendaTime(target);
    final created = <({String table, Map<String, Object?> row})>[];
    return inTransaction(repo.db, () {
      for (final block in ordered) {
        final oldStart = DateTime.parse(block.start).toLocal();
        final oldEnd = DateTime.parse(block.end).toLocal();
        final duration = oldEnd.difference(oldStart).inMinutes;
        if (duration <= 0 || duration > 24 * 60)
          throw const AppException('任务时长无效，已取消整批粘贴');
        final start = anchor.add(oldStart.difference(origin));
        final startIso = start.toUtc().toIso8601String();
        String table;
        String id;
        if (block.category == AgendaCategory.school) {
          table = 'school_agenda_overrides';
          id = newUuid();
          _insertRow(table, {
            'id': id,
            'source_key': null,
            'source_start': null,
            'target_start': startIso,
            'duration_minutes': duration,
            'payload_json': jsonEncode(_schoolPayload(block)),
            'updated_at': now
          });
        } else if (block.category == AgendaCategory.custom) {
          final task = repo.customTaskById(block.meta?.customTaskId ?? '');
          if (task == null) throw const AppException('原任务不存在，已取消整批粘贴');
          table = 'custom_tasks';
          id = CustomTaskService(repo, clock: clock)
              .upsert(
                  typeLabel: task.typeLabel,
                  title: task.title,
                  color: task.color,
                  scheduledAt: startIso,
                  durationMinutes: duration,
                  notes: task.notes,
                  status: CustomTaskStatus.planned,
                  salaryAmount: task.salaryAmount)
              .id;
        } else {
          final classId = block.meta?.classId ?? '';
          final klass = repo.classById(classId);
          if (klass == null || !klass.isActive)
            throw const AppException('学生已删除或停用，已取消整批粘贴');
          final source = repo.sessionById(block.meta?.sessionId ?? '');
          if (source != null &&
              isConversionRewardSession(
                  lessonType: lessonTypeToSql(source.lessonType),
                  notes: source.notes))
            throw const AppException('转化奖励不能作为课次复制');
          table = 'tutoring_sessions';
          id = repo
              .upsertSession(
                  classId: classId,
                  scheduledAt: startIso,
                  status: TutoringSessionStatus.scheduled,
                  lessonType: block.meta?.lessonType == 'trial'
                      ? LessonType.trial
                      : LessonType.regular,
                  durationMinutes: duration,
                  notes: removeTrialConversionMarkers(source?.notes ?? ''),
                  trialKind: source?.trialKind,
                  nowIso: now)
              .id;
        }
        created.add((
          table: table,
          row: Map<String, Object?>.from(
              repo.db.select('SELECT * FROM $table WHERE id=?', [id]).single)
        ));
      }
      return AgendaMutation(
          undo: () => inTransaction(repo.db, () {
                for (final item in created) {
                  final current = repo.db.select(
                      'SELECT * FROM ${item.table} WHERE id=?',
                      [item.row['id']]);
                  if (current.isEmpty ||
                      jsonEncode(Map<String, Object?>.from(current.single)) !=
                          jsonEncode(item.row))
                    throw const AppException('粘贴的任务已有后续修改，无法撤销，请先核对');
                }
                for (final item in created.reversed) {
                  repo.db.execute(
                      'DELETE FROM ${item.table} WHERE id=?', [item.row['id']]);
                }
              }),
          redo: () => inTransaction(repo.db, () {
                for (final item in created) {
                  _insertRow(item.table, item.row);
                }
              }));
    });
  }
}
