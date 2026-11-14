import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/repositories/import_task_repository.dart';
import 'package:teacher_time_manager/domain/models/import_task.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/import_parsers.dart';

const maxImportFileBytes = 5 * 1024 * 1024;

class ImportTaskService {
  ImportTaskService(this.repo, {this.clock = const SystemAppClock()});

  final ImportTaskRepository repo;
  final AppClock clock;

  String get _nowIso => clock.now().toUtc().toIso8601String();

  DateTime get _referenceDate {
    final now = clock.now();
    return DateTime(now.year, now.month, now.day);
  }

  ImportBatch importFromText(
    String text, {
    ImportSource source = ImportSource.text,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw const AppException('导入文本不能为空', code: 'I-003');
    }
    final parsed = parseCsvOrLines(trimmed, _referenceDate);
    if (parsed.isEmpty) {
      throw const AppException('导入文本不能为空', code: 'I-003');
    }

    final batch = repo.createBatch(
      source: source,
      rawContent: trimmed,
      nowIso: _nowIso,
    );
    for (final item in parsed) {
      repo.upsertItem(
        batchId: batch.id,
        rawLine: item.rawLine,
        parsedTitle: item.parsedTitle,
        parsedDeadline: item.parsedDeadline,
        parsedDurationMinutes: item.parsedDurationMinutes,
        parsedType: item.parsedType,
        parsedPriority: item.parsedPriority,
        parsedCategory: item.parsedCategory,
        confidence: item.confidence,
        userConfirmed:
            item.confidence >= confidenceThreshold ? item.userConfirmed : false,
        nowIso: _nowIso,
      );
    }
    return repo.updateBatchStatus(batch.id, ImportBatchStatus.preview);
  }

  List<ImportItem> previewBatch(String batchId) {
    return [
      for (final item in repo.listItems(batchId))
        item.copyWith(
          userConfirmed: item.confidence >= confidenceThreshold
              ? item.userConfirmed
              : false,
        ),
    ];
  }

  ConfirmResult confirmBatch(String batchId, List<ImportItemEdit> edits) {
    final batch = repo.getBatch(batchId);
    if (batch.status == ImportBatchStatus.confirmed) {
      throw const AppException('该导入批次已确认，请勿重复提交', code: 'I-030');
    }

    final items = repo.listItems(batchId);
    final itemMap = {for (final item in items) item.id: item};
    final editMap = {for (final edit in edits) edit.id: edit};

    for (final edit in edits) {
      if (!itemMap.containsKey(edit.id)) {
        throw AppException('导入项不存在: ${edit.id}', code: 'I-030');
      }
    }

    var created = 0;
    var skipped = 0;
    final errors = <ConfirmError>[];

    for (final edit in edits) {
      final merged = mergeItemWithEdit(itemMap[edit.id]!, edit);
      repo.upsertItem(
        id: merged.id,
        batchId: merged.batchId,
        rawLine: merged.rawLine,
        parsedTitle: merged.parsedTitle,
        parsedDeadline: merged.parsedDeadline,
        parsedDurationMinutes: merged.parsedDurationMinutes,
        parsedType: merged.parsedType,
        parsedPriority: merged.parsedPriority,
        parsedCategory: merged.parsedCategory,
        confidence: merged.confidence,
        userConfirmed: merged.userConfirmed,
        targetModule: merged.targetModule,
        targetEntityId: merged.targetEntityId,
        nowIso: merged.createdAt,
      );
      if (!merged.userConfirmed) {
        skipped++;
        continue;
      }
      try {
        final target = _routeConfirmedItem(merged);
        repo.upsertItem(
          id: merged.id,
          batchId: merged.batchId,
          rawLine: merged.rawLine,
          parsedTitle: merged.parsedTitle,
          parsedDeadline: merged.parsedDeadline,
          parsedDurationMinutes: merged.parsedDurationMinutes,
          parsedType: merged.parsedType,
          parsedPriority: merged.parsedPriority,
          parsedCategory: merged.parsedCategory,
          confidence: merged.confidence,
          userConfirmed: true,
          targetModule: target.$1,
          targetEntityId: target.$2,
          nowIso: merged.createdAt,
        );
        created++;
      } catch (error) {
        errors.add(
          ConfirmError(
            itemId: edit.id,
            message: error is AppException ? error.message : error.toString(),
          ),
        );
      }
    }

    skipped += items.where((item) => !editMap.containsKey(item.id)).length;
    repo.updateBatchStatus(batchId, ImportBatchStatus.confirmed);
    return ConfirmResult(
      batchId: batchId,
      created: created,
      skipped: skipped,
      errors: errors,
    );
  }

