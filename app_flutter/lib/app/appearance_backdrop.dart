import 'package:flutter/material.dart';
import 'package:teacher_time_manager/domain/models/appearance.dart';

/// Opaque fallback + one wallpaper shared by sidebar and page surfaces.
class WorkspaceBackdrop extends StatelessWidget {
  const WorkspaceBackdrop(
      {super.key, required this.appearance, required this.child});
  final ResolvedAppearance appearance;
  final Widget child;
  @override
  Widget build(BuildContext context) => ColoredBox(
      color: appearance.preset.scaffold,
      child: Stack(fit: StackFit.expand, children: [
        if (appearance.wallpaper != null)
          Opacity(
              opacity: appearance.skin.wallpaperOpacity.clamp(0.0, 1.0),
              child: Image.file(appearance.wallpaper!,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium)),
        child,
      ]));
}

class AppearanceBackdrop extends StatelessWidget {
  const AppearanceBackdrop(
      {super.key, required this.color, required this.child, this.borderRadius});
  final Color color;
  final Widget child;
  final BorderRadius? borderRadius;
  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(color: color, borderRadius: borderRadius);
    if (borderRadius == null)
      return DecoratedBox(decoration: decoration, child: child);
    return ClipRRect(
        borderRadius: borderRadius!,
        child: DecoratedBox(decoration: decoration, child: child));
  }
}
