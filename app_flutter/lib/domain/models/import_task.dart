enum ImportSource { clipboard, text, csv, excel }

enum ImportBatchStatus { parsing, preview, confirmed, failed }

enum ImportParsedType { study, tutoring, fitness, general, unknown }

enum ImportPriority { low, medium, high, urgent }

enum ImportTargetModule { studyTime, fitness, taskImport }

class ImportBatch {
  const ImportBatch({
    required this.id,
    required this.source,
    required this.rawContent,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final ImportSource source;
  final String rawContent;
  final ImportBatchStatus status;
  final String createdAt;
}

class ImportItem {
  const ImportItem({
    required this.id,
    required this.batchId,
    required this.rawLine,
    required this.parsedTitle,
    this.parsedDeadline,
    this.parsedDurationMinutes,
    required this.parsedType,
    required this.parsedPriority,
    required this.parsedCategory,
    required this.confidence,
    required this.userConfirmed,
    this.targetModule,
    this.targetEntityId,
    required this.createdAt,
  });

  final String id;
  final String batchId;
  final String rawLine;
  final String parsedTitle;
  final String? parsedDeadline;
  final int? parsedDurationMinutes;
  final ImportParsedType parsedType;
  final ImportPriority parsedPriority;
  final String parsedCategory;
  final double confidence;
  final bool userConfirmed;
  final ImportTargetModule? targetModule;
  final String? targetEntityId;
  final String createdAt;

  ImportItem copyWith({
    String? parsedTitle,
    String? parsedDeadline,
    bool clearDeadline = false,
    int? parsedDurationMinutes,
    bool clearDuration = false,
    ImportParsedType? parsedType,
    ImportPriority? parsedPriority,
    String? parsedCategory,
    double? confidence,
    bool? userConfirmed,
    ImportTargetModule? targetModule,
    String? targetEntityId,
  }) {
    return ImportItem(
      id: id,
      batchId: batchId,
      rawLine: rawLine,
      parsedTitle: parsedTitle ?? this.parsedTitle,
      parsedDeadline: clearDeadline
          ? parsedDeadline
          : (parsedDeadline ?? this.parsedDeadline),
      parsedDurationMinutes: clearDuration
          ? parsedDurationMinutes
          : (parsedDurationMinutes ?? this.parsedDurationMinutes),
      parsedType: parsedType ?? this.parsedType,
      parsedPriority: parsedPriority ?? this.parsedPriority,
      parsedCategory: parsedCategory ?? this.parsedCategory,
      confidence: confidence ?? this.confidence,
      userConfirmed: userConfirmed ?? this.userConfirmed,
      targetModule: targetModule ?? this.targetModule,
      targetEntityId: targetEntityId ?? this.targetEntityId,
      createdAt: createdAt,
    );
  }
}

class ImportItemEdit {
  const ImportItemEdit({
    required this.id,
    this.parsedTitle,
    this.parsedDeadline,
    this.parsedDurationMinutes,
    this.parsedType,
    this.parsedPriority,
    this.parsedCategory,
    this.userConfirmed,
  });

  final String id;
  final String? parsedTitle;
  final String? parsedDeadline;
  final int? parsedDurationMinutes;
  final ImportParsedType? parsedType;
  final ImportPriority? parsedPriority;
  final String? parsedCategory;
  final bool? userConfirmed;
}

class ConfirmResult {
  const ConfirmResult({
    required this.batchId,
    required this.created,
    required this.skipped,
    required this.errors,
  });

  final String batchId;
  final int created;
  final int skipped;
  final List<ConfirmError> errors;
}

class ConfirmError {
  const ConfirmError({required this.itemId, required this.message});

  final String itemId;
  final String message;
}

const confidenceThreshold = 0.6;

const pendingTodoPrefix = 'pending-todo:';
const pendingTutoringPrefix = 'pending-tutoring:';

ImportSource parseImportSource(String raw) {
  return switch (raw) {
    'clipboard' => ImportSource.clipboard,
    'csv' => ImportSource.csv,
    'excel' => ImportSource.excel,
    _ => ImportSource.text,
  };
}

String importSourceToSql(ImportSource value) {
  return switch (value) {
    ImportSource.clipboard => 'clipboard',
    ImportSource.text => 'text',
    ImportSource.csv => 'csv',
    ImportSource.excel => 'excel',
  };
}

ImportBatchStatus parseImportBatchStatus(String raw) {
  return switch (raw) {
    'preview' => ImportBatchStatus.preview,
    'confirmed' => ImportBatchStatus.confirmed,
    'failed' => ImportBatchStatus.failed,
    _ => ImportBatchStatus.parsing,
  };
}

String importBatchStatusToSql(ImportBatchStatus value) {
  return switch (value) {
    ImportBatchStatus.parsing => 'parsing',
    ImportBatchStatus.preview => 'preview',
    ImportBatchStatus.confirmed => 'confirmed',
    ImportBatchStatus.failed => 'failed',
  };
}

ImportParsedType parseImportParsedType(String raw) {
  return switch (raw) {
    'study' => ImportParsedType.study,
    'tutoring' => ImportParsedType.tutoring,
    'fitness' => ImportParsedType.fitness,
    'general' => ImportParsedType.general,
    _ => ImportParsedType.unknown,
  };
}

String importParsedTypeToSql(ImportParsedType value) {
  return switch (value) {
    ImportParsedType.study => 'study',
    ImportParsedType.tutoring => 'tutoring',
    ImportParsedType.fitness => 'fitness',
    ImportParsedType.general => 'general',
    ImportParsedType.unknown => 'unknown',
  };
}

ImportPriority parseImportPriority(String raw) {
  return switch (raw) {
    'low' => ImportPriority.low,
    'high' => ImportPriority.high,
    'urgent' => ImportPriority.urgent,
    _ => ImportPriority.medium,
  };
}

String importPriorityToSql(ImportPriority value) {
  return switch (value) {
    ImportPriority.low => 'low',
    ImportPriority.medium => 'medium',
    ImportPriority.high => 'high',
    ImportPriority.urgent => 'urgent',
  };
}

ImportTargetModule? parseImportTargetModule(String? raw) {
  return switch (raw) {
    'study-time' => ImportTargetModule.studyTime,
    'fitness' => ImportTargetModule.fitness,
    'task-import' => ImportTargetModule.taskImport,
    _ => null,
  };
}

String? importTargetModuleToSql(ImportTargetModule? value) {
  return switch (value) {
    ImportTargetModule.studyTime => 'study-time',
    ImportTargetModule.fitness => 'fitness',
    ImportTargetModule.taskImport => 'task-import',
    null => null,
  };
}
