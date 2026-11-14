import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';

const customTaskColorPresets = [
  '#22c55e',
  '#10b981',
  '#0d9488',
  '#2563eb',
  '#7c3aed',
  '#db2777',
  '#ea580c',
  '#eab308',
  '#64748b',
];

class CustomTaskService {
  CustomTaskService(this.repo, {this.clock = const SystemAppClock()});

  final AgendaRepository repo;
  final AppClock clock;

  String get _nowIso => clock.now().toUtc().toIso8601String();

  List<CustomTask> list({String? fromIso, String? toIso}) {
    return repo.listCustomTasks(fromIso: fromIso, toIso: toIso);
  }

  List<String> listTypeLabels() => repo.listCustomTaskTypeLabels();

  CustomTask upsert({
    String? id,
    required String typeLabel,
    required String title,
    String? color,
    required String scheduledAt,
    required int durationMinutes,
    CustomTaskStatus status = CustomTaskStatus.planned,
    String notes = '',
  }) {
    _validate(
      title: title,
      scheduledAt: scheduledAt,
      durationMinutes: durationMinutes,
      color: color,
      status: status,
    );
    return repo.upsertCustomTask(
      id: id,
      typeLabel: typeLabel.trim(),
      title: title.trim(),
      color: (color == null || color.trim().isEmpty) ? '#22c55e' : color.trim(),
      scheduledAt: scheduledAt.trim(),
      durationMinutes: durationMinutes,
      status: status,
      notes: notes.trim(),
      nowIso: _nowIso,
    );
  }

  void delete(String id) => repo.deleteCustomTask(id);

  CustomTask updateColor(String id, String color) {
    final task = repo.customTaskById(id);
    if (task == null) {
      throw const AppException('任务不存在', code: 'CT-001');
    }
    _validate(
      title: task.title,
      scheduledAt: task.scheduledAt,
      durationMinutes: task.durationMinutes,
      color: color,
      status: task.status,
    );
    repo.updateCustomTaskColor(
      id: id,
      color: color.trim(),
      nowIso: _nowIso,
    );
    return repo.customTaskById(id)!;
  }

  /// 指定日期各生成一条独立任务，不保留周期规则。
  List<CustomTask> createOnDates({
    required String typeLabel,
    required String title,
    String? color,
    required List<String> dates,
    required String startTime,
    required int durationMinutes,
    String notes = '',
  }) {
    if (title.trim().isEmpty) {
      throw const AppException('请填写任务标题', code: 'CT-001');
    }
    final uniqueDates = {
      for (final item in dates) item.trim(),
    }.where((item) => item.isNotEmpty).toList()
      ..sort();
    if (uniqueDates.isEmpty) {
      throw const AppException('请至少选择一个日期', code: 'CT-002');
    }
    if (durationMinutes <= 0) {
      throw const AppException('时长须大于 0 分钟', code: 'CT-002');
    }

    final created = <CustomTask>[];
    for (final dateOnly in uniqueDates) {
      created.add(
        upsert(
          typeLabel: typeLabel,
          title: title,
          color: color,
          scheduledAt: combineLocalDateAndTime(dateOnly, startTime),
          durationMinutes: durationMinutes.round(),
          notes: notes,
        ),
      );
    }
    return created;
  }
}

/// 本地日期 + HH:mm → UTC ISO（对照旧 `combineLocalDateAndTime`）。
String combineLocalDateAndTime(String dateOnly, String hhmm) {
  final date = requireValidDateOnly(dateOnly);
  final time = requireValidHhmm(hhmm);
  final dateMatch = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(date)!;
  final timeMatch = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(time)!;
  final year = int.parse(dateMatch.group(1)!);
  final month = int.parse(dateMatch.group(2)!);
  final day = int.parse(dateMatch.group(3)!);
  final hour = int.parse(timeMatch.group(1)!);
  final minute = int.parse(timeMatch.group(2)!);
  final local = DateTime(year, month, day, hour, minute);
  if (local.year != year || local.month != month || local.day != day) {
    throw const AppException('日期或时间无效', code: 'CT-002');
  }
  return toUtcIso(local);
}

void _validate({
  required String title,
  required String scheduledAt,
  required int durationMinutes,
  String? color,
  required CustomTaskStatus status,
}) {
  if (title.trim().isEmpty) {
    throw const AppException('请填写任务标题', code: 'CT-001');
  }
  if (scheduledAt.trim().isEmpty) {
    throw const AppException('请选择开始时间', code: 'CT-002');
  }
  if (durationMinutes < 1 || durationMinutes > 24 * 60) {
    throw const AppException('时长须在 1～1440 分钟之间', code: 'CT-002');
  }
  if (color != null && color.trim().isNotEmpty) {
    final trimmed = color.trim();
    final ok =
        trimmed.startsWith('#') && (trimmed.length == 4 || trimmed.length == 7);
    if (!ok) {
      throw const AppException('颜色须为 #RGB 或 #RRGGBB');
    }
  }
}
