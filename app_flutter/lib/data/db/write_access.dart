import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';

const readOnlyDataMessage = '当前资料为只读，无法保存或修改。请等待账号与同步校验完成；若仍受限制，请检查会员或处理同步冲突。资料仍可查看和导出。';

void assertDatabaseWritable(Database db) {
  if (db.select('PRAGMA query_only').first['query_only'] == 1) {
    throw const AppException(readOnlyDataMessage, code: 'READ_ONLY');
  }
}
