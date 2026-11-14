import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/domain/services/date_utils.dart';
import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';

void main() {
  group('dateOnlyError', () {
    test('accepts real calendar dates and pads via requireValidDateOnly', () {
      expect(dateOnlyError('2026-08-16'), isNull);
      expect(requireValidDateOnly('2026-8-1'), '2026-08-01');
    });

    test('rejects missing, malformed and impossible dates', () {
      expect(dateOnlyError(''), '请填写日期');
      expect(dateOnlyError('', allowEmpty: true), isNull);
      expect(dateOnlyError('2026/08/16'), '日期须为年-月-日');
      expect(dateOnlyError('2026-13-01'), '月份须为 1–12');
      expect(dateOnlyError('2026-02-30'), '日期不存在');
      expect(dateOnlyError('2019-08-16'), '年份须在 2020–2100');
    });

    test('requireValidDateOnly does not persist illegal values', () {
      expect(() => requireValidDateOnly('2026-02-30'), throwsA(isA<AppException>()));
    });
  });

  group('hhmmError', () {
    test('accepts 0–23 hours and 0–59 minutes', () {
      expect(hhmmError('0:0'), isNull);
      expect(requireValidHhmm('9:5'), '09:05');
      expect(hhmmError('23:59'), isNull);
    });

    test('rejects missing and out-of-range time', () {
      expect(hhmmError(''), '请填写时间');
      expect(hhmmError('', allowEmpty: true), isNull);
      expect(hhmmError('1930'), '时间须为时:分');
      expect(hhmmError('24:00'), '小时须为 0–23');
      expect(hhmmError('12:60'), '分钟须为 0–59');
    });

    test('requireValidHhmm does not persist illegal values', () {
      expect(() => requireValidHhmm('24:00'), throwsA(isA<AppException>()));
    });
  });
}
