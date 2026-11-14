/// 从教务教室字段提取短代号，如 B301多媒体 → B301。
String extractRoomCode(String location) {
  final text = location.trim();
  if (text.isEmpty) return '';
  final head = text.split('/').first.trim();
  final match = RegExp(r'^(\d*[A-Za-z]+\d+[A-Za-z]*)').firstMatch(head);
  return match?.group(1) ?? head;
}

/// 从教务教学班字段提取班级编号，如 …-0022 → 0022。
String extractClassCode(String className) {
  final text = className.trim();
  if (text.isEmpty) return '';
  final match = RegExp(r'-(\d+)\s*$').firstMatch(text);
  if (match != null) return match.group(1)!;
  if (RegExp(r'^\d+$').hasMatch(text)) return text;
  return text;
}

/// 周视图/列表副标题：教室代号 + 班级编号。
String formatSchoolPlaceLine(String? location, String? className) {
  final room = extractRoomCode(location ?? '');
  final teachingClass = extractClassCode(className ?? '');
  return [room, teachingClass].where((part) => part.isNotEmpty).join(' · ');
}
