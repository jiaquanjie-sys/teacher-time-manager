import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

class MigrationScript {
  const MigrationScript({
    required this.relativePath,
    required this.version,
    required this.sql,
  });

  final String relativePath;
  final int version;
  final String sql;
}

abstract class MigrationSource {
  Future<List<MigrationScript>> loadAll();
}

int parseMigrationVersion(String filePath) {
  final fileName = p.basename(filePath);
  final versionPart = fileName.split('_').first;
  final version = int.tryParse(versionPart);
  if (version == null) {
    throw FormatException('Invalid migration version in $fileName');
  }
  return version;
}

class FilesystemMigrationSource implements MigrationSource {
  FilesystemMigrationSource(this.projectRoot);

  final Directory projectRoot;

  @override
  Future<List<MigrationScript>> loadAll() async {
    final manifestFile = File(
      p.join(projectRoot.path, 'migrations', 'manifest.json'),
    );
    final raw = await manifestFile.readAsString();
    final paths = _readManifestPaths(raw);
    final scripts = <MigrationScript>[];
    for (final relativePath in paths) {
      final file = File(
        p.joinAll([projectRoot.path, ...p.posix.split(relativePath)]),
      );
      scripts.add(
        MigrationScript(
          relativePath: relativePath,
          version: parseMigrationVersion(relativePath),
          sql: await file.readAsString(),
        ),
      );
    }
    return scripts;
  }
}

class AssetMigrationSource implements MigrationSource {
  AssetMigrationSource(
    this.bundle, {
    this.assetPrefix = 'assets/project_root',
  });

  final AssetBundle bundle;
  final String assetPrefix;

  @override
  Future<List<MigrationScript>> loadAll() async {
    final manifestKey = '$assetPrefix/migrations/manifest.json';
    final raw = await bundle.loadString(manifestKey);
    final paths = _readManifestPaths(raw);
    final scripts = <MigrationScript>[];
    for (final relativePath in paths) {
      final key = '$assetPrefix/$relativePath';
      scripts.add(
        MigrationScript(
          relativePath: relativePath,
          version: parseMigrationVersion(relativePath),
          sql: await bundle.loadString(key),
        ),
      );
    }
    return scripts;
  }
}

/// Debug: prefer monorepo files; release: Flutter assets.
class CompositeMigrationSource implements MigrationSource {
  CompositeMigrationSource({
    required this.assetSource,
    this.repoRoot,
    this.preferFilesystem = kDebugMode,
  });

  final MigrationSource assetSource;
  final Directory? repoRoot;
  final bool preferFilesystem;

  @override
  Future<List<MigrationScript>> loadAll() async {
    if (preferFilesystem && repoRoot != null) {
      final manifest = File(
        p.join(repoRoot!.path, 'migrations', 'manifest.json'),
      );
      if (await manifest.exists()) {
        return FilesystemMigrationSource(repoRoot!).loadAll();
      }
    }
    return assetSource.loadAll();
  }
}

Directory? findRepoRoot({Directory? from}) {
  var dir = from ?? Directory.current;
  for (var i = 0; i < 8; i++) {
    final manifest = File(p.join(dir.path, 'migrations', 'manifest.json'));
    if (manifest.existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return null;
}

List<String> _readManifestPaths(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Invalid manifest.json');
  }
  final list = decoded['migrations'];
  if (list is! List) {
    throw const FormatException('manifest.json missing migrations');
  }
  return list.map((item) => item.toString()).toList();
}
