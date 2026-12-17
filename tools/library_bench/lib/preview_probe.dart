import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Looks at the pixels of the preview, so "the picture is there" means the same
/// for every library.
final class PreviewProbe {
  /// Marks the widget to look at.
  final GlobalKey key = GlobalKey();

  static const _size = 16.0;
  static const _timeout = Duration(seconds: 15);

  /// Waits for the first picture after a black preview.
  Future<void> waitForPicture() => _waitUntil((pixels) => _mean(pixels) > 12);

  /// Waits until the picture is clearly another one than [before].
  Future<void> waitForChange(Uint8List before) => _waitUntil(
    (pixels) => _mean(pixels) > 12 && _difference(before, pixels) > 25,
  );

  /// The preview as a few pixels.
  Future<Uint8List> read() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(
      pixelRatio: _size / boundary.size.width,
    );
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  }

  Future<void> _waitUntil(bool Function(Uint8List pixels) isDone) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < _timeout) {
      await WidgetsBinding.instance.endOfFrame;
      if (isDone(await read())) return;
      WidgetsBinding.instance.scheduleFrame();
    }
    throw StateError('no new picture after ${_timeout.inSeconds} s');
  }

  double _mean(Uint8List pixels) => _average(pixels, (i) => pixels[i]);

  double _difference(Uint8List a, Uint8List b) => a.length == b.length
      ? _average(b, (i) => (a[i] - b[i]).abs())
      : double.infinity;

  double _average(Uint8List pixels, int Function(int index) valueAt) {
    var sum = 0;
    var count = 0;
    for (var i = 0; i < pixels.length; i++) {
      if (i % 4 == 3) continue;
      sum += valueAt(i);
      count++;
    }
    return sum / count;
  }
}
