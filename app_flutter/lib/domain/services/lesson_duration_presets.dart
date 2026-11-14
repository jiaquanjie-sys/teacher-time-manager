import 'package:teacher_time_manager/domain/models/tutoring.dart';

/// 机构常用课时长度（分钟）解析与校验。
const kDefaultLessonDurationPresets = <int>[40, 45, 60, 80, 90, 120];
const kLessonDurationMinMinutes = 15;
const kLessonDurationMaxMinutes = 180;

/// 解析逗号/竖线分隔的分钟列表；非法或空则回落默认。
List<int> parseLessonDurationPresets(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return List<int>.from(kDefaultLessonDurationPresets);
  final seen = <int>{};
  final out = <int>[];
  for (final part in text.split(RegExp(r'[,|]'))) {
    final minutes = int.tryParse(part.trim());
    if (minutes == null) continue;
    if (minutes < kLessonDurationMinMinutes ||
        minutes > kLessonDurationMaxMinutes) {
      continue;
    }
    if (seen.contains(minutes)) continue;
    seen.add(minutes);
    out.add(minutes);
  }
  if (out.isEmpty) return List<int>.from(kDefaultLessonDurationPresets);
  out.sort();
  return out;
}

String encodeLessonDurationPresets(List<int> minutes) {
  final normalized = normalizeLessonDurationPresets(minutes);
  return normalized.join(',');
}

/// 去重、排序、夹紧范围；若结果为空则回落默认。
List<int> normalizeLessonDurationPresets(Iterable<int> minutes) {
  final seen = <int>{};
  final out = <int>[];
  for (final raw in minutes) {
    final minutesValue = raw;
    if (minutesValue < kLessonDurationMinMinutes ||
        minutesValue > kLessonDurationMaxMinutes) {
      continue;
    }
    if (seen.contains(minutesValue)) continue;
    seen.add(minutesValue);
    out.add(minutesValue);
  }
  if (out.isEmpty) return List<int>.from(kDefaultLessonDurationPresets);
  out.sort();
  return out;
}

List<int> resolveLessonDurationPresets(List<int>? institutionPresets) {
  if (institutionPresets == null || institutionPresets.isEmpty) {
    return List<int>.from(kDefaultLessonDurationPresets);
  }
  return normalizeLessonDurationPresets(institutionPresets);
}

List<int> presetsForInstitutionId(
  String? institutionId,
  List<SalaryInstitution> institutions,
) {
  if (institutionId == null || institutionId.trim().isEmpty) {
    return List<int>.from(kDefaultLessonDurationPresets);
  }
  for (final item in institutions) {
    if (item.id == institutionId) {
      return resolveLessonDurationPresets(item.lessonDurationPresets);
    }
  }
  return List<int>.from(kDefaultLessonDurationPresets);
}

String formatLessonDurationMinutes(int minutes) {
  if (minutes <= 0) return '—';
  if (minutes % 60 == 0) return '${minutes ~/ 60} 小时';
  if (minutes > 60) {
    return '${minutes ~/ 60} 小时 ${minutes % 60} 分';
  }
  return '$minutes 分';
}

bool isPresetLessonDuration(int minutes, List<int> presets) {
  return presets.contains(minutes);
}