  List<ImportItem> getPendingTodos() => repo.listPendingTodos();

  ImportItem createManualTodo({
    required String title,
    String? deadline,
    int durationMinutes = 60,
    ImportPriority priority = ImportPriority.medium,
  }) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw const AppException('请填写事项标题', code: 'I-003');
    }
    final batch = repo.createBatch(
      source: ImportSource.text,
      rawContent: trimmed,
      nowIso: _nowIso,
    );
    final item = repo.upsertItem(
      batchId: batch.id,
      rawLine: trimmed,
      parsedTitle: trimmed,
      parsedDeadline: deadline,
      parsedDurationMinutes: durationMinutes,
      parsedType: ImportParsedType.general,
      parsedPriority: priority,
      parsedCategory: 'other',
      confidence: 1,
      userConfirmed: true,
      nowIso: _nowIso,
    );
    final target = _routeConfirmedItem(item);
    final saved = repo.upsertItem(
      id: item.id,
      batchId: item.batchId,
      rawLine: item.rawLine,
      parsedTitle: item.parsedTitle,
      parsedDeadline: item.parsedDeadline,
      parsedDurationMinutes: item.parsedDurationMinutes,
      parsedType: item.parsedType,
      parsedPriority: item.parsedPriority,
      parsedCategory: item.parsedCategory,
      confidence: item.confidence,
      userConfirmed: true,
      targetModule: target.$1,
      targetEntityId: target.$2,
      nowIso: item.createdAt,
    );
    repo.updateBatchStatus(batch.id, ImportBatchStatus.confirmed);
    return saved;
  }

  (ImportTargetModule, String) _routeConfirmedItem(ImportItem item) {
    switch (item.parsedType) {
      case ImportParsedType.study:
        final category = _normalizeStudyCategory(item.parsedCategory);
        final minutes = item.parsedDurationMinutes ?? 60;
        final deadline =
            item.parsedDeadline == null || item.parsedDeadline!.trim().isEmpty
                ? null
                : requireValidDateOnly(item.parsedDeadline!);
        final id = repo.createStudyProject(
          title: item.parsedTitle.trim(),
          category: category,
          deadline: deadline,
          estimatedTotalMinutes: minutes,
          priority: importPriorityToSql(item.parsedPriority),
          nowIso: _nowIso,
        );
        return (ImportTargetModule.studyTime, id);
      case ImportParsedType.fitness:
        final activity = inferFitnessActivityType(item.parsedTitle);
        final duration = item.parsedDurationMinutes ?? 45;
        final scheduledAt = item.parsedDeadline == null
            ? _nowIso
            : DateTime.parse(
                    '${requireValidDateOnly(item.parsedDeadline!)}T07:00:00')
                .toUtc()
                .toIso8601String();
        final id = repo.createFitnessPlan(
          activityType: activity,
          scheduledAt: scheduledAt,
          durationMinutes: duration,
          notes: '从导入创建：${item.parsedTitle}',
          nowIso: _nowIso,
        );
        return (ImportTargetModule.fitness, id);
      case ImportParsedType.tutoring:
        return (
          ImportTargetModule.taskImport,
          '$pendingTutoringPrefix${item.id}'
        );
      case ImportParsedType.unknown:
      case ImportParsedType.general:
        return (ImportTargetModule.taskImport, '$pendingTodoPrefix${item.id}');
    }
  }
}

String _normalizeStudyCategory(String value) {
  return switch (value) {
    'lesson_prep' ||
    'research' ||
    'certification' ||
    'skill' ||
    'other' =>
      value,
    _ => 'other',
  };
}
