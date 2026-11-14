import 'package:excel2003/excel2003.dart';
import 'dart:typed_data';

import 'package:spreadsheet_decoder/spreadsheet_decoder.dart';

import 'package:teacher_time_manager/core/result/app_exception.dart';

class DecodedWorkbook {
  const DecodedWorkbook({required this.sheetName, required this.matrix});

  final String sheetName;
  final List<List<String>> matrix;
}

/// 将 .xls / .xlsx 转为字符串矩阵。纯 Dart，Win/Mac 同路径。
DecodedWorkbook decodeSpreadsheetBytes(Uint8List bytes) {
  if (bytes.isEmpty) {
    throw const AppException('Excel 文件为空');
  }
  try {
    const oleSignature = [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1];
    final isLegacy = bytes.length >= oleSignature.length &&
        List.generate(oleSignature.length, (i) => bytes[i] == oleSignature[i])
            .every((v) => v);
    if (isLegacy) {
      final reader = XlsReader.fromBytes(bytes)..open();
      if (reader.sheetCount == 0) {
        throw const AppException('Excel 文件中没有工作表');
      }
      final sheet = reader.sheet(0);
      return DecodedWorkbook(sheetName: reader.sheetNames.first, matrix: [
        for (var r = 0; r < sheet.lastRow; r++)
          [
            for (var c = 0; c < sheet.lastCol; c++)
              (sheet.cell(r, c)?.toString() ?? '').trim(),
          ],
      ]);
    }
    final decoder = SpreadsheetDecoder.decodeBytes(bytes);
    if (decoder.tables.isEmpty) {
      throw const AppException('Excel 文件中没有工作表');
    }
    final sheetName = decoder.tables.keys.first;
    final table = decoder.tables[sheetName];
    if (table == null) {
      throw const AppException('Excel 文件中没有工作表');
    }
    final matrix = <List<String>>[];
    for (final row in table.rows) {
      matrix.add([
        for (final cell in row) (cell?.toString() ?? '').trim(),
      ]);
    }
    return DecodedWorkbook(sheetName: sheetName, matrix: matrix);
  } catch (error) {
    if (error is AppException) rethrow;
    throw AppException('无法解析 Excel（请使用本校教师矩阵课表 .xls / .xlsx）: $error');
  }
}
