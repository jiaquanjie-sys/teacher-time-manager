import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Position from the actual child size on every layout, including calendar
/// expansion and window resize. Anchor coordinates are in the root overlay.
class AgendaPopoverLayout extends SingleChildLayoutDelegate {
  const AgendaPopoverLayout({
    required this.anchor,
    required this.preferredWidth,
    this.insets = EdgeInsets.zero,
  });

  final Rect? anchor;
  final double preferredWidth;
  final EdgeInsets insets;

  Rect _bounds(Size size) {
    final left = math.min(insets.left + 8, size.width);
    final top = math.min(insets.top + 8, size.height);
    return Rect.fromLTRB(
        left,
        top,
        math.max(left, size.width - insets.right - 8),
        math.max(top, size.height - insets.bottom - 8));
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final bounds = _bounds(constraints.biggest);
    return BoxConstraints(
      maxWidth: math.min(preferredWidth, bounds.width),
      maxHeight: math.min(constraints.maxHeight * 0.78, bounds.height),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final bounds = _bounds(size);
    var top = anchor?.top ?? size.height * 0.18;
    if (anchor != null && top + childSize.height > bounds.bottom) {
      top = anchor!.bottom - childSize.height;
    }
    return Offset(
      (anchor?.left ?? (size.width - childSize.width) / 2).clamp(
          bounds.left, math.max(bounds.left, bounds.right - childSize.width)),
      top.clamp(
          bounds.top, math.max(bounds.top, bounds.bottom - childSize.height)),
    );
  }

  @override
  bool shouldRelayout(AgendaPopoverLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      preferredWidth != oldDelegate.preferredWidth ||
      insets != oldDelegate.insets;
}
