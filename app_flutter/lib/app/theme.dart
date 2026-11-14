import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/models/appearance.dart';

ThemeData buildAppTheme([ResolvedAppearance? appearance]) {
  final resolved = appearance ??
      resolveAppearance(
        styleId: appearanceStyleDefault,
        skin: AppearanceSkin.empty,
        dataDir: '',
      );
  final scheme = ColorScheme.fromSeed(
    seedColor: resolved.preset.seed,
    brightness: resolved.preset.brightness,
  );
  final ink = readableInkOn(resolved.cardColor);
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    brightness: resolved.preset.brightness,
    fontFamilyFallback: const [
      'Microsoft YaHei',
      'PingFang SC',
      'Noto Sans SC',
    ],
    scaffoldBackgroundColor:
        resolved.hasWallpaper ? Colors.transparent : resolved.scaffoldColor,
    cardColor: resolved.cardColor,
    cardTheme: CardThemeData(
      color: resolved.cardColor,
      surfaceTintColor: Colors.transparent,
      elevation: resolved.hasWallpaper && resolved.skin.coverBlocks ? 0 : null,
      shadowColor: resolved.hasWallpaper && resolved.skin.coverBlocks
          ? Colors.transparent
          : null,
    ),
    canvasColor: resolved.hasWallpaper
        ? resolved.preset.scaffold
        : resolved.scaffoldColor,
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: Color.alphaBlend(
          resolved.preset.seed.withValues(alpha: .05), resolved.cardColor),
      selectedIconTheme: const IconThemeData(color: Color(0xFFE8F4F0)),
      unselectedIconTheme:
          IconThemeData(color: Colors.white.withValues(alpha: 0.55)),
      selectedLabelTextStyle: const TextStyle(
        color: Color(0xFFE8F4F0),
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: TextStyle(
        color: Colors.white.withValues(alpha: 0.7),
      ),
      indicatorColor: resolved.preset.seed.withValues(alpha: 0.45),
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
    primaryTextTheme:
        base.primaryTextTheme.apply(bodyColor: ink, displayColor: ink),
    chipTheme: ChipThemeData(
      labelStyle:
          TextStyle(fontSize: 13, color: ink, fontWeight: FontWeight.w600),
      secondaryLabelStyle: TextStyle(fontSize: 13, color: ink),
      backgroundColor: scheme.surfaceContainerHighest,
      selectedColor: scheme.secondaryContainer,
      disabledColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      side: BorderSide(color: scheme.outlineVariant),
      shape: const StadiumBorder(),
    ),
  );
}
