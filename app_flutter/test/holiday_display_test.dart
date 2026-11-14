import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/services/holiday_display.dart';

void main() {
  test('holiday visual type recognizes statutory holidays and workdays', () {
    expect(
      holidayVisualType('holiday', '元旦'),
      HolidayVisualType.newYear,
    );
    expect(
      holidayVisualType('holiday', '春节'),
      HolidayVisualType.springFestival,
    );
    expect(
      holidayVisualType('holiday', '清明节'),
      HolidayVisualType.qingming,
    );
    expect(
      holidayVisualType('holiday', '劳动节'),
      HolidayVisualType.laborDay,
    );
    expect(
      holidayVisualType('holiday', '端午节'),
      HolidayVisualType.dragonBoat,
    );
    expect(
      holidayVisualType('holiday', '中秋节'),
      HolidayVisualType.midAutumn,
    );
    expect(
      holidayVisualType('holiday', '国庆节'),
      HolidayVisualType.nationalDay,
    );
    expect(
      holidayVisualType('workday', null),
      HolidayVisualType.workday,
    );
    expect(
      holidayVisualType('holiday', '其他假期'),
      HolidayVisualType.generic,
    );
  });

  test('Qingming and workday use approved orange badge colors', () {
    expect(holidayBadgeColor('holiday', '清明节'), const Color(0xFFEA580C));
    expect(holidayBadgeColor('workday'), const Color(0xFFB45309));
  });

  test('scheme A maps every holiday type to a distinct PNG asset', () {
    final assets = <String>{};
    for (final type in HolidayVisualType.values) {
      final asset = holidayStickerAsset(type);
      expect(asset, endsWith('.png'));
      assets.add(asset);
    }
    expect(assets, hasLength(HolidayVisualType.values.length));
  });

  testWidgets('all Scheme A PNG assets are bundled', (tester) async {
    for (final type in HolidayVisualType.values) {
      final data = await rootBundle.load(holidayStickerAsset(type));
      expect(data.lengthInBytes, greaterThan(0));
    }
  });
}
