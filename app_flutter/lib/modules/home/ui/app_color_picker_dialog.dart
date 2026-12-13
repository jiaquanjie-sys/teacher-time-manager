import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:teacher_time_manager/domain/services/student_block_colors.dart';

/// 统一调色结果：取消时 Future 为 null；清除时 [hex] 为 null。
class AppColorPick {
  const AppColorPick(this.hex);

  final String? hex;
}

/// 可视化圆形色盘（点击选色）+ 色号输入。
Future<AppColorPick?> showAppColorPicker({
  required BuildContext context,
  required String title,
  String? initialHex,
  List<Color> swatches = const [],
  bool allowClear = false,
  String clearLabel = '清除颜色',
  Color fallback = const Color(0xFF22C55E),
}) {
  return showDialog<AppColorPick>(
    context: context,
    builder: (context) => _AppColorPickerDialog(
      title: title,
      initial: parseHexColor(initialHex) ?? fallback,
      swatches: swatches,
      allowClear: allowClear,
      clearLabel: clearLabel,
    ),
  );
}

class _AppColorPickerDialog extends StatefulWidget {
  const _AppColorPickerDialog({
    required this.title,
    required this.initial,
    required this.swatches,
    required this.allowClear,
    required this.clearLabel,
  });

  final String title;
  final Color initial;
  final List<Color> swatches;
  final bool allowClear;
  final String clearLabel;

  @override
  State<_AppColorPickerDialog> createState() => _AppColorPickerDialogState();
}

class _AppColorPickerDialogState extends State<_AppColorPickerDialog> {
  late Color _color = widget.initial;
  late final TextEditingController _hex =
      TextEditingController(text: colorToHex(widget.initial));

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _setColor(Color color, {bool fromHexField = false}) {
    setState(() {
      _color = color;
      if (!fromHexField) {
        _hex.text = colorToHex(color);
      }
    });
  }

  void _applyHex(String raw) {
    final parsed = parseHexColor(raw);
    if (parsed == null) return;
    _setColor(parsed, fromHexField: true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 40,
                decoration: BoxDecoration(
                  color: _color,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
              ),
              if (widget.swatches.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final swatch in widget.swatches)
                      InkWell(
                        onTap: () => _setColor(swatch),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: swatch,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: colorToHex(_color) == colorToHex(swatch)
                                  ? const Color(0xFF1F6B5A)
                                  : const Color(0xFFCBD5E1),
                              width: colorToHex(_color) == colorToHex(swatch)
                                  ? 2
                                  : 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Center(
                child: ColorWheelPicker(
                  color: _color,
                  size: 220,
                  onChanged: _setColor,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _hex,
                decoration: const InputDecoration(
                  labelText: '色号（如 #7C3AED）',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: _applyHex,
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.allowClear)
          TextButton(
            onPressed: () => Navigator.pop(context, const AppColorPick(null)),
            child: Text(widget.clearLabel),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, AppColorPick(colorToHex(_color))),
          child: const Text('确定'),
        ),
      ],
    );
  }
}

/// 可点击/拖动的圆形色盘：外圈鲜艳、圆心近白。
class ColorWheelPicker extends StatelessWidget {
  const ColorWheelPicker({
    super.key,
    required this.color,
    required this.onChanged,
    this.size = 220,
  });

  final Color color;
  final ValueChanged<Color> onChanged;
  final double size;

  void _pick(Offset local) {
    final center = Offset(size / 2, size / 2);
    final radius = size / 2;
    final dx = local.dx - center.dx;
    final dy = local.dy - center.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < 1) {
      onChanged(Colors.white);
      return;
    }
    final clamped = dist.clamp(0.0, radius);
    final saturation = (clamped / radius).clamp(0.0, 1.0);
    // Flutter y 向下；atan2(dy, dx) 自正东顺时针，与 SweepGradient 一致。
    var hue = math.atan2(dy, dx) * 180 / math.pi;
    if (hue < 0) hue += 360;
    final value = HSVColor.fromColor(color).value.clamp(0.35, 1.0);
    onChanged(HSVColor.fromAHSV(1, hue, saturation, value).toColor());
  }

  @override
  Widget build(BuildContext context) {
    final hsv = HSVColor.fromColor(color);
    final radius = size / 2;
    final markerR = (hsv.saturation * radius).clamp(0.0, radius);
    final rad = hsv.hue * math.pi / 180;
    final marker = Offset(
      radius + markerR * math.cos(rad),
      radius + markerR * math.sin(rad),
    );
    return SizedBox(
      width: size,
      height: size,
      child: GestureDetector(
        onPanDown: (details) => _pick(details.localPosition),
        onPanUpdate: (details) => _pick(details.localPosition),
        child: CustomPaint(
          painter: _ColorWheelPainter(marker: marker, markerColor: color),
          size: Size.square(size),
        ),
      ),
    );
  }
}

class _ColorWheelPainter extends CustomPainter {
  _ColorWheelPainter({required this.marker, required this.markerColor});

  final Offset marker;
  final Color markerColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.save();
    canvas.clipPath(Path()..addOval(rect));

    final sweep = SweepGradient(
      colors: const [
        Color(0xFFFF0000),
        Color(0xFFFFFF00),
        Color(0xFF00FF00),
        Color(0xFF00FFFF),
        Color(0xFF0000FF),
        Color(0xFFFF00FF),
        Color(0xFFFF0000),
      ],
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()..shader = sweep.createShader(rect),
    );

    final radial = RadialGradient(
      colors: [
        Colors.white,
        Colors.white.withValues(alpha: 0),
      ],
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()..shader = radial.createShader(rect),
    );
    canvas.restore();

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFFCBD5E1),
    );

    canvas.drawCircle(
      marker,
      8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = Colors.white,
    );
    canvas.drawCircle(
      marker,
      8,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.black54,
    );
    canvas.drawCircle(marker, 5, Paint()..color = markerColor);
  }

  @override
  bool shouldRepaint(covariant _ColorWheelPainter oldDelegate) {
    return oldDelegate.marker != marker ||
        oldDelegate.markerColor != markerColor;
  }
}
