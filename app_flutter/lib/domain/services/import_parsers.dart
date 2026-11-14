import 'package:teacher_time_manager/domain/models/import_task.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';

class DateParseResult {
  const DateParseResult({this.deadline, this.matchedText});

  final String? deadline;
  final String? matchedText;
}

class DurationParseResult {
  const DurationParseResult({this.minutes, this.matchedText});

  final int? minutes;
  final String? matchedText;
}

class TypeClassification {
  const TypeClassification({
    required this.parsedType,
    required this.parsedCategory,
    this.matchedKeyword,
  });

  final ImportParsedType parsedType;
  final String parsedCategory;
  final String? matchedKeyword;
}

class LineParseResult {
  const LineParseResult({
    required this.rawLine,
    required this.parsedTitle,
    this.parsedDeadline,
    this.parsedDurationMinutes,
    required this.parsedType,
    required this.parsedPriority,
    required this.parsedCategory,
    required this.confidence,
    required this.userConfirmed,
  });

  final String rawLine;
  final String parsedTitle;
  final String? parsedDeadline;
  final int? parsedDurationMinutes;
  final ImportParsedType parsedType;
  final ImportPriority parsedPriority;
  final String parsedCategory;
  final double confidence;
  final bool userConfirmed;
}

const _cnWeekday = {
  '一': 1,
  '二': 2,
  '三': 3,
  '四': 4,
  '五': 5,
  '六': 6,
  '日': 7,
  '天': 7,
};

final _hourPattern =
    RegExp(r'(?:约|大约|大概)?\s*(\d+(?:\.\d+)?)\s*(?:个)?\s*(?:小时|钟头|h|H)');
final _minutePattern =
    RegExp(r'(\d+(?:\.\d+)?)\s*(?:分钟|分|min)', caseSensitive: false);
final _headerAliases = {
  'title': ['任务', '标题', 'title'],
  'deadline': ['截止', 'deadline', '截止日期'],
  'duration': ['时长', 'duration', '时长分钟'],
  'type': ['类型', 'type'],
  'priority': ['优先级', 'priority'],
};

