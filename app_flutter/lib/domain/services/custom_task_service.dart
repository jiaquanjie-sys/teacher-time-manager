import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/agenda_repository.dart';
import 'package:teacher_time_manager/domain/models/custom_task.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/grade_salary.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';

/// 调用方没有提到薪资时，更新保留原金额，新建则为无薪资。
const Object omitTaskSalary = Object();

/// 空、0 视为没有薪资。负数和非法数字拒绝。
double? normalizeTaskSalary(Object? raw) {
  if (raw == null) return null;
  if (raw is! num) {
    throw const AppException('任务薪资须为非负金额', code: 'CT-003');
  }
  final value = raw.toDouble();
  if (value.isNaN || value.isInfinite) {
    throw const AppException('任务薪资须为非负金额', code: 'CT-003');
  }
  if (value < 0) {
    throw const AppException('任务薪资不能为负数', code: 'CT-003');
  }
  if (value == 0) return null;
  return roundMoney(value);
}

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

  List<CommonTaskType> listCommonTypes() => repo.listCommonTaskTypes();

  CommonTaskType addCommonType(String label) => repo.upsertCommonTaskType(
        label: label,
        nowIso: _nowIso,
      );

  void deleteCommonType(String id) => repo.deleteCommonTaskType(id);

  List<CommonTaskColor> listCommonColors() {
    final colors = repo.listCommonTaskColors();
    if (colors.isNotEmpty) return colors;
    return [
      for (var i = 0; i < customTaskColorPresets.length; i++)
        CommonTaskColor(id: 'fallback-$i', color: customTaskColorPresets[i], sortOrder: i),
    ];
  }

  CommonTaskColor addCommonColor(String color) => repo.upsertCommonTaskColor(
        color: color,
        nowIso: _nowIso,
      );

  void deleteCommonColor(String id) => repo.deleteCommonTaskColor(id);

  List<CommonTaskTemplate> listTemplates() => repo.listCommonTaskTemplates();

  CommonTaskTemplate upsertTemplate({
    String? id,
    required String typeLabel,
    required String title,
    required String color,
    required int durationMinutes,
  }) {
    if (typeLabel.trim().isNotEmpty) {
      addCommonType(typeLabel);
    }
    addCommonColor(color);
    return repo.upsertCommonTaskTemplate(
      id: id,
      typeLabel: typeLabel,
      title: title,
      color: color,
      durationMinutes: durationMinutes,
      nowIso: _nowIso,
    );
  }

  void deleteTemplate(String id) => repo.deleteCommonTaskTemplate(id);

  /// 按模板在指定时刻创建一条真实任务。
  CustomTask createFromTemplate({
    required CommonTaskTemplate template,
    required DateTime scheduledAt,
  }) {
    return upsert(
      typeLabel: template.typeLabel,
      title: template.title,
      color: template.color,
      scheduledAt: scheduledAt.toUtc().toIso8601String(),
      durationMinutes: template.durationMinutes,
    );
  }

  CustomTask upsert({
    String? id,
    required String typeLabel,
    required String title,
    String? color,
    required String scheduledAt,
    required int durationMinutes,
    CustomTaskStatus status = CustomTaskStatus.planned,
    String notes = '',
    Object? salaryAmount = omitTaskSalary,
  }) {
    _validate(
      title: title,
      scheduledAt: scheduledAt,
      durationMinutes: durationMinutes,
      color: color,
      status: status,
    );
    final existing = (id == null || id.trim().isEmpty)
        ? null
        : repo.customTaskById(id.trim());
    final double? salary;
    if (identical(salaryAmount, omitTaskSalary)) {
      salary = existing?.salaryAmount;
    } else {
      salary = normalizeTaskSalary(salaryAmount);
    }
    return repo.upsertCustomTask(
      id: id,
      typeLabel: typeLabel.trim(),
      title: title.trim(),
      color: (color == null || color.trim().isEmpty) ? '#22c55e' : color.trim(),
      scheduledAt: scheduledAt.trim(),
      durationMinutes: durationMinutes,
      status: status,
      notes: notes.trim(),
      salaryAmount: salary,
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
    Object? salaryAmount = omitTaskSalary,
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
          salaryAmount: salaryAmount,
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
