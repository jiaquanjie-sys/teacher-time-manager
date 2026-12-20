import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:teacher_time_manager/domain/salary_framework/salary_ledger_core.dart';

/// Persistent pending-estimate cache. Isolated by account directory and identity.
class EstimateFileCache {
  EstimateFileCache(this.directory);
  final Directory directory;
  static EstimateFileCache? current;
  static const formatVersion = 1;
  static const maxFiles = 64;

  static void bind(String dataDir, {String generation = ''}) {
    current = EstimateFileCache(Directory(generation.isEmpty
        ? p.join(dataDir, 'salary-estimate-cache')
        : p.join(dataDir, 'salary-estimate-cache', generation)));
  }

  File _file(String identity) {
    final safe = sha256.convert(utf8.encode(identity)).toString();
    return File(p.join(directory.path, '$safe.json'));
  }

  Map<String, int>? read(String identity) {
    try {
      final file = _file(identity);
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return null;
      if (decoded['identity'] != identity) return null;
      if (decoded['format'] != formatVersion) return null;
      if (decoded['engine'] != salaryCoreVersion) return null;
      if (decoded['complete'] != true) return null;
      final amounts = decoded['amounts'];
      if (amounts is! Map) return null;
      file.setLastModifiedSync(DateTime.now());
      return {
        for (final entry in amounts.entries)
          entry.key.toString(): (entry.value as num).toInt(),
      };
    } catch (_) {
      return null;
    }
  }

  void write(String identity, Map<String, int> amounts) {
    try {
      directory.createSync(recursive: true);
      final file = _file(identity);
      final temp = File('${file.path}.tmp');
      temp.writeAsStringSync(
        jsonEncode({
          'identity': identity,
          'format': formatVersion,
          'engine': salaryCoreVersion,
          'complete': true,
          'amounts': amounts,
          'writtenAt': DateTime.now().toUtc().toIso8601String(),
        }),
        flush: true,
      );
      if (file.existsSync()) file.deleteSync();
      temp.renameSync(file.path);
      _trim();
    } catch (_) {}
  }

  void invalidateAll() {
    try {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    } catch (_) {}
  }

  void _trim() {
    final files = directory
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    while (files.length > maxFiles) {
      files.removeAt(0).deleteSync();
    }
  }
}
