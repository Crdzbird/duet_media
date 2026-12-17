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

  /// How much [part] of this picture differs from [otherPart] of [other], from
  /// 0 to 255. The sides of both parts are fractions of their picture.
  double differenceTo(
    SmallPicture other, {
    required Rectangle<double> part,
    required Rectangle<double> otherPart,
  }) {
    var sum = 0;
    for (var y = 0; y < _side; y++) {
      for (var x = 0; x < _side; x++) {
        final own = _pixel(part, x, y);
        final others = other._pixel(otherPart, x, y);
        for (var channel = 0; channel < 3; channel++) {
          sum += (own[channel] - others[channel]).abs();
        }
      }
    }
    return sum / (_side * _side * 3);
  }

  Uint8List _pixel(Rectangle<double> part, int x, int y) {
    final column = ((part.left + part.width * x / _side) * _side).floor();
    final row = ((part.top + part.height * y / _side) * _side).floor();
    return _pixels.buffer.asUint8List((row * _side + column) * 4, 3);
  }
}
