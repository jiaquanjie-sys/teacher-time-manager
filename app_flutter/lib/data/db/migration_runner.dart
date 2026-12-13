import 'package:sqlite3/sqlite3.dart';

import 'package:teacher_time_manager/core/result/app_exception.dart';
import 'package:teacher_time_manager/data/db/migration_source.dart';

class MigrationReport {
  const MigrationReport({
    required this.appliedVersions,
    required this.skippedVersions,
  });

  final List<int> appliedVersions;
  final List<int> skippedVersions;
}

class MigrationRunner {
  const MigrationRunner();

  MigrationReport run(Database db, List<MigrationScript> scripts) {
    db.execute(
      'CREATE TABLE IF NOT EXISTS schema_version (version INTEGER PRIMARY KEY);',
    );
    final applied = _readAppliedVersions(db);
    final newlyApplied = <int>[];
    final skipped = <int>[];

    for (final script in scripts) {
      if (applied.contains(script.version)) {
        skipped.add(script.version);
        continue;
      }
      _applyScript(db, script);
      newlyApplied.add(script.version);
    }

    return MigrationReport(
      appliedVersions: newlyApplied,
      skippedVersions: skipped,
    );
  }

  Set<int> _readAppliedVersions(Database db) {
    final rows = db.select('SELECT version FROM schema_version');
    return {for (final row in rows) row['version'] as int};
  }

  void _applyScript(Database db, MigrationScript script) {
    // Rebuilding a table that other tables reference must turn foreign keys
    // off before the transaction. SQLite ignores that pragma inside BEGIN.
    final rebuild = script.sql.contains('ttm-rebuild-table');
    if (rebuild) db.execute('PRAGMA foreign_keys = OFF');
    db.execute('BEGIN IMMEDIATE');
    try {
      for (final statement in _splitStatements(script.sql)) {
        try {
          db.execute(statement);
        } on SqliteException catch (error) {
          // Only skip the individual ALTER, never the rest of the migration.
          if (!error.message.contains('duplicate column name') ||
              !_isExistingColumn(db, statement)) {
            rethrow;
          }
        }
      }
      _recordVersion(db, script.version);
      db.execute('COMMIT');
    } on SqliteException catch (error) {
      _rollbackQuietly(db);
      throw AppException(
        'Failed to apply ${script.relativePath}: ${error.message}',
        cause: error,
      );
    } finally {
      if (rebuild) db.execute('PRAGMA foreign_keys = ON');
    }
  }

  bool _isExistingColumn(Database db, String statement) {
    final sql = statement.replaceAll(RegExp(r'--[^\n]*'), '').trim();
    final match = RegExp(
      r'^ALTER\s+TABLE\s+(\w+)\s+ADD\s+COLUMN\s+(\w+)\b',
      caseSensitive: false,
    ).firstMatch(sql);
    if (match == null) return false;
    return db
        .select('PRAGMA table_info("${match[1]}")')
        .any((row) => row['name'] == match[2]);
  }

  void _recordVersion(Database db, int version) {
    db.execute(
      'INSERT OR IGNORE INTO schema_version (version) VALUES (?)',
      [version],
    );
  }

  void _rollbackQuietly(Database db) {
    try {
      db.execute('ROLLBACK');
    } on SqliteException {
      // Connection may already be idle after a failed COMMIT/ROLLBACK.
    }
  }
}

Iterable<String> _splitStatements(String sql) {
  final statements = <String>[];
  var pending = '';
  for (final chunk in sql.split(';')) {
    pending = pending.isEmpty ? chunk : '$pending;$chunk';
    final statement = pending.trim();
    if (statement.isEmpty) {
      pending = '';
      continue;
    }
    // A trigger body carries its own semicolons; it ends at `; END`.
    if (_createsTrigger(statement) &&
        !RegExp(r';\s*END$', caseSensitive: false).hasMatch(statement)) {
      continue;
    }
    statements.add(statement);
    pending = '';
  }
  if (pending.trim().isNotEmpty) statements.add(pending.trim());
  return statements;
}

bool _createsTrigger(String statement) => RegExp(
      r'^CREATE\s+(TEMP\s+|TEMPORARY\s+)?TRIGGER\b',
      caseSensitive: false,
    ).hasMatch(statement.replaceAll(RegExp(r'--[^\n]*'), '').trim());
