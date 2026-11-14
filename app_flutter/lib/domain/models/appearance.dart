import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/services/student_block_colors.dart';

const appearanceStyleDefault = 'default';
const appearanceStyleSlate = 'slate';
const appearanceStyleWarm = 'warm';
const appearanceStyleNight = 'night';

const appearanceStyleIds = [
  'clean',
  'blue',
  'indigo',
  'rose',
  'graphite',
  'midnight',
  appearanceStyleDefault,
  appearanceStyleSlate,
  appearanceStyleWarm,
  appearanceStyleNight,
];

const defaultSkinOpacity = 0.45;

String appearanceStyleLabel(String id) {
  return switch (id) {
    'clean' => '极简白',
    'blue' => '清爽蓝',
    'indigo' => '靛青',
    'rose' => '柔雾粉',
    'graphite' => '石墨黑',
    'midnight' => '深海蓝',
    appearanceStyleSlate => '素雅灰',
    appearanceStyleWarm => '暖纸',
    appearanceStyleNight => '夜读',
    _ => '默认青绿',
  };
}

class AppearancePreset {
  const AppearancePreset({
    required this.seed,
    required this.brightness,
    required this.scaffold,
    required this.card,
    required this.agenda,
  });

  final Color seed;
  final Brightness brightness;
  final Color scaffold;
  final Color card;
  final Color agenda;
}

const appearancePresets = {
  'clean': AppearancePreset(
      seed: Color(0xFF52525B),
      brightness: Brightness.light,
      scaffold: Color(0xFFF5F5F5),
      card: Color(0xFFFFFFFF),
      agenda: Color(0xFFFFFFFF)),
  'blue': AppearancePreset(
      seed: Color(0xFF2563EB),
      brightness: Brightness.light,
      scaffold: Color(0xFFF3F6FC),
      card: Color(0xFFFFFFFF),
      agenda: Color(0xFFF9FBFF)),
  'indigo': AppearancePreset(
      seed: Color(0xFF6366F1),
      brightness: Brightness.light,
      scaffold: Color(0xFFF5F5FB),
      card: Color(0xFFFFFFFF),
      agenda: Color(0xFFFAFAFF)),
  'rose': AppearancePreset(
      seed: Color(0xFFA65072),
      brightness: Brightness.light,
      scaffold: Color(0xFFFAF5F7),
      card: Color(0xFFFFFCFD),
      agenda: Color(0xFFFFFAFC)),
  'graphite': AppearancePreset(
      seed: Color(0xFFB4B4BC),
      brightness: Brightness.dark,
      scaffold: Color(0xFF171719),
      card: Color(0xFF242427),
      agenda: Color(0xFF202023)),
  'midnight': AppearancePreset(
      seed: Color(0xFF82ACF7),
      brightness: Brightness.dark,
      scaffold: Color(0xFF111B2D),
      card: Color(0xFF1C2A40),
      agenda: Color(0xFF19263B)),
  appearanceStyleDefault: AppearancePreset(
    seed: Color(0xFF1F6B5A),
    brightness: Brightness.light,
    scaffold: Color(0xFFF4F7F6),
    card: Color(0xFFFFFFFF),
    agenda: Color(0xFFFFFFFF),
  ),
  appearanceStyleSlate: AppearancePreset(
    seed: Color(0xFF475569),
    brightness: Brightness.light,
    scaffold: Color(0xFFF1F5F9),
    card: Color(0xFFFFFFFF),
    agenda: Color(0xFFF8FAFC),
  ),
  appearanceStyleWarm: AppearancePreset(
    seed: Color(0xFFB45309),
    brightness: Brightness.light,
    scaffold: Color(0xFFF7F1E8),
    card: Color(0xFFFFFBF5),
    agenda: Color(0xFFFFF8F0),
  ),
  appearanceStyleNight: AppearancePreset(
    seed: Color(0xFF5EEAD4),
    brightness: Brightness.dark,
    scaffold: Color(0xFF0F172A),
    card: Color(0xFF1E293B),
    agenda: Color(0xFF1E293B),
  ),
};

