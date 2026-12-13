import 'package:flutter/material.dart';

/// 首页快速添加卡片的语义色：只从当前 [ColorScheme] 推导，随主题切换。
class QuickPalette {
  QuickPalette(this.theme);

  final ThemeData theme;

  ColorScheme get scheme => theme.colorScheme;
  bool get dark => theme.brightness == Brightness.dark;
  Color get accent => scheme.primary;
  Color get onAccent => contrast(scheme.onPrimary, accent) >= 4.5
      ? scheme.onPrimary
      : inkOn(accent);
  Color get ink => scheme.onSurface;
  Color get muted => scheme.onSurfaceVariant;
  Color get border => Color.alphaBlend(
        scheme.outline.withValues(alpha: dark ? 0.55 : 0.38),
        card,
      );
  Color get error => scheme.error;
  Color get card => theme.cardColor;
  Color get fieldFill => dark
      ? Color.alphaBlend(Colors.white.withValues(alpha: 0.06), card)
      : scheme.surface;
  Color get softFill => Color.alphaBlend(
        accent.withValues(alpha: dark ? 0.30 : 0.14),
        card,
      );
  Color get softBorder => Color.alphaBlend(
        accent.withValues(alpha: dark ? 0.55 : 0.38),
        border,
      );

  Color accentOn(Color background) => readableAccent(accent, background);
}

double contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

Color inkOn(Color background) {
  return background.computeLuminance() > 0.45
      ? const Color(0xFF1E293B)
      : const Color(0xFFF8FAFC);
}

/// 主题色对比不够时，向可读墨色靠拢，仍保留品牌色倾向。
Color readableAccent(Color accent, Color background) {
  if (contrast(accent, background) >= 4.5) return accent;
  final ink = inkOn(background);
  for (var step = 1; step <= 10; step++) {
    final mixed = Color.lerp(accent, ink, step / 10)!;
    if (contrast(mixed, background) >= 4.5) return mixed;
  }
  return ink;
}

/// 标签在上、带小图标的表单项。
class QuickLabeledField extends StatelessWidget {
  const QuickLabeledField({
    super.key,
    required this.icon,
    required this.label,
    required this.child,
  });

  final IconData icon;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: palette.accent),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        child,
      ],
    );
  }
}

/// 实心选中块（正式课 / 排布方式等）。
class QuickSolidChoice extends StatelessWidget {
  const QuickSolidChoice({
    super.key,
    required this.selected,
    required this.label,
    required this.onTap,
    this.icon,
  });

  final bool selected;
  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    final fill = selected ? palette.accent : palette.fieldFill;
    final fg = selected ? palette.onAccent : palette.ink;
    final iconColor = selected ? palette.onAccent : palette.muted;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 36,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? palette.accent : palette.border,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: iconColor),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.check, size: 16, color: palette.onAccent),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 浅色选中胶囊（类型快捷标签等）。
class QuickSoftChip extends StatelessWidget {
  const QuickSoftChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = QuickPalette(Theme.of(context));
    final fill = selected ? palette.accent : palette.fieldFill;
    final fg = selected ? palette.onAccent : palette.ink;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? palette.accent : palette.border,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
