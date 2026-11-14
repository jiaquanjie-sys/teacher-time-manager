import 'dart:io';
import 'package:teacher_time_manager/data/files/spreadsheet_matrix.dart';
import 'package:teacher_time_manager/domain/services/schedule_excel_parser.dart';

void main(List<String> args) {
  final workbook = decodeSpreadsheetBytes(File(args.single).readAsBytesSync());
  final preview = parseScheduleMatrix(workbook.matrix, workbook.sheetName);
  print('matrix=${workbook.matrix.length} rows=${preview.rows.length} '
      'warnings=${preview.warnings.length} errors=${preview.errors}');
  for (final row in workbook.matrix.take(4)) {
    print(row.map((s) => s.length > 160 ? s.substring(0, 160) : s).toList());
  }
  print('courses=${preview.rows.map((r) => r.courseName).toSet()}');
}
