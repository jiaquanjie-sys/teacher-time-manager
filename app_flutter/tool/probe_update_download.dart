import 'dart:io';
import 'package:path/path.dart' as p;
import '../lib/data/remote/cloud_client.dart';
import '../lib/domain/services/app_update.dart';

Future<void> main() async {
  final base = Uri.parse('https://api.teacherdesk.top');
  final response =
      await CloudClient(base.toString()).request('GET', '/v1/updates/latest');
  final release = UpdateManifest.verify(
      Map<String, dynamic>.from(response['release'] as Map));
  final files = release.files.where((f) => (f['size'] as int) > 0).toList()
    ..sort((a, b) => (a['size'] as int).compareTo(b['size'] as int));
  final selected = files.first['path'];
  final root = Directory('../packaging/diagnostics/update-download-probe')
    ..createSync(recursive: true);
  final installed = Directory(p.join(root.path, 'installed'))..createSync();
  final stage = Directory(p.join(root.path, 'stage'))..createSync();
  final actual = p.join(
      Platform.environment['LOCALAPPDATA']!, 'Programs', 'TeacherTimeManager');
  for (final f in release.files) {
    if (f['path'] == selected) continue;
    final target = File(p.join(installed.path, f['path'] as String));
    target.parent.createSync(recursive: true);
    await File(p.join(actual, f['path'] as String)).copy(target.path);
  }
  await prepareUpdate(release, base, installed, stage, (_, __, ___) {});
  print(
      'Verified production download and SHA256: $selected; release ${release.version}');
}
