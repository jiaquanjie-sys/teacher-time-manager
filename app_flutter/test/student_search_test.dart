import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/services/student_search.dart';

void main() {
  test('student search matches name, pinyin, initials and subject', () {
    expect(
      studentMatchesKeyword(name: '吴优', subject: '物理', query: '吴'),
      isTrue,
    );
    expect(
      studentMatchesKeyword(name: '吴优', subject: '物理', query: 'wuyou'),
      isTrue,
    );
    expect(
      studentMatchesKeyword(name: '吴优', subject: '物理', query: 'wu you'),
      isTrue,
    );
    expect(
      studentMatchesKeyword(name: '吴优', subject: '物理', query: 'wy'),
      isTrue,
    );
    expect(
      studentMatchesKeyword(name: '吴优', subject: '物理', query: 'wuli'),
      isTrue,
    );
    expect(
      studentMatchesKeyword(name: '吴优', subject: '物理', query: '物理'),
      isTrue,
    );
    expect(
      studentMatchesKeyword(name: '吴优', subject: '物理', query: '语文'),
      isFalse,
    );
  });

  test('near typo and same pinyin names', () {
    expect(runeLevenshtein('徐芯', '徐欣'), 1);
    expect(isNearTypoName('徐芯', '徐欣'), isTrue);
    expect(chineseNamesSharePinyin('徐芯', '徐欣'), isTrue);
    expect(isNearTypoName('徐芯', '徐芯'), isFalse);
    expect(isNearTypoName('邓晋晖', '吴优'), isFalse);
  });
}
