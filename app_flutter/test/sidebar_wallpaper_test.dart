import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/app/appearance_backdrop.dart';
import 'package:teacher_time_manager/app/animated_sidebar.dart';
import 'package:teacher_time_manager/app/theme.dart';
import 'package:teacher_time_manager/domain/models/appearance.dart';

void main() {
  testWidgets(
      'transparent sidebar reveals wallpaper at zero, low and full opacity',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('sidebar-wallpaper-');
    final file = File('${dir.path}/red.png');
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFFFF0000), BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(2, 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      file.writeAsBytesSync(data!.buffer.asUint8List());
      image.dispose();
      picture.dispose();
    });
    final blueValues = <int>[];
    final buttonPixels = <List<int>>[];
    for (final opacity in [0.0, .14, 1.0]) {
      final look = resolveAppearance(
          styleId: 'blue',
          dataDir: dir.path,
          skin: AppearanceSkin(
              wallpaperImage: 'red.png',
              coverBlocks: true,
              blockColor: '#FFFFFF',
              blockOpacity: opacity));
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
          home: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                  key: key,
                  child: SizedBox(
                      width: 200,
                      height: 200,
                      child: Theme(
                          data: buildAppTheme(look),
                          child: WorkspaceBackdrop(
                              appearance: look,
                              child: Row(children: [
                                SizedBox(
                                    width: sidebarWidth,
                                    child: AnimatedSidebar(
                                        selectedIndex: 0, onSelected: (_) {})),
                                const Expanded(child: SizedBox())
                              ]))))))));
      await tester.runAsync(() =>
          precacheImage(FileImage(file), tester.element(find.byKey(key))));
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image =
          await tester.runAsync(() => boundary.toImage(pixelRatio: 1));
      final data = await tester.runAsync(
          () => image!.toByteData(format: ui.ImageByteFormat.rawRgba));
      final pixels = data!.buffer.asUint8List();
      final index = (80 * 200 + 3) * 4;
      expect(pixels[index], greaterThan(200),
          reason: 'wallpaper red must remain under sidebar');
      expect(pixels[index + 3], 255);
      blueValues.add(pixels[index + 2]);
      final circleIndex = (66 * 200 + 30) * 4;
      buttonPixels.add(pixels.sublist(circleIndex, circleIndex + 4));
      image!.dispose();
    }
    expect(blueValues[0], lessThan(blueValues[1]));
    expect(blueValues[1], lessThan(blueValues[2]));
    expect(buttonPixels[0], buttonPixels[1], reason: 'icon circle must ignore rail opacity');
    expect(buttonPixels[1], buttonPixels[2]);
    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache.clear();
    dir.deleteSync(recursive: true);
  });
}
