class DataPackExportOptions {
  const DataPackExportOptions({
    this.includeSettings = true,
    this.includeSkinFiles = true,
    this.includeSchoolSchedule = true,
    this.includeTutoring = true,
    this.includeTutoringHistory = true,
    this.includeCustomTasks = true,
    this.includeTodos = true,
    this.includeStudy = true,
    this.includeFitness = true,
    this.includeNotifications = false,
    this.includeHolidays = true,
  });

  final bool includeSettings;
  final bool includeSkinFiles;
  final bool includeSchoolSchedule;
  final bool includeTutoring;
  final bool includeTutoringHistory;
  final bool includeCustomTasks;
  final bool includeTodos;
  final bool includeStudy;
  final bool includeFitness;
  final bool includeNotifications;
  final bool includeHolidays;

  DataPackExportOptions copyWith({
    bool? includeSettings,
    bool? includeSkinFiles,
    bool? includeSchoolSchedule,
    bool? includeTutoring,
    bool? includeTutoringHistory,
    bool? includeCustomTasks,
    bool? includeTodos,
    bool? includeStudy,
    bool? includeFitness,
    bool? includeNotifications,
    bool? includeHolidays,
  }) {
    return DataPackExportOptions(
      includeSettings: includeSettings ?? this.includeSettings,
      includeSkinFiles: includeSkinFiles ?? this.includeSkinFiles,
      includeSchoolSchedule:
          includeSchoolSchedule ?? this.includeSchoolSchedule,
      includeTutoring: includeTutoring ?? this.includeTutoring,
      includeTutoringHistory:
          includeTutoringHistory ?? this.includeTutoringHistory,
      includeCustomTasks: includeCustomTasks ?? this.includeCustomTasks,
      includeTodos: includeTodos ?? this.includeTodos,
      includeStudy: includeStudy ?? this.includeStudy,
      includeFitness: includeFitness ?? this.includeFitness,
      includeNotifications: includeNotifications ?? this.includeNotifications,
      includeHolidays: includeHolidays ?? this.includeHolidays,
    );
  }

  Map<String, Object?> toJson() => {
        'includeSettings': includeSettings,
        'includeSkinFiles': includeSkinFiles,
        'includeSchoolSchedule': includeSchoolSchedule,
        'includeTutoring': includeTutoring,
        'includeTutoringHistory': includeTutoringHistory,
        'includeCustomTasks': includeCustomTasks,
        'includeTodos': includeTodos,
        'includeStudy': includeStudy,
        'includeFitness': includeFitness,
        'includeNotifications': includeNotifications,
        'includeHolidays': includeHolidays,
      };
}

class DataPackExportResult {
  const DataPackExportResult({
    required this.path,
    required this.tableCounts,
    required this.byteSize,
    this.cleanup = const {},
  });

  final String path;
  final Map<String, int> tableCounts;
  final int byteSize;
  final Map<String, dynamic> cleanup;
}

class DataPackImportResult {
  const DataPackImportResult({
    required this.path,
    required this.mode,
    required this.tableCounts,
    this.cleanup = const {},
  });

  final String path;
  final String mode;
  final Map<String, int> tableCounts;
  final Map<String, dynamic> cleanup;
}

const dataPackFormat = 'teacher-time-manager-datapack';
const dataPackVersion = 2;

String summarizeTableCounts(Map<String, int> counts) {
  final entries = [
    for (final item in counts.entries)
      if (item.value > 0) '${item.key} ${item.value}',
  ];
  return entries.isEmpty ? '无数据行' : entries.join('，');
}
