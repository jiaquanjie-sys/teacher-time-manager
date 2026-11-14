import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/core/paths/app_paths.dart';

class AccountPaths implements AppPaths {
  AccountPaths(this.root);
  final Directory root;
  @override
  Future<Directory> dataDir() async => root;
  @override
  Future<File> dbFile() async => File(p.join(root.path, 'data.db'));
  @override
  Future<Directory> logDir() async => Directory(p.join(root.path, 'logs'));
  @override
  Future<File> logFile() async => File(p.join(root.path, 'logs', 'app.log'));
  @override
  Future<File> licenseStoreFile() async =>
      File(p.join(root.path, 'license-store.json'));
  @override
  Future<File> curriculumStateFile() async =>
      File(p.join(root.path, 'lesson-feedback-curriculum.json'));
}
