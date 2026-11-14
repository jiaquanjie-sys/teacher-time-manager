import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

Future<Uint8List?> showWallpaperCropDialog({
  required BuildContext context,
  required String imagePath,
  required Size pageSize,
}) {
  return showDialog<Uint8List>(
    context: context,
    barrierDismissible: false,
    builder: (context) => WallpaperCropDialog(
      imagePath: imagePath,
      pageSize: pageSize,
    ),
  );
}

class WallpaperCropDialog extends StatefulWidget {
  const WallpaperCropDialog({
    super.key,
    required this.imagePath,
    required this.pageSize,
  });

  final String imagePath;
  final Size pageSize;

  @override
  State<WallpaperCropDialog> createState() => _WallpaperCropDialogState();
}

class _WallpaperCropDialogState extends State<WallpaperCropDialog> {
  ui.Image? _image;
  Object? _error;
  double _scale = 1;
  double _baseScale = 1;
  Offset _offset = Offset.zero;
  Rect? _lastFrame;

  Size get _pageSize {
    final size = widget.pageSize;
    if (size.width < 32 || size.height < 32) {
      return const Size(960, 640);
    }
    return size;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = await File(widget.imagePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (!mounted) return;
      setState(() => _image = frame.image);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = _pageSize;
    return AlertDialog(
      title: const Text('按软件显示页面裁剪壁纸'),
      content: SizedBox(
        width: 720,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '裁剪框比例与当前内容区一致（${page.width.round()} × ${page.height.round()}）。'
              '拖动或滚轮缩放图片，框内部分会铺满整页，不再被各区域切开。',
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 420,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: _body(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _image == null ? null : _confirm,
          child: const Text('确定裁剪'),
        ),
      ],
    );
  }

  Widget _body() {
    if (_error != null) {
      return const Center(
        child: Text('无法读取这张图片，请换一张再试。', style: TextStyle(color: Colors.white)),
      );
    }
    final image = _image;
    if (image == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final frame = _frameIn(constraints.biggest, _pageSize);
        _lastFrame = frame;
        return Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent) {
              _zoom(event.scrollDelta.dy > 0 ? 0.92 : 1.08, frame, image);
            }
          },
          child: GestureDetector(
            onScaleStart: (_) => _baseScale = _scale,
            onScaleUpdate: (details) {
              setState(() {
                _scale = (_baseScale * details.scale).clamp(1.0, 8.0);
                _offset += details.focalPointDelta;
                _offset = _clampOffset(frame, image);
              });
            },
            child: CustomPaint(
              size: constraints.biggest,
              painter: _CropPainter(
                image: image,
                frame: frame,
                scale: _scale,
                offset: _clampOffset(frame, image),
              ),
            ),
          ),
        );
      },
    );
  }

  void _zoom(double factor, Rect frame, ui.Image image) {
    setState(() {
      _scale = (_scale * factor).clamp(1.0, 8.0);
      _offset = _clampOffset(frame, image);
    });
  }

  Offset _clampOffset(Rect frame, ui.Image image) {
    final fitted = _coverScale(frame.size, image);
    final draw = Size(
      image.width * fitted * _scale,
      image.height * fitted * _scale,
    );
    final maxDx = math.max(0.0, (draw.width - frame.width) / 2);
    final maxDy = math.max(0.0, (draw.height - frame.height) / 2);
    return Offset(
      _offset.dx.clamp(-maxDx, maxDx),
      _offset.dy.clamp(-maxDy, maxDy),
    );
  }

  Future<void> _confirm() async {
    final image = _image;
    final frame = _lastFrame;
    if (image == null || frame == null) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final out = _outputSize(_pageSize, dpr);
    final fitted = _coverScale(frame.size, image);
    final offset = _clampOffset(frame, image);
    final draw = Size(
      image.width * fitted * _scale,
      image.height * fitted * _scale,
    );
    final drawLeft = frame.center.dx + offset.dx - draw.width / 2;
    final drawTop = frame.center.dy + offset.dy - draw.height / 2;
    final src = Rect.fromLTWH(
      (frame.left - drawLeft) / (fitted * _scale),
      (frame.top - drawTop) / (fitted * _scale),
      frame.width / (fitted * _scale),
      frame.height / (fitted * _scale),
    ).intersect(
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    );
    if (src.width < 1 || src.height < 1) return;
    final bytes = await _encodeCrop(image, src, out);
    if (!mounted || bytes == null) return;
    Navigator.pop(context, bytes);
  }
}

Rect _frameIn(Size viewport, Size page) {
  const pad = 24.0;
  final maxW = math.max(80.0, viewport.width - pad * 2);
  final maxH = math.max(80.0, viewport.height - pad * 2);
  final scale = math.min(maxW / page.width, maxH / page.height);
  final size = Size(page.width * scale, page.height * scale);
  return Rect.fromCenter(
    center: Offset(viewport.width / 2, viewport.height / 2),
    width: size.width,
    height: size.height,
  );
}

double _coverScale(Size frame, ui.Image image) {
  return math.max(frame.width / image.width, frame.height / image.height);
}

Size _outputSize(Size page, double dpr) {
  var width = page.width * dpr;
  var height = page.height * dpr;
  const maxEdge = 2560.0;
  final long = math.max(width, height);
  if (long > maxEdge) {
    final scale = maxEdge / long;
    width *= scale;
    height *= scale;
  }
  return Size(width.roundToDouble(), height.roundToDouble());
}

Future<Uint8List?> _encodeCrop(ui.Image image, Rect src, Size out) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    image,
    src,
    Rect.fromLTWH(0, 0, out.width, out.height),
    Paint()..filterQuality = FilterQuality.high,
  );
  final picture = recorder.endRecording();
  final cropped = await picture.toImage(out.width.round(), out.height.round());
  final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
  cropped.dispose();
  picture.dispose();
  return data?.buffer.asUint8List();
}

class _CropPainter extends CustomPainter {
  const _CropPainter({
    required this.image,
    required this.frame,
    required this.scale,
    required this.offset,
  });

  final ui.Image image;
  final Rect frame;
  final double scale;
  final Offset offset;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0F172A));
    final fitted = _coverScale(frame.size, image);
    final draw = Rect.fromCenter(
      center: frame.center + offset,
      width: image.width * fitted * scale,
      height: image.height * fitted * scale,
    );
    canvas.save();
    canvas.clipRect(frame);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      draw,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();

    final dim = Path()
      ..addRect(Offset.zero & size)
      ..addRect(frame)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(dim, Paint()..color = const Color(0x99000000));
    canvas.drawRect(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFFE8F4F0),
    );
  }

  @override
  bool shouldRepaint(covariant _CropPainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.frame != frame ||
        oldDelegate.scale != scale ||
        oldDelegate.offset != offset;
  }
}
