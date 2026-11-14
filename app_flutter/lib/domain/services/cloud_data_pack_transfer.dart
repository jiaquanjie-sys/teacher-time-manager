import 'dart:convert';
import 'dart:io';
import 'package:sqlite3/sqlite3.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/domain/models/data_pack.dart';
import 'package:teacher_time_manager/domain/services/data_pack_service.dart';
import 'package:teacher_time_manager/domain/services/sync_schema_view.dart';

class CloudPackImport {
  const CloudPackImport(this.remote, this.result);
  final Map<String, dynamic> remote;
  final DataPackImportResult result;
}

/// Builds and validates an import off to the side. The caller restores its cache
/// only after the server has accepted the optimistic snapshot write.
class CloudDataPackTransfer {
  const CloudDataPackTransfer(this.current, this.client, {this.server});
  final DataPackService current;
  final CloudClient client;
  /// Uploads carry only what this server accepts.
  final SyncSchemaView? server;

  Future<CloudPackImport> importFromPath(String path,
      {required int revision, String mode = 'replace',bool prepareOnly=false}) async {
    final temporary =
        await Directory.systemTemp.createTemp('ttm-cloud-import-');
    Database? candidate;
    try {
      final databasePath = '${temporary.path}/data.db';
      current.db.execute('VACUUM INTO ?', [databasePath]);
      candidate = sqlite3.open(databasePath);
      if(candidate.select("SELECT 1 FROM sqlite_master WHERE name='sync_meta'").isNotEmpty) {
        candidate.execute('UPDATE sync_meta SET capture=0 WHERE id=1');
      }
      if (current.dataDir != null) {
        final curriculum =
            File('${current.dataDir}/lesson-feedback-curriculum.json');
        if (curriculum.existsSync())
          curriculum
              .copySync('${temporary.path}/lesson-feedback-curriculum.json');
      }
      final service = DataPackService(candidate, dataDir: temporary.path);
      final result = service.importFromPath(path, mode: mode);
      final output = File('${temporary.path}/cloud.json');
      service.exportToPath(
          output.path,
          const DataPackExportOptions(
              includeNotifications: true, includeSkinFiles: false));
      final pack =
          jsonDecode(output.readAsStringSync()) as Map<String, dynamic>;
      if (result.cleanup.values
          .any((value) => value is Map && value.isNotEmpty))
        pack['cleanup'] = result.cleanup;
      if(prepareOnly) return CloudPackImport({'revision':revision,'pack':pack},result);
      final response = await client
          .request('PUT', '/v1/snapshot',
              {'revision': revision, 'pack': server?.trimPack(pack) ?? pack});
      if (response['revision'] != revision + 1) {
        throw CloudFailure('服务器返回的资料版本异常，请重新登录核对云端资料');
      }
      return CloudPackImport(
          {'revision': response['revision'], 'pack': response['pack'] ?? pack},
          result);
    } finally {
      candidate?.dispose();
      await temporary.delete(recursive: true);
    }
  }
}
