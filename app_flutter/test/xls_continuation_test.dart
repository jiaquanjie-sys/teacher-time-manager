import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:excel2003/src/biff/biff_records.dart';
import 'package:excel2003/src/biff/sst_parser.dart';

List<int> u16(int n) => [n & 255, n >> 8];
List<int> text16(String s) => s.codeUnits.expand(u16).toList();
List<int> record(int type, List<int> bytes) =>
    [...u16(type), ...u16(bytes.length), ...bytes];
List<String> decode(List<List<int>> parts, int count) {
  final bytes = Uint8List.fromList([
    ...record(0xfc, [count, 0, 0, 0, count, 0, 0, 0, ...parts.first]),
    for (final part in parts.skip(1)) ...record(0x3c, part),
  ]);
  final parser = SstParser();
  parser.parse(BiffParser(bytes).nextRecordWithContinue()!);
  return parser.strings;
}

void main() {
  test('Chinese text spans multiple continuation records', () {
    expect(
        decode([
          [6, 0, 1, ...text16('学校')],
          [1, ...text16('课程')],
          [1, ...text16('测试'), 1, 0, 0, 65],
        ], 2),
        ['学校课程测试', 'A']);
  });
  test('continuations can switch compressed and UTF16 encoding', () {
    expect(
        decode([
          [4, 0, 0, 65],
          [1, ...text16('中文')],
          [0, 66],
        ], 1),
        ['A中文B']);
  });
  test('new string on boundary has no extra encoding byte', () {
    expect(
        decode([
          [1, 0, 0, 65],
          [2, 0, 1, ...text16('课程')],
        ], 2),
        ['A', '课程']);
  });
  test('format runs and phonetic data cross boundaries without flags', () {
    expect(
        decode([
          [1, 0, 13, 1, 0, 3, 0, 0, 0, ...text16('课')],
          [0, 0],
          [0, 0, 9],
          [8, 7, 1, 0, 0, 90],
        ], 2),
        ['课', 'Z']);
  });
  test('large Chinese course cell keeps complete text and following cells', () {
    final value = List.filled(400, '测试课程/(1-2节)1周/教学楼/测试班\r\n').join();
    final characters = text16(value);
    expect(
        decode([
          [...u16(value.length), 1, ...characters.take(120)],
          [1, ...characters.skip(120).take(8000)],
          [1, ...characters.skip(8120), 1, 0, 0, 88],
        ], 2),
        [value, 'X']);
  });
  test('truncated strings and split UTF16 units are rejected', () {
    expect(
        () => decode([
              [2, 0, 1, ...text16('课')]
            ], 1),
        throwsFormatException);
    expect(
        () => decode([
              [1, 0, 1, 0],
              [1, 0]
            ], 1),
        throwsFormatException);
  });
}
