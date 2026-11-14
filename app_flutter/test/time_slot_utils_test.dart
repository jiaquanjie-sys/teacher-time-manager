import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/services/time_slot_utils.dart';

void main() {
  test('durationChoicesIncluding keeps standard options', () {
    expect(durationChoicesIncluding(1.0), durationHourOptions);
  });

  test('durationChoicesIncluding adds non-standard block length', () {
    expect(durationChoicesIncluding(0.75), contains(0.75));
    expect(durationChoicesIncluding(0.75).last, 3.0);
  });

  test('hoursFromMinutes defaults invalid to one hour', () {
    expect(hoursFromMinutes(0), 1);
    expect(hoursFromMinutes(90), 1.5);
  });

  test('formatDurationLabel uses minutes for non-half-hour blocks', () {
    expect(formatDurationLabel(0.75), '45 分钟');
  });
}
