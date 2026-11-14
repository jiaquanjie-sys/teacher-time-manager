import 'package:teacher_time_manager/core/result/app_exception.dart';

const durationHourOptions = [0.5, 1.0, 1.5, 2.0, 2.5, 3.0];

String? hhmmError(
  String raw, {
  bool allowEmpty = false,
  bool allowHour24 = false,
}) {
  final text = raw.trim();
  if (text.isEmpty) return allowEmpty ? null : '请填写时间';
  // 编辑中的半成品（如 7: / 7:0）不报错，避免打断输入。
  final editing = RegExp(r'^(\d{0,2}):(\d{0,2})$').firstMatch(text);
  if (editing == null) return '时间须为时:分';
  final hourRaw = editing.group(1) ?? '';
  final minuteRaw = editing.group(2) ?? '';
  if (hourRaw.isEmpty || minuteRaw.isEmpty) return null;
  final hour = int.parse(hourRaw);
  final minute = int.parse(minuteRaw);
  if (allowHour24 && hour == 24 && minute == 0) return null;
  if (hour > 23) return '小时须为 0–23';
  if (minute > 59) return '分钟须为 0–59';
  return null;
}

String requireValidHhmm(String raw, {bool allowEmpty = false}) {
  final error = hhmmError(raw, allowEmpty: allowEmpty);
  if (error != null) throw AppException(error);
  final text = raw.trim();
  if (text.isEmpty) return '';
  final parts = text.split(':').map(int.parse).toList();
  return '${parts[0].toString().padLeft(2, '0')}:${parts[1].toString().padLeft(2, '0')}';
}

String normalizeHhmm(String raw) {
  final parts = raw.trim().split(':');
  final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
  final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  final h = hour.clamp(0, 23);
  final m = minute.clamp(0, 59);
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

String addMinutesToHhmm(String hhmm, int minutes) {
  final normalized = normalizeHhmm(hhmm);
  final parts = normalized.split(':').map(int.parse).toList();
  var total = parts[0] * 60 + parts[1] + minutes;
  total = total.clamp(0, 24 * 60 - 1);
  final hour = total ~/ 60;
  final minute = total % 60;
  return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

int diffMinutesHhmm(String start, String end) {
  final a = normalizeHhmm(start).split(':').map(int.parse).toList();
  final b = normalizeHhmm(end).split(':').map(int.parse).toList();
  return (b[0] * 60 + b[1]) - (a[0] * 60 + a[1]);
}

String formatDurationLabel(double hours) {
  final minutes = (hours * 60).round();
  if (minutes % 30 == 0) {
    if (hours == hours.roundToDouble()) {
      return '${hours.toInt()} 小时';
    }
    return '${hours.toStringAsFixed(1)} 小时';
  }
  return '$minutes 分钟';
}

List<double> durationChoicesIncluding(double hours) {
  final rounded = (hours * 60).round() / 60.0;
  if (durationHourOptions.any((item) => (item - rounded).abs() < 0.001)) {
    return durationHourOptions;
  }
  return [...durationHourOptions, rounded]..sort();
}

double hoursFromMinutes(int minutes) {
  final value = minutes <= 0 ? 60 : minutes;
  return value / 60.0;
}

String nextDetailedTimeSlot([DateTime? now, int stepMinutes = 30]) {
  final stamp = now ?? DateTime.now();
  final total = stamp.hour * 60 + stamp.minute;
  final step = stepMinutes < 1 ? 1 : stepMinutes;
  final next = (((total + 1) / step).ceil() * step) % (24 * 60);
  final hour = next ~/ 60;
  final minute = next % 60;
  return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}
