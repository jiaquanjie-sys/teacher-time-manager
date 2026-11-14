import 'dart:convert';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:teacher_time_manager/data/remote/cloud_client.dart';

Future<List<String>> pickReviewImages() async {
  final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'gif', 'webp'],
      allowMultiple: true,
      withData: true);
  if (result == null) return [];
  final images = <String>[];
  for (final file in result.files) {
    final bytes = file.bytes;
    if (bytes == null || bytes.length > 2 * 1024 * 1024) {
      throw Exception('每张图片不超过2MB');
    }
    final ext = (file.extension ?? '').toLowerCase();
    images.add(
        'data:image/${ext == 'jpg' ? 'jpeg' : ext};base64,${base64Encode(bytes)}');
  }
  return images;
}

Future<String?> chooseReviewExpression(BuildContext context,
    {bool sticker = false}) async {
  final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
              title: Text(sticker ? '选择表情包' : '选择表情'),
              content: SizedBox(
                  width: 320,
                  child: Wrap(children: [
                    for (final emoji in [
                      '😀',
                      '😂',
                      '😍',
                      '👍',
                      '👏',
                      '🙏',
                      '💪',
                      '🎉',
                      '😭',
                      '🤔',
                      '😅',
                      '❤️',
                      '😎',
                      '🥳',
                      '😡',
                      '🙌'
                    ])
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, emoji),
                          child:
                              Text(emoji, style: const TextStyle(fontSize: 30)))
                  ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('取消'))
              ]));
  if (chosen == null || !sticker) return chosen;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final painter = TextPainter(
      text: TextSpan(text: chosen, style: const TextStyle(fontSize: 96)),
      textDirection: TextDirection.ltr)
    ..layout();
  painter.paint(
      canvas, Offset((128 - painter.width) / 2, (128 - painter.height) / 2));
  final picture = recorder.endRecording();
  final image = await picture.toImage(128, 128);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  painter.dispose();
  return 'data:image/png;base64,${base64Encode(data!.buffer.asUint8List())}';
}

void insertReviewExpression(TextEditingController controller, String value) {
  final selection = controller.selection;
  final start = selection.isValid ? selection.start : controller.text.length,
      end = selection.isValid ? selection.end : controller.text.length;
  controller.value = TextEditingValue(
      text: controller.text.replaceRange(start, end, value),
      selection: TextSelection.collapsed(offset: start + value.length));
}

class ReviewImage extends StatefulWidget {
  const ReviewImage(
      {super.key, required this.source, required this.client, this.size = 88});
  final String source;
  final CloudClient client;
  final double size;
  @override
  State<ReviewImage> createState() => _ReviewImageState();
}

class _ReviewImageState extends State<ReviewImage> {
  late Future<Map<String, dynamic>> image;
  @override
  void initState() {
    super.initState();
    image = load();
  }

  Future<Map<String, dynamic>> load() async {
    if (widget.source.startsWith('data:')) {
      final parts = widget.source.split(',');
      return {'mime': parts.first, 'data': parts.last};
    }
    return widget.client.request(
        'GET', '/v1/review-images/${Uri.encodeComponent(widget.source)}');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
      future: image,
      builder: (ctx, snapshot) {
        if (snapshot.hasError) {
          return SizedBox(
              width: widget.size,
              height: widget.size,
              child: const Icon(Icons.broken_image_outlined));
        }
        if (!snapshot.hasData) {
          return SizedBox(
              width: widget.size,
              height: widget.size,
              child: const Center(child: CircularProgressIndicator()));
        }
        final bytes = base64Decode(snapshot.data!['data'] as String);
        return InkWell(
            onTap: () => showDialog<void>(
                context: context,
                builder: (ctx) => Dialog(
                        child: Stack(children: [
                      InteractiveViewer(
                          child: Image.memory(bytes,
                              fit: BoxFit.contain,
                              errorBuilder: (_, error, stack) =>
                                  const Text('图片无法显示'))),
                      Positioned(
                          right: 0,
                          top: 0,
                          child: IconButton(
                              onPressed: () => Navigator.pop(ctx),
                              icon: const Icon(Icons.close)))
                    ]))),
            child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(bytes,
                    width: widget.size,
                    height: widget.size,
                    fit: BoxFit.cover,
                    errorBuilder: (_, error, stack) => SizedBox(
                        width: widget.size,
                        height: widget.size,
                        child: const Icon(Icons.broken_image_outlined)))));
      });
}
