import 'dart:convert';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/models/holiday_calendar.dart';

/// 解析 timor.tech `/api/holiday/year/{year}`。
/// 仅收录带名称的法定假日 / 调休上班日，不写入周末推算。
List<HolidayCalendarDay> parseTimorYearHolidays(int year, String body) {
  late final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    throw const AppException('节假日接口返回格式无效');
  }
  if (decoded is! Map) {
    throw const AppException('节假日接口返回格式无效');
  }
  final code = decoded['code'];
  if (code != 0 && code != '0') {
    throw AppException('节假日接口返回错误：${decoded['code']}');
  }
  final holiday = decoded['holiday'];
  if (holiday == null) return const [];
  if (holiday is! Map) {
    throw const AppException('节假日接口返回格式无效');
  }

  final days = <HolidayCalendarDay>[];
  for (final entry in holiday.entries) {
    final value = entry.value;
    if (value is! Map) continue;
    final name = '${value['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    final dateKey = _dateKeyOf(year, value['date'], entry.key.toString());
    if (dateKey == null) continue;
    final isHoliday = value['holiday'] == true || value['holiday'] == 1;
    days.add(
      HolidayCalendarDay(
        dateKey: dateKey,
        year: year,
        kind: isHoliday ? 'holiday' : 'workday',
        name: name,
      ),
    );
  }
  days.sort((a, b) => a.dateKey.compareTo(b.dateKey));
  return days;
}

List<int> holidayCalendarYearsAround(int year) => [year - 1, year, year + 1];

String? _dateKeyOf(int year, Object? rawDate, String monthDayKey) {
  final fromField = rawDate?.toString().trim() ?? '';
  if (_isDateKey(fromField)) return fromField;
  final match = RegExp(r'^(\d{2})-(\d{2})$').firstMatch(monthDayKey);
  if (match == null) return null;
  return '$year-${match.group(1)}-${match.group(2)}';
}

bool _isDateKey(String value) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value);
