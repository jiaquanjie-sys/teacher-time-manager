import 'package:flutter/material.dart';
import 'dart:io';
import 'package:teacher_time_manager/app/theme.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:teacher_time_manager/domain/models/appearance.dart';

void main() {
  test('legacy and Material cards share opacity without a dark shadow', () {
    final preset=presetForStyle('blue');
    for(final opacity in [0.0,.14,.65,1.0]){
      final look=ResolvedAppearance(styleId:'blue',preset:preset,
        skin:AppearanceSkin(coverBlocks:true,blockOpacity:opacity),
        scaffoldColor:preset.scaffold,agendaColor:preset.agenda,
        cardColor:preset.card.withValues(alpha:opacity),wallpaper:File('wallpaper.png'));
      final theme=buildAppTheme(look);
      expect(theme.cardColor.a,closeTo(opacity,.005));
      expect(theme.cardTheme.color,theme.cardColor);
      expect(theme.cardTheme.elevation,0);
      expect(skinBlockFill(const Color(0xFFF8FAFC),look).a,closeTo(opacity,.005));
    }
  });
  test('skin json roundtrip keeps wallpaper, coverage and opacity', () {
    const skin = AppearanceSkin(
      wallpaperImage: 'skins/wallpaper.png',
      wallpaperOpacity: 0.35,
      coverAgenda: true,
      coverBlank: true,
      agendaColor: '#FFF8F0',
      agendaOpacity: 0.3,
      blankOpacity: 0.6,
    );
    final parsed = AppearanceSkin.fromJsonString(skin.toJsonString());
    expect(parsed.wallpaperOpacity, 0.35);
    expect(parsed.copyWith(coverBlank: false).wallpaperOpacity, 0.35);
    expect(parsed.coverAgenda, isTrue);
    expect(parsed.coverBlank, isTrue);
    expect(parsed.coverBlocks, isFalse);
    expect(parsed.agendaColor, '#FFF8F0');
    expect(parsed.wallpaperImage, 'skins/wallpaper.png');
    expect(parsed.agendaOpacity, 0.3);
    expect(parsed.blankOpacity, 0.6);
  });

  test('old per-slot image json migrates to one wallpaper', () {
    final parsed = AppearanceSkin.fromJsonString(
      '{"coverBlank":true,"blankImage":"skins/blank.png"}',
    );
    expect(parsed.wallpaperImage, 'skins/blank.png');
    expect(parsed.wallpaperOpacity, 1.0);
    expect(parsed.coverBlank, isTrue);
  });

  test('resolveAppearance uses preset until skin coverage is on', () {
    final withoutCover = resolveAppearance(
      styleId: appearanceStyleWarm,
      skin: const AppearanceSkin(blankColor: '#112233'),
      dataDir: '',
    );
    expect(withoutCover.scaffoldColor, appearancePresets[appearanceStyleWarm]!.scaffold);

    final withCover = resolveAppearance(
      styleId: appearanceStyleWarm,
      skin: const AppearanceSkin(
        coverBlank: true,
        blankColor: '#112233',
        blankOpacity: 1,
      ),
      dataDir: '',
    );
    expect(withCover.scaffoldColor, const Color(0xFF112233));
    expect(withCover.agendaColor, appearancePresets[appearanceStyleWarm]!.agenda);
  });

  test('covered region stays opaque without wallpaper, veils when wallpaper exists', () {
    final noWallpaper = resolveAppearance(
      styleId: appearanceStyleDefault,
      skin: const AppearanceSkin(
        coverBlank: true,
        blankColor: '#112233',
        blankOpacity: 0.4,
      ),
      dataDir: '',
    );
    expect(noWallpaper.scaffoldColor, const Color(0xFF112233));
    expect(noWallpaper.scaffoldColor.a, 1);

    final veiled = applySkinVeil(
      base: const Color(0xFF112233),
      cover: true,
      opacity: 0.4,
      hasWallpaper: true,
    );
    expect(veiled.a, closeTo(0.4, 0.001));
  });

  test('unknown style falls back to default teal', () {
    final resolved = resolveAppearance(
      styleId: 'unknown',
      skin: AppearanceSkin.empty,
      dataDir: '',
    );
    expect(resolved.styleId, appearanceStyleDefault);
    expect(resolved.scaffoldColor, appearancePresets[appearanceStyleDefault]!.scaffold);
  });

  test('readableInkOn uses dark ink on light or veiled wallpaper cards', () {
    expect(readableInkOn(const Color(0xFFFFFFFF)), const Color(0xFF1E293B));
    expect(
      readableInkOn(const Color(0xFFFFFFFF).withValues(alpha: 0.3)),
      const Color(0xFF1E293B),
    );
    expect(readableInkOn(const Color(0xFF1E293B)), const Color(0xFFF8FAFC));
  });
}
