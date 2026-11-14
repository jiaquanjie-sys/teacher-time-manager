import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacher_time_manager/mobile/mobile_lock.dart';

void main() {
  test(
      'independent engines cannot import and logout concurrently; failed work releases lock',
      () async {
    final root = await Directory.systemTemp.createTemp('ttm-mobile-lock-');
    addTearDown(() => root.delete(recursive: true));
    final firstEntered = Completer<void>(), release = Completer<void>();
    final order = <String>[];
    final first = withMobileLock(root, () async {
      order.add('sync begin');
      firstEntered.complete();
      await release.future;
      order.add('sync end');
    });
    await firstEntered.future;
    final second = withMobileLock(root, () async {
      order.add('logout');
    });
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(order, ['sync begin']);
    release.complete();
    await Future.wait([first, second]);
    expect(order, ['sync begin', 'sync end', 'logout']);
    await expectLater(
        withMobileLock(root, () async => throw StateError('failed import')),
        throwsStateError);
    expect(await withMobileLock(root, () async => 42), 42);
  });
}