class AppearanceSkin {
  const AppearanceSkin({
    this.wallpaperImage,
    this.wallpaperOpacity = 1.0,
    this.coverAgenda = false,
    this.coverBlank = false,
    this.coverBlocks = false,
    this.agendaOpacity = defaultSkinOpacity,
    this.blankOpacity = defaultSkinOpacity,
    this.blockOpacity = defaultSkinOpacity,
    this.agendaColor,
    this.blankColor,
    this.blockColor,
  });

  final String? wallpaperImage;
  final double wallpaperOpacity;
  final bool coverAgenda;
  final bool coverBlank;
  final bool coverBlocks;
  final double agendaOpacity;
  final double blankOpacity;
  final double blockOpacity;
  final String? agendaColor;
  final String? blankColor;
  final String? blockColor;

  static const empty = AppearanceSkin();

  AppearanceSkin copyWith({
    String? wallpaperImage,
    double? wallpaperOpacity,
    bool? coverAgenda,
    bool? coverBlank,
    bool? coverBlocks,
    double? agendaOpacity,
    double? blankOpacity,
    double? blockOpacity,
    String? agendaColor,
    String? blankColor,
    String? blockColor,
    bool clearWallpaper = false,
    bool clearAgendaColor = false,
    bool clearBlankColor = false,
    bool clearBlockColor = false,
  }) {
    return AppearanceSkin(
      wallpaperImage:
          clearWallpaper ? null : (wallpaperImage ?? this.wallpaperImage),
      wallpaperOpacity: wallpaperOpacity ?? this.wallpaperOpacity,
      coverAgenda: coverAgenda ?? this.coverAgenda,
      coverBlank: coverBlank ?? this.coverBlank,
      coverBlocks: coverBlocks ?? this.coverBlocks,
      agendaOpacity: agendaOpacity ?? this.agendaOpacity,
      blankOpacity: blankOpacity ?? this.blankOpacity,
      blockOpacity: blockOpacity ?? this.blockOpacity,
      agendaColor: clearAgendaColor ? null : (agendaColor ?? this.agendaColor),
      blankColor: clearBlankColor ? null : (blankColor ?? this.blankColor),
      blockColor: clearBlockColor ? null : (blockColor ?? this.blockColor),
    );
  }

  Map<String, Object?> toJson() => {
        'wallpaperImage': wallpaperImage,
        'wallpaperOpacity': wallpaperOpacity,
        'coverAgenda': coverAgenda,
        'coverBlank': coverBlank,
        'coverBlocks': coverBlocks,
        'agendaOpacity': agendaOpacity,
        'blankOpacity': blankOpacity,
        'blockOpacity': blockOpacity,
        'agendaColor': agendaColor,
        'blankColor': blankColor,
        'blockColor': blockColor,
      };

  static AppearanceSkin fromJsonString(String raw) {
    if (raw.trim().isEmpty) return empty;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return empty;
      return AppearanceSkin(
        wallpaperImage: _text(json['wallpaperImage']) ??
            _text(json['blankImage']) ??
            _text(json['agendaImage']) ??
            _text(json['blockImage']),
        wallpaperOpacity: json['wallpaperOpacity'] is num
            ? (json['wallpaperOpacity'] as num).toDouble().clamp(0.0, 1.0)
            : 1.0,
        coverAgenda: json['coverAgenda'] == true,
        coverBlank: json['coverBlank'] == true,
        coverBlocks: json['coverBlocks'] == true,
        agendaOpacity: _opacity(json['agendaOpacity']),
        blankOpacity: _opacity(json['blankOpacity']),
        blockOpacity: _opacity(json['blockOpacity']),
        agendaColor: _text(json['agendaColor']),
        blankColor: _text(json['blankColor']),
        blockColor: _text(json['blockColor']),
      );
    } catch (_) {
      return empty;
    }
  }

  String toJsonString() => jsonEncode(toJson());
}

