import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// A picture reduced to a few pixels, to compare what two pictures show.
final class SmallPicture {
  const SmallPicture._(this._pixels, this.size);

  /// Reads the JPEG at [path].
  static Future<SmallPicture> read(String path) async {
    final bytes = await File(path).readAsBytes();
    final original = await _decode(bytes);
    final size = Point(original.width, original.height);
    original.dispose();
    final small = await _decode(bytes, side: _side);
    final pixels = await small.toByteData();
    small.dispose();
    return SmallPicture._(pixels!, size);
  }

  static Future<ui.Image> _decode(Uint8List bytes, {int? side}) async {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: side,
      targetHeight: side,
    );
    return (await codec.getNextFrame()).image;
  }

  static const _side = 64;

  final ByteData _pixels;

  /// The size of the picture in the file.
  final Point<int> size;

  /// Whether the picture is taller than wide.
  bool get isTall => size.y > size.x;

  /// How alike [part] of this picture and [otherPart] of [other] are: 1 for the
  /// same scene, and around 0 or less for another or a turned one. Brightness
  /// and contrast do not count, because a camera changes its exposure. The
  /// sides of both parts are fractions of their picture.
  double likenessTo(
    SmallPicture other, {
    required Rectangle<double> part,
    required Rectangle<double> otherPart,
  }) {
    final own = _contrast(part);
    final others = other._contrast(otherPart);
    var both = 0.0;
    var ownSum = 0.0;
    var otherSum = 0.0;
    for (var i = 0; i < own.length; i++) {
      both += own[i] * others[i];
      ownSum += own[i] * own[i];
      otherSum += others[i] * others[i];
    }
    final scale = sqrt(ownSum * otherSum);
    return scale == 0 ? 0 : both / scale;
  }

  List<double> _contrast(Rectangle<double> part) {
    final gray = [
      for (var y = 0; y < _side; y++)
        for (var x = 0; x < _side; x++)
          _pixel(part, x, y).reduce((a, b) => a + b) / 3,
    ];
    final mean = gray.reduce((a, b) => a + b) / gray.length;
    return [for (final value in gray) value - mean];
  }

  Uint8List _pixel(Rectangle<double> part, int x, int y) {
    final column = ((part.left + part.width * x / _side) * _side).floor();
    final row = ((part.top + part.height * y / _side) * _side).floor();
    return _pixels.buffer.asUint8List((row * _side + column) * 4, 3);
  }
}
