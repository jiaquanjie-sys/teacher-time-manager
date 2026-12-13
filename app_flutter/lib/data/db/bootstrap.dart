import 'dart:io';
import 'package:teacher_time_manager/core/result/user_error.dart';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'package:teacher_time_manager/core/clock/app_clock.dart';
import 'package:teacher_time_manager/core/paths/app_paths.dart';
import 'package:teacher_time_manager/core/result/result.dart';
import 'package:teacher_time_manager/data/db/database_opener.dart';
import 'package:teacher_time_manager/data/db/migration_runner.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';
import 'package:teacher_time_manager/data/repositories/semester_health_repository.dart';
import 'package:teacher_time_manager/domain/services/local_snapshot_replace.dart';

class BootstrapSuccess {
  const BootstrapSuccess({
    required this.dataDir,
    required this.dbPath,
    required this.database,
    required this.appliedCount,
    required this.schemaVersionCount,
    required this.licenseStorePath,
    required this.curriculumStatePath,
    this.backupPath,
    this.activeSemesterName,
  });

  final String dataDir;
  final String dbPath;
  final Database database;
  final int appliedCount;
  final int schemaVersionCount;
  final String licenseStorePath;
  final String curriculumStatePath;
  final String? backupPath;
  final String? activeSemesterName;
}

class BootstrapFailure {
  const BootstrapFailure({
    required this.message,
    this.dataDir,
    this.dbPath,
    this.backupPath,
  });

  final String message;
  final String? dataDir;
  final String? dbPath;
  final String? backupPath;

  @override
  String toString() =>
      'BootstrapFailure($message, dataDir: $dataDir, dbPath: $dbPath, backup: $backupPath)';
}

class DatabaseBootstrap {
  DatabaseBootstrap({
    required this.paths,
    required this.migrationSource,
    this.clock = const SystemAppClock(),
    this.runner = const MigrationRunner(),
  });

  final AppPaths paths;
  final MigrationSource migrationSource;
  final AppClock clock;
  final MigrationRunner runner;

  Future<Result<BootstrapSuccess>> run() async {
    String? dataDirPath;
    String? dbPath;
    String? backupPath;
    Database? database;

    try {
      final dataDir = await paths.dataDir();
      final dbFile = await paths.dbFile();
      final logDir = await paths.logDir();
      dataDirPath = dataDir.path;
      dbPath = dbFile.path;

      await dataDir.create(recursive: true);
      await logDir.create(recursive: true);
      await LocalSnapshotReplace.commitIfStaged(dataDir);

      final scripts = await migrationSource.loadAll();
      if (await dbFile.exists()) {
        final pending = await _hasPending(dbFile, scripts);
        if (pending) {
          backupPath = await _backupExistingDb(dbFile);
        }
      }

      database = openSqliteDatabase(dbFile.path);
      final report = runner.run(database, scripts);
      final health = SemesterHealthRepository(database).probe();
      await _appendLog(
        await paths.logFile(),
        'bootstrap ok db=$dbPath applied=${report.appliedVersions.length} '
        'semester=${health.activeName ?? "(none)"}',
      );

      return Ok(
        BootstrapSuccess(
          dataDir: dataDir.path,
          dbPath: dbFile.path,
          database: database,
          appliedCount: report.appliedVersions.length,
          schemaVersionCount: report.appliedVersions.length + report.skippedVersions.length,
          licenseStorePath: (await paths.licenseStoreFile()).path,
          curriculumStatePath: (await paths.curriculumStateFile()).path,
          backupPath: backupPath,
          activeSemesterName: health.activeName,
        ),
      );
    } catch (error) {
      database?.dispose();
      final message = userErrorMessage(error);
      return Err(
        BootstrapFailure(
          message: message,
          dataDir: dataDirPath,
          dbPath: dbPath,
          backupPath: backupPath,
        ),
      );
    }
  }

  Future<bool> _hasPending(File dbFile, List<MigrationScript> scripts) async {
    Database? probe;
    try {
      probe = openSqliteDatabase(dbFile.path);
      probe.execute(
        'CREATE TABLE IF NOT EXISTS schema_version (version INTEGER PRIMARY KEY);',
      );
      final rows = probe.select('SELECT version FROM schema_version');
      final applied = {for (final row in rows) row['version'] as int};
      return scripts.any((script) => !applied.contains(script.version));
    } on SqliteException {
      return true;
    } finally {
      probe?.dispose();
    }
  }

  Future<String> _backupExistingDb(File dbFile) async {
    final backup = File(
      p.join(dbFile.parent.path, backupFileName(dbFile.path, clock.now())),
    );
    await dbFile.copy(backup.path);
    return backup.path;
  }

  Future<void> _appendLog(File logFile, String line) async {
    await logFile.parent.create(recursive: true);
    await logFile.writeAsString(
      '${clock.now().toIso8601String()} $line\n',
      mode: FileMode.append,
    );
  }
}

MigrationSource createDefaultMigrationSource({AssetBundle? bundle}) {
  return CompositeMigrationSource(
    assetSource: AssetMigrationSource(bundle ?? rootBundle),
    repoRoot: findRepoRoot(),
  );
}

String backupFileName(String dbPath, DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp =
      '${time.year}${two(time.month)}${two(time.day)}-'
      '${two(time.hour)}${two(time.minute)}${two(time.second)}';
  return '${p.basename(dbPath)}.bak-$stamp';
}
