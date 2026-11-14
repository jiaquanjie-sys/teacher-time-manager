import 'dart:async';
import 'dart:io';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

/// User-facing errors never include raw SQL, paths, tokens or exception stacks.
String userErrorMessage(Object error) {
  String message='操作未能完成，请重试；若持续出现，请联系支持并提供错误代码。';
  String code='APP_UNKNOWN';
  String chinese(String text,String fallback) => RegExp(r'[\u4e00-\u9fff]').hasMatch(text) &&
      !RegExp(r'SqliteException|Causing statement|INSERT\s|SELECT\s|UPDATE\s|DELETE\s|[A-Za-z]:\\|(?:token|api[_-]?key)\s*[=:]',caseSensitive:false).hasMatch(text)
      ? text.replaceFirst(RegExp(r'^(?:Exception|Error|Bad state):\s*'),'') : fallback;
  if(error is AppException){
    code=error.code??'APP_VALIDATION';message=chinese(error.message,'操作未能完成，请检查输入或稍后重试。');
  }else if(error is SqliteException){
    code='DB_${error.extendedResultCode}';
    message=switch(error.resultCode){
      8=>'数据库当前无法写入，请检查账号与同步状态；若持续出现，请检查数据目录权限。',
      5||6=>'资料正在被其他操作使用，请稍后重试。',
      10=>'读取或保存资料失败，请检查磁盘和数据目录权限。',
      11||26=>'资料文件无法正常读取，请保留原文件并联系支持恢复。',
      13=>'磁盘空间不足，请清理空间后重试。',
      14=>'无法打开资料文件，请检查数据目录是否可访问。',
      19=>'资料不符合保存条件，请检查输入或处理同步冲突。',
      _=>'资料操作失败，请重试；若持续出现，请联系支持。',
    };
  }else if(error is CloudFailure){
    code=error.status==0?'CLOUD_NETWORK':'CLOUD_${error.status}';
    message=chinese(error.message,'暂时无法连接云端服务，请检查网络后重试。');
  }else if(error is SocketException||error is HttpException||error is HandshakeException){
    code='NETWORK_CONNECTION';message='网络连接失败，请检查网络后重试。';
  }else if(error is TimeoutException){
    code='NETWORK_TIMEOUT';message='请求超时，请稍后重试。';
  }else if(error is FileSystemException){
    code='FILE_${error.osError?.errorCode??'ACCESS'}';message='无法访问或保存文件，请检查目录权限和磁盘空间。';
  }else if(error is FormatException){
    code='DATA_FORMAT';message=chinese(error.message.toString(),'资料格式不正确，请检查后重试。');
  }else if(error is StateError){
    code='APP_STATE';message=chinese(error.message,'当前状态暂时无法执行此操作，请稍后重试。');
  }else{
    final text=error.toString();
    if(text.length<500&&!RegExp(r'https?://|[A-Za-z]:\\|token|api[_-]?key',caseSensitive:false).hasMatch(text)) {
      message=chinese(text,message);
    }
  }
  return '$message（错误代码：$code）';
}
