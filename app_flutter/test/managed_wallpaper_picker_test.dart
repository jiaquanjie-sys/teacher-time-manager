import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:teacher_time_manager/modules/settings/ui/managed_wallpaper_picker.dart';

class ThumbnailClient extends CloudClient {
  ThumbnailClient() : super('http://127.0.0.1');
  final paths = <String>[];
  @override
  Future<Map<String, dynamic>> request(String method, String path,
      [Map<String, dynamic>? payload]) async {
    paths.add(path);
    return {
      'data': base64Encode(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII='))
    };
  }
}

void main() {
  testWidgets(
      'browsing and preview only fetch thumbnails; applying is explicit',
      (tester) async {
    final client = ThumbnailClient();
    var applied = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ManagedWallpaperCard(
      client: client,
      id: 'test',
      name: '测试壁纸',
      onApply: () async {
        applied++;
      },
    ))));
    await tester.pumpAndSettle();
    expect(client.paths, ['/v1/wallpapers/test/thumbnail']);
    expect(applied, 0);
    await tester.tap(find.byType(Image));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(client.paths.length, 1);
    expect(applied, 0);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('应用壁纸')));
    await tester.pumpAndSettle();
    expect(applied, 1);
  });
}
