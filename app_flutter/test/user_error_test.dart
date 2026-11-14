import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/core/result/user_error.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

void main(){
  test('SQLite read-only errors show Chinese and a code without SQL',(){
    final db=sqlite3.openInMemory();
    try{
      db.execute('CREATE TABLE secret_table(id TEXT); PRAGMA query_only=ON');
      try{db.execute("INSERT INTO secret_table VALUES('private-value')");fail('expected error');}
      on SqliteException catch(e){
        final text=userErrorMessage(e);
        expect(text,contains('数据库当前无法写入'));
        expect(text,contains('错误代码：DB_8'));
        expect(text,isNot(contains('secret_table')));
        expect(text,isNot(contains('private-value')));
      }
    }finally{db.dispose();}
  });
  test('business codes and Chinese messages are preserved',(){
    expect(userErrorMessage(const AppException('当前资料只读',code:'READ_ONLY')),
      '当前资料只读（错误代码：READ_ONLY）');
    expect(userErrorMessage(CloudFailure('请重新登录',401)),contains('CLOUD_401'));
    expect(userErrorMessage(const FormatException('请输入有效日期')),contains('请输入有效日期'));
  });
  test('network, timeout, file and unknown exceptions have safe messages',(){
    expect(userErrorMessage(const SocketException('raw socket')),contains('NETWORK_CONNECTION'));
    expect(userErrorMessage(TimeoutException('raw timeout')),contains('NETWORK_TIMEOUT'));
    final file=userErrorMessage(const FileSystemException('access denied',r'C:\private\account.db'));
    expect(file,contains('错误代码：FILE_ACCESS'));expect(file,isNot(contains('private')));
    expect(userErrorMessage(StateError('raw internal state')),isNot(contains('raw internal')));
    expect(userErrorMessage(Exception('内部失败 token=private-secret')),isNot(contains('private-secret')));
  });
}
