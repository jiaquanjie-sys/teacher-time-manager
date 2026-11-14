import 'dart:io';

import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'package:teacher_time_manager/data/repositories/user_settings_repository.dart';
import 'package:teacher_time_manager/domain/models/appearance.dart';
import 'package:teacher_time_manager/domain/models/user_preferences.dart';

class AppearanceController extends ChangeNotifier {
  AppearanceController({
    required this.repo,
    required this.dataDir,
  }) {
    _applyFromPrefs();
  }

  final UserSettingsRepository repo;
  final String dataDir;

  String styleId = appearanceStyleDefault;
  AppearanceSkin skin = AppearanceSkin.empty;
  Size pageSize = const Size(960, 640);

  ResolvedAppearance get resolved => resolveAppearance(
        styleId: styleId,
        skin: skin,
        dataDir: dataDir,
      );

  void rememberPageSize(Size size) {
    if (size.width < 32 || size.height < 32) return;
    if ((pageSize.width - size.width).abs() < 0.5 &&
        (pageSize.height - size.height).abs() < 0.5) {
      return;
    }
    pageSize = size;
  }

  void reload() {
    _applyFromPrefs();
    notifyListeners();
  }

  void _applyFromPrefs() {
    final prefs = repo.getPreferences();
    styleId = appearanceStyleIds.contains(prefs.appearanceStyle)
        ? prefs.appearanceStyle
        : appearanceStyleDefault;
    skin = AppearanceSkin.fromJsonString(prefs.appearanceSkinJson);
  }

  void setStyle(String id) {
    styleId = appearanceStyleIds.contains(id) ? id : appearanceStyleDefault;
    _persist();
  }

  void setSkin(AppearanceSkin next) {
    skin = next;
    _persist();
  }

  void reset() {
    styleId = appearanceStyleDefault;
    skin = AppearanceSkin.empty;
    _persist();
  }

  Future<void> useManagedWallpaper(CloudClient client, String id) async {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) throw StateError('壁纸标识无效');
    final image = await client.request('GET', '/v1/wallpapers/$id');
    final bytes = base64Decode(image['data'] as String);
    if (sha256.convert(bytes).toString() != id) throw StateError('壁纸校验失败');
    final extension = image['mime'] == 'image/png' ? 'png' : 'jpg';
    final relative = 'wallpapers/$id.$extension';
    final file = File(p.join(dataDir, relative));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    setSkin(skin.copyWith(
        wallpaperImage: relative,
        coverAgenda: true,
        coverBlank: true,
        coverBlocks: true));
  }

  Future<void> restoreManagedWallpaper(CloudClient client) async {
    final relative = skin.wallpaperImage;
    if (relative == null) return;
    final match =
        RegExp(r'^wallpapers/([a-f0-9]{64})\.(png|jpg)$').firstMatch(relative);
    if (match == null) {
      skin = skin.copyWith(clearWallpaper: true);
      notifyListeners();
      return;
    }
    if (File(p.join(dataDir, relative)).existsSync()) return;
    try {
      final image =
          await client.request('GET', '/v1/wallpapers/${match.group(1)}');
      final bytes = base64Decode(image['data'] as String);
      if (sha256.convert(bytes).toString() != match.group(1)) return;
      final file = File(p.join(dataDir, relative));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      notifyListeners();
    } catch (_) {/* An unavailable wallpaper never blocks the workspace. */}
  }

  void clearWallpaper() {
    setSkin(skin.copyWith(clearWallpaper: true));
  }

  void _persist() {
    repo.updatePreferences(
      UpdatePreferencesInput(
        appearanceStyle: styleId,
        appearanceSkinJson: skin.toJsonString(),
      ),
    );
    notifyListeners();
  }
}