DateParseResult parseDateFromLine(String line, DateTime referenceDate) {
  final absolute =
      RegExp(r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(line);
  if (absolute != null) {
    return DateParseResult(
      deadline: _parseAbsoluteDate(absolute),
      matchedText: absolute.group(0),
    );
  }
  final tomorrow = RegExp('明天').firstMatch(line);
  if (tomorrow != null) {
    return DateParseResult(
      deadline: toLocalDateString(addCalendarDays(referenceDate, 1)),
      matchedText: tomorrow.group(0),
    );
  }
  final dayAfter = RegExp('后天').firstMatch(line);
  if (dayAfter != null) {
    return DateParseResult(
      deadline: toLocalDateString(addCalendarDays(referenceDate, 2)),
      matchedText: dayAfter.group(0),
    );
  }
  final nextWeek = RegExp(r'下(?:周|星期)?([一二三四五六日天])(?:前|后)?').firstMatch(line);
  if (nextWeek != null) {
    return DateParseResult(
      deadline: _resolveWeekday(referenceDate, nextWeek.group(1)!, next: true),
      matchedText: nextWeek.group(0),
    );
  }
  final thisWeek = RegExp(r'本(?:周|星期)([一二三四五六日天])(?:前|后)?').firstMatch(line);
  if (thisWeek != null) {
    return DateParseResult(
      deadline: _resolveWeekday(referenceDate, thisWeek.group(1)!, next: false),
      matchedText: thisWeek.group(0),
    );
  }
  return const DateParseResult();
}

DurationParseResult parseDurationFromLine(String line) {
  final halfDay = RegExp('半天').firstMatch(line);
  if (halfDay != null) {
    return DurationParseResult(minutes: 240, matchedText: halfDay.group(0));
  }
  final hours = _hourPattern.firstMatch(line);
  if (hours != null) {
    final value = double.tryParse(hours.group(1)!);
    if (value != null && value > 0) {
      return DurationParseResult(
        minutes: (value * 60).round(),
        matchedText: hours.group(0),
      );
    }
  }
  final minutes = _minutePattern.firstMatch(line);
  if (minutes != null) {
    final value = double.tryParse(minutes.group(1)!);
    if (value != null && value > 0) {
      return DurationParseResult(
        minutes: value.round(),
        matchedText: minutes.group(0),
      );
    }
  }
  return const DurationParseResult();
}

TypeClassification classifyType(String line) {
  const rules =
      <({List<String> keywords, ImportParsedType type, String category})>[
    (
      keywords: ['备课', '教案'],
      type: ImportParsedType.study,
      category: 'lesson_prep'
    ),
    (
      keywords: ['论文', '科研'],
      type: ImportParsedType.study,
      category: 'research'
    ),
    (
      keywords: ['考证', '证书', '资格考试'],
      type: ImportParsedType.study,
      category: 'certification'
    ),
    (
      keywords: ['技能', '学习', '读书', '复习', '实训', '批改', '报告'],
      type: ImportParsedType.study,
      category: 'other',
    ),
    (
      keywords: ['辅导', '家教', '补课'],
      type: ImportParsedType.tutoring,
      category: 'other'
    ),
    (
      keywords: ['跑', '跑步', '健身', '游泳', '瑜伽', '运动', '锻炼'],
      type: ImportParsedType.fitness,
      category: 'other',
    ),
  ];
  final normalized = line.toLowerCase();
  for (final rule in rules) {
    for (final keyword in rule.keywords) {
      if (normalized.contains(keyword.toLowerCase())) {
        return TypeClassification(
          parsedType: rule.type,
          parsedCategory: rule.category,
          matchedKeyword: keyword,
        );
      }
    }
  }
  return const TypeClassification(
    parsedType: ImportParsedType.unknown,
    parsedCategory: 'other',
  );
}

LineParseResult parseLine(String line, DateTime referenceDate) {
  final rawLine = line.trim();
  final dateResult = parseDateFromLine(rawLine, referenceDate);
  final durationResult = parseDurationFromLine(rawLine);
  final typeResult = classifyType(rawLine);
  final parsedPriority = _parsePriority(rawLine);
  final hasTypeKeyword = typeResult.matchedKeyword != null;
  final hasDate = dateResult.deadline != null;
  final hasDuration = durationResult.minutes != null;

  if (!hasTypeKeyword && !hasDate && !hasDuration) {
    return LineParseResult(
      rawLine: rawLine,
      parsedTitle: rawLine,
      parsedType: ImportParsedType.unknown,
      parsedPriority: parsedPriority,
      parsedCategory: 'other',
      confidence: 0,
      userConfirmed: false,
    );
  }

  var parsedTitle = _buildTitle(
    rawLine,
    dateResult.matchedText,
    durationResult.matchedText,
  );
  if (parsedTitle.isEmpty) parsedTitle = rawLine;

  final confidence = _computeConfidence(
    hasTypeKeyword: hasTypeKeyword,
    hasDate: hasDate,
    hasDuration: hasDuration,
    hasTitle: parsedTitle.isNotEmpty,
  );
  var parsedDurationMinutes = durationResult.minutes;
  parsedDurationMinutes ??= _defaultEstimatedMinutes(
    typeResult.parsedType,
    typeResult.parsedCategory,
  );

  return LineParseResult(
    rawLine: rawLine,
    parsedTitle: parsedTitle,
    parsedDeadline: dateResult.deadline,
    parsedDurationMinutes: parsedDurationMinutes,
    parsedType: typeResult.parsedType,
    parsedPriority: parsedPriority,
    parsedCategory: typeResult.parsedCategory,
    confidence: confidence,
    userConfirmed: confidence >= confidenceThreshold,
  );
}

/// I-020：若首行是表头则按列映射，否则每行当标题（I-021）。
List<LineParseResult> parseCsvOrLines(String text, DateTime referenceDate) {
  final lines = splitImportLines(text);
  if (lines.isEmpty) return const [];
  final mapping = _detectHeaderMapping(lines.first);
  if (mapping == null) {
    return [for (final line in lines) parseLine(line, referenceDate)];
  }

  final results = <LineParseResult>[];
  for (final line in lines.skip(1)) {
    final cells = _splitCsvRow(line);
    String cell(String key) {
      final index = mapping[key];
      if (index == null || index >= cells.length) return '';
      return cells[index].trim();
    }

    final title = cell('title');
    final deadlineCell = cell('deadline');
    final durationCell = cell('duration');
    final typeCell = cell('type');
    final priorityCell = cell('priority');
    final synthetic = [
      title,
      if (deadlineCell.isNotEmpty) deadlineCell,
      if (durationCell.isNotEmpty) durationCell,
      if (typeCell.isNotEmpty) typeCell,
      if (priorityCell.isNotEmpty) priorityCell,
    ].join(' ');
    final parsed =
        parseLine(synthetic.isEmpty ? line : synthetic, referenceDate);
    results.add(
      LineParseResult(
        rawLine: line,
        parsedTitle: title.isEmpty ? parsed.parsedTitle : title,
        parsedDeadline: deadlineCell.isEmpty
            ? parsed.parsedDeadline
            : parseDateFromLine(deadlineCell, referenceDate).deadline ??
                parsed.parsedDeadline,
        parsedDurationMinutes: durationCell.isEmpty
            ? parsed.parsedDurationMinutes
            : (int.tryParse(durationCell) ??
                parseDurationFromLine(durationCell).minutes ??
                parsed.parsedDurationMinutes),
        parsedType: typeCell.isEmpty
            ? parsed.parsedType
            : _typeFromLabel(typeCell, parsed.parsedType),
        parsedPriority: priorityCell.isEmpty
            ? parsed.parsedPriority
            : _priorityFromLabel(priorityCell, parsed.parsedPriority),
        parsedCategory: parsed.parsedCategory,
        confidence: parsed.confidence == 0 && title.isNotEmpty
            ? 0.5
            : parsed.confidence,
        userConfirmed: parsed.userConfirmed,
      ),
    );
  }
  return results;
}

List<String> splitImportLines(String text) {
  return [
    for (final line in text.split(RegExp(r'\r?\n')))
      if (line.trim().isNotEmpty) line.trim(),
  ].take(200).toList();
}

Map<String, int>? _detectHeaderMapping(String firstLine) {
  final cells =
      _splitCsvRow(firstLine).map((cell) => cell.trim().toLowerCase()).toList();
  final mapping = <String, int>{};
  for (final entry in _headerAliases.entries) {
    for (var index = 0; index < cells.length; index++) {
      if (entry.value.any((alias) => cells[index] == alias.toLowerCase())) {
        mapping[entry.key] = index;
        break;
      }
    }
  }
  if (!mapping.containsKey('title')) return null;
  if (mapping.length < 2) return null;
  return mapping;
}

List<String> _splitCsvRow(String line) {
  if (line.contains('\t')) {
    return line.split('\t');
  }
  final cells = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final char = line[i];
    if (char == '"') {
      inQuotes = !inQuotes;
    } else if (char == ',' && !inQuotes) {
      cells.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(char);
    }
  }
  cells.add(buffer.toString());
  return cells;
}

