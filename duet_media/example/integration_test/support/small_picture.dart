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

  static const _side = 32;

  final ByteData _pixels;

  /// The size of the picture in the file.
  final Point<int> size;

  /// How much [part] of this picture differs from all of [other], from 0 to
  /// 255. The sides of [part] are fractions of the picture.
  double differenceTo(
    SmallPicture other, {
    Rectangle<double> part = const Rectangle(0, 0, 1, 1),
  }) {
    var sum = 0;
    for (var y = 0; y < _side; y++) {
      for (var x = 0; x < _side; x++) {
        final ownX = ((part.left + part.width * x / _side) * _side).floor();
        final ownY = ((part.top + part.height * y / _side) * _side).floor();
        for (var channel = 0; channel < 3; channel++) {
          final own = _at(ownX, ownY, channel);
          sum += (own - other._at(x, y, channel)).abs();
        }
      }
    }
    return sum / (_side * _side * 3);
  }

  int _at(int x, int y, int channel) =>
      _pixels.getUint8((y * _side + x) * 4 + channel);
}
