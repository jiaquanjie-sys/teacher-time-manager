import 'package:teacher_time_manager/domain/services/basic_salary.dart';

const trialPoolSubject = '试听';
const trialPoolNamePrefix = '试听课·';
const trialConversionPrefix = '转化→';
const trialConversionRewardNote = '试听转化奖励';
const trialRewardPendingPrefix = '奖励待:';
const trialRewardGrantedMarker = '奖励已发';

/// 试听计入课时比例：按实际时长（小时）的一半统计。
const trialHoursFraction = 0.5;

/// 试听课计入统计的课时数（小时）。
double trialCountedHours(int durationMinutes) {
  if (durationMinutes <= 0) return 0;
  return durationMinutes / 60 * trialHoursFraction;
}

/// 试听池班级（对照旧 `isTrialPoolClass`）：不出现在首页学生筛选下拉。
bool isTrialPoolClass({required String name, required String subject}) {
  return subject == trialPoolSubject && name.startsWith(trialPoolNamePrefix);
}

String buildTrialPoolClassName(String gradeLevel, [String? gradeLabel]) {
  final label = (gradeLabel ?? '').trim().isNotEmpty
      ? gradeLabel!.trim()
      : (isGradeLevel(gradeLevel) ? gradeLevelLabels[gradeLevel]! : gradeLevel);
  return '$trialPoolNamePrefix$label';
}

String formatTrialSessionNotes(String studentName, [String? extraNotes]) {
  final name = studentName.trim();
  final extra = extraNotes?.trim() ?? '';
  return extra.isEmpty ? name : '$name｜$extra';
}

String extractTrialStudentName(String notes) {
  final trimmed = notes.trim();
  if (trimmed.isEmpty || trimmed == '试听课') {
    return '';
  }
  final separator = trimmed.indexOf('｜');
  return (separator >= 0 ? trimmed.substring(0, separator) : trimmed).trim();
}

bool isTrialSessionConverted(String notes) =>
    notes.contains(trialConversionPrefix);

String? extractConvertedClassId(String notes) {
  final match = RegExp(r'转化→([^｜]+)').firstMatch(notes);
  final classId = match?.group(1)?.trim();
  return (classId == null || classId.isEmpty) ? null : classId;
}

double? extractTrialConversionRewardPendingHours(String notes) {
  final match = RegExp(r'奖励待:([\d.]+)').firstMatch(notes);
  if (match == null) return null;
  final hours = double.tryParse(match.group(1) ?? '');
  if (hours == null || hours <= 0) return null;
  return hours;
}

bool isTrialConversionRewardPending(String notes) {
  return extractTrialConversionRewardPendingHours(notes) != null;
}

bool isTrialConversionRewardGranted(String notes) {
  return notes.contains(trialRewardGrantedMarker);
}

String removeTrialConversionMarkers(String notes) {
  return notes
      .replaceAll(RegExp(r'｜转化→[^｜]*'), '')
      .replaceAll(RegExp(r'｜奖励待:[^｜]*'), '')
      .replaceAll(RegExp(r'｜奖励已发'), '')
      .replaceAll('｜奖励禁用', '')
      .trim();
}

String appendTrialConversionMarker(
  String notes,
  String classId, {
  double? pendingRewardHours,
}) {
  final cleaned = removeTrialConversionMarkers(notes);
  var result = '$cleaned｜$trialConversionPrefix$classId';
  if (pendingRewardHours != null && pendingRewardHours > 0) {
    result += '｜$trialRewardPendingPrefix$pendingRewardHours';
  }
  return result;
}

String markTrialConversionRewardGranted(String notes) {
  final withoutPending = notes.replaceAll(RegExp(r'｜奖励待:[^｜]*'), '');
  if (withoutPending.contains(trialRewardGrantedMarker)) {
    return withoutPending;
  }
  return '$withoutPending｜$trialRewardGrantedMarker';
}

/// 删除未确定转化奖励：去掉待发课时，保留转化事实，并标记为不发放。
String disablePendingTrialConversionReward(String notes) {
  var next = notes.replaceAll(RegExp(r'｜奖励待:[^｜]*'), '').trim();
  if (isTrialConversionRewardGranted(next) || next.contains('｜奖励禁用')) {
    return next;
  }
  if (next.contains(trialConversionPrefix)) {
    return '$next｜奖励禁用';
  }
  return next;
}

String formatConversionRewardNote(double rewardHours) {
  final hours = (rewardHours * 100).round() / 100;
  return '$trialConversionRewardNote｜$hours';
}

double? extractConversionRewardHours(String? notes) {
  final trimmed = (notes ?? '').trim();
  if (!trimmed.startsWith(trialConversionRewardNote)) return null;
  final suffix = trimmed.substring(trialConversionRewardNote.length);
  if (!suffix.startsWith('｜')) return null;
  final hours = double.tryParse(suffix.substring(1).trim());
  if (hours == null || hours <= 0) return null;
  return (hours * 100).round() / 100;
}

bool isConversionRewardSession({
  required String lessonType,
  required String notes,
}) {
  final trimmed = notes.trim();
  return lessonType == 'regular' &&
      (trimmed == trialConversionRewardNote ||
          trimmed.startsWith('$trialConversionRewardNote｜'));
}

String trialSessionTitle({required String notes}) {
  final name = extractTrialStudentName(notes);
  return name.isEmpty ? '试听课' : name;
}