ImportParsedType _typeFromLabel(String raw, ImportParsedType fallback) {
  return switch (raw.trim()) {
    '学习' || 'study' => ImportParsedType.study,
    '辅导' || 'tutoring' => ImportParsedType.tutoring,
    '健身' || 'fitness' => ImportParsedType.fitness,
    '通用' || 'general' => ImportParsedType.general,
    '未知' || 'unknown' => ImportParsedType.unknown,
    _ => classifyType(raw).parsedType == ImportParsedType.unknown
        ? fallback
        : classifyType(raw).parsedType,
  };
}

ImportPriority _priorityFromLabel(String raw, ImportPriority fallback) {
  if (RegExp(r'紧急|urgent', caseSensitive: false).hasMatch(raw)) {
    return ImportPriority.urgent;
  }
  if (RegExp('高').hasMatch(raw) || raw.toLowerCase() == 'high') {
    return ImportPriority.high;
  }
  if (RegExp('低').hasMatch(raw) || raw.toLowerCase() == 'low') {
    return ImportPriority.low;
  }
  if (raw.toLowerCase() == 'medium' || raw.contains('中')) {
    return ImportPriority.medium;
  }
  return fallback;
}

DateTime mondayOfWeek(DateTime date) {
  return DateTime(date.year, date.month, date.day - (date.weekday - 1));
}

