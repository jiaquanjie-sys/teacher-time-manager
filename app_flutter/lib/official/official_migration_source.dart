import 'package:flutter/services.dart';
import '../data/db/migration_source.dart';

/// Adds official seed data at its original version, without replaying applied migrations.
class OfficialMigrationSource implements MigrationSource {
  OfficialMigrationSource(this.source, this.bundle);
  final MigrationSource source;
  final AssetBundle bundle;
  @override
  Future<List<MigrationScript>> loadAll() async {
    final scripts = await source.loadAll();
    final result = <MigrationScript>[];
    for (final script in scripts) {
      var sql = script.sql;
      if (const {27, 28, 44, 48}.contains(script.version)) {
        final number = script.version.toString().padLeft(3, '0');
        final seed =
            await bundle.loadString('assets/official_migration_seeds/$number.sql');
        if (!_alreadyHasOfficialSeed(script.version, sql)) {
          sql += '\n$seed';
        }
      }
      result.add(MigrationScript(
          relativePath: script.relativePath,
          version: script.version,
          sql: sql));
    }
    return result;
  }
}

bool _alreadyHasOfficialSeed(int version, String sql) {
  switch (version) {
    case 27:
      return sql.contains('tpl-builtin-regular');
    case 28:
      return sql.contains('vocab-p6');
    case 44:
      return sql.contains('inst-ruixue');
    case 48:
      return sql.contains("VALUES('inst-default','文小星'");
    default:
      return false;
  }
}
