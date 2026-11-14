import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'package:teacher_time_manager/core/result/app_exception.dart';

/// 桌面端优先 `bytes`，否则按路径读盘（Win/Mac 相同）。
Future<Uint8List> readPlatformFileBytes(PlatformFile file) async {
  if (file.bytes != null && file.bytes!.isNotEmpty) {
    return file.bytes!;
  }
  final path = file.path;
  if (path == null || path.trim().isEmpty) {
    throw const AppException('无法读取文件内容');
  }
  return File(path).readAsBytes();
}