String? _resolveWeekday(DateTime referenceDate, String weekdayChar,
    {required bool next}) {
  final weekday = _cnWeekday[weekdayChar];
  if (weekday == null) return null;
  final monday = mondayOfWeek(referenceDate);
  final base = next ? addCalendarDays(monday, 7) : monday;
  return toLocalDateString(addCalendarDays(base, weekday - 1));
}

String? _parseAbsoluteDate(RegExpMatch match) {
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

ImportPriority _parsePriority(String line) {
  if (RegExp(r'紧急|urgent', caseSensitive: false).hasMatch(line)) {
    return ImportPriority.urgent;
  }
  if (RegExp(r'高优先级|重要|优先').hasMatch(line)) {
    return ImportPriority.high;
  }
  if (RegExp('低优先级').hasMatch(line)) {
    return ImportPriority.low;
  }
  return ImportPriority.medium;
}

String _buildTitle(String line, String? dateText, String? durationText) {
  var title = line;
  if (dateText != null && dateText.isNotEmpty) {
    title = title.replaceFirst(dateText, '');
  }
  if (durationText != null && durationText.isNotEmpty) {
    title = title.replaceFirst(durationText, '');
  }
  title = title
      .replaceAll(RegExp(r'紧急|urgent', caseSensitive: false), '')
      .replaceAll(RegExp(r'高优先级|重要|优先'), '')
      .replaceAll('低优先级', '')
      .replaceAll(RegExp('[，,。；;、]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  title = title.replaceFirst(RegExp(r'^(?:需要|须|要)?完成\s*'), '').trim();
  return title;
}

double _computeConfidence({
  required bool hasTypeKeyword,
  required bool hasDate,
  required bool hasDuration,
  required bool hasTitle,
}) {
  if (!hasTitle) return 0;
  if (hasTypeKeyword && hasDate && hasDuration) return 0.9;
  if ((hasTypeKeyword && hasDate) ||
      (hasTypeKeyword && hasDuration) ||
      (hasDate && hasDuration)) {
    return 0.75;
  }
  if (hasTypeKeyword || hasDate || hasDuration) return 0.5;
  return 0.3;
}

int? _defaultEstimatedMinutes(ImportParsedType type, String category) {
  if (type == ImportParsedType.study) {
    return switch (category) {
      'lesson_prep' => 90,
      'research' => 120,
      _ => 60,
    };
  }
  if (type == ImportParsedType.fitness) return 45;
  return null;
}

String inferFitnessActivityType(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty) return '运动';
  const keywords = [
    ('晨跑', '跑步'),
    ('跑步', '跑步'),
    ('跑', '跑步'),
    ('游泳', '游泳'),
    ('瑜伽', '瑜伽'),
    ('健身', '健身'),
    ('锻炼', '锻炼'),
  ];
  for (final pair in keywords) {
    if (trimmed.contains(pair.$1)) return pair.$2;
  }
  final classified = classifyType(trimmed);
  if (classified.parsedType == ImportParsedType.fitness &&
      classified.matchedKeyword != null) {
    return classified.matchedKeyword!;
  }
  return trimmed;
}

ImportItem mergeItemWithEdit(ImportItem item, ImportItemEdit edit) {
  return ImportItem(
    id: item.id,
    batchId: item.batchId,
    rawLine: item.rawLine,
    parsedTitle: edit.parsedTitle ?? item.parsedTitle,
    parsedDeadline: edit.parsedDeadline ?? item.parsedDeadline,
    parsedDurationMinutes:
        edit.parsedDurationMinutes ?? item.parsedDurationMinutes,
    parsedType: edit.parsedType ?? item.parsedType,
    parsedPriority: edit.parsedPriority ?? item.parsedPriority,
    parsedCategory: edit.parsedCategory ?? item.parsedCategory,
    confidence: item.confidence,
    userConfirmed: edit.userConfirmed ?? item.userConfirmed,
    targetModule: item.targetModule,
    targetEntityId: item.targetEntityId,
    createdAt: item.createdAt,
  );
}
