import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/domain/services/home_toolbar_order.dart';

void main() {
  test('normalize fills missing ids and drops unknowns', () {
    expect(
      normalizeHomeToolbarOrder('nav,stats,bogus,nav'),
      ['nav', 'stats', 'controls', 'period', 'student'],
    );
  });

  test('empty raw yields default order', () {
    expect(normalizeHomeToolbarOrder(null), kHomeToolbarDefaultOrder);
    expect(normalizeHomeToolbarOrder(''), kHomeToolbarDefaultOrder);
    expect(normalizeHomeToolbarOrder('  '), kHomeToolbarDefaultOrder);
  });

  test('encode round-trips and isDefault detects default', () {
    final custom = ['nav', 'controls', 'stats', 'period', 'student'];
    expect(encodeHomeToolbarOrder(custom), 'nav,controls,stats,period,student');
    expect(isDefaultHomeToolbarOrder(custom), isFalse);
    expect(isDefaultHomeToolbarOrder(kHomeToolbarDefaultOrder), isTrue);
    expect(isDefaultHomeToolbarOrder([]), isTrue);
  });
}
