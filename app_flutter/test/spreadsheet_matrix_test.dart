import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/files/spreadsheet_matrix.dart';
import 'package:teacher_time_manager/domain/services/schedule_excel_parser.dart';

void main() {
  final regressionPath = Platform.environment['TTM_SCHOOL_XLS_REGRESSION'];
  test('reported long-cell workbook decodes all courses without warnings', () {
    final book =
        decodeSpreadsheetBytes(File(regressionPath!).readAsBytesSync());
    final preview = parseScheduleMatrix(book.matrix, book.sheetName);
    expect(preview.errors, isEmpty);
    expect(preview.warnings, isEmpty);
    expect(preview.rows.length, 166);
    expect(preview.rows.map((r) => r.courseName).toSet(), {
      '智能网联汽车整车综合测试实训',
      '智能电动汽车检修实训',
      '机械制图与CAD',
    });
    expect(
        book.matrix.expand((r) => r).any((s) => s.contains('\u0000')), isFalse);
  },
      skip: regressionPath == null
          ? 'Set TTM_SCHOOL_XLS_REGRESSION for private workbook'
          : false);
  test('legacy binary XLS sample produces a valid schedule preview', () {
    final book = decodeSpreadsheetBytes(
        File('../docs/samples/school-schedule-teacher-sample.xls')
            .readAsBytesSync());
    final preview = parseScheduleMatrix(book.matrix, book.sheetName);
    expect(book.matrix, isNotEmpty);
    expect(preview.errors, isEmpty);
    expect(preview.rows, isNotEmpty);
  });
  test('empty and damaged workbook report application errors', () {
    expect(() => decodeSpreadsheetBytes(Uint8List(0)),
        throwsA(isA<AppException>()));
    expect(
        () => decodeSpreadsheetBytes(Uint8List.fromList(
            [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1])),
        throwsA(isA<AppException>()));
  });
}