class ResolvedAppearance {
  const ResolvedAppearance({
    required this.styleId,
    required this.preset,
    required this.skin,
    required this.scaffoldColor,
    required this.cardColor,
    required this.agendaColor,
    this.wallpaper,
    this.blockTint,
  });

  final String styleId;
  final AppearancePreset preset;
  final AppearanceSkin skin;
  final Color scaffoldColor;
  final Color cardColor;
  final Color agendaColor;
  final File? wallpaper;
  final Color? blockTint;

  bool get isDark => preset.brightness == Brightness.dark;
  bool get hasWallpaper => wallpaper != null;
}

AppearancePreset presetForStyle(String styleId) {
  return appearancePresets[styleId] ??
      appearancePresets[appearanceStyleDefault]!;
}

File? resolveSkinImage(String dataDir, String? relative) {
  final path = relative?.trim() ?? '';
  if (path.isEmpty) return null;
  final file = File('$dataDir${Platform.pathSeparator}$path');
  return file.existsSync() ? file : null;
}

Color applySkinVeil({
  required Color base,
  required bool cover,
  required double opacity,
  required bool hasWallpaper,
}) {
  if (!cover || !hasWallpaper) return base;
  return base.withValues(alpha: opacity.clamp(0.0, 1.0));
}

ResolvedAppearance resolveAppearance({
  required String styleId,
  required AppearanceSkin skin,
  required String dataDir,
}) {
  final safeStyle =
      appearanceStyleIds.contains(styleId) ? styleId : appearanceStyleDefault;
  final preset = presetForStyle(safeStyle);
  final wallpaper = resolveSkinImage(dataDir, skin.wallpaperImage);
  final hasWallpaper = wallpaper != null;
  final blankColor = skin.coverBlank ? parseHexColor(skin.blankColor) : null;
  final agendaColor = skin.coverAgenda ? parseHexColor(skin.agendaColor) : null;
  final blockColor = skin.coverBlocks ? parseHexColor(skin.blockColor) : null;
  return ResolvedAppearance(
    styleId: safeStyle,
    preset: preset,
    skin: skin,
    scaffoldColor: applySkinVeil(
      base: blankColor ?? preset.scaffold,
      cover: skin.coverBlank,
      opacity: skin.blankOpacity,
      hasWallpaper: hasWallpaper,
    ),
    cardColor: applySkinVeil(
      base: blockColor ?? preset.card,
      cover: skin.coverBlocks,
      opacity: skin.blockOpacity,
      hasWallpaper: hasWallpaper,
    ),
    agendaColor: applySkinVeil(
      base: agendaColor ?? preset.agenda,
      cover: skin.coverAgenda,
      opacity: skin.agendaOpacity,
      hasWallpaper: hasWallpaper,
    ),
    wallpaper: wallpaper,
    blockTint: blockColor,
  );
}

/// 半透明卡片叠在浅色壁纸上时，按实际观感选深/浅字，避免主题字色发白看不清。
Color readableInkOn(
  Color background, {
  Color fallbackSurface = const Color(0xFFF4F7F6),
}) {
  final solid = background.a >= 0.99
      ? background
      : Color.alphaBlend(background, fallbackSurface);
  return solid.computeLuminance() > 0.45
      ? const Color(0xFF1E293B)
      : const Color(0xFFF8FAFC);
}

Color tintBlockFill(Color base, Color? tint) {
  if (tint == null) return base;
  return Color.alphaBlend(tint.withValues(alpha: 0.28), base);
}

Color skinBlockFill(Color base, ResolvedAppearance look) {
  final fill = tintBlockFill(base, look.blockTint);
  if (!look.skin.coverBlocks || !look.hasWallpaper) return fill;
  return fill.withValues(alpha: look.skin.blockOpacity.clamp(0.0, 1.0));
}

String? _text(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

double _opacity(Object? value) {
  if (value is num) return value.toDouble().clamp(0.0, 1.0);
  return defaultSkinOpacity;
}
