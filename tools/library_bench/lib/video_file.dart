import 'dart:io';
import 'dart:typed_data';

/// A finished MP4 file.
final class VideoFile {
  /// The file at [path].
  const factory VideoFile(String path) = VideoFile._;

  const VideoFile._(this.path);

  /// Where the file is.
  final String path;

  static const _movieHeader = [0x6D, 0x76, 0x68, 0x64];

  /// How long the video is, from the movie header of the file.
  Future<Duration> readDuration() async {
    final bytes = await File(path).readAsBytes();
    final data = ByteData.sublistView(bytes);
    final start = _indexOfHeader(bytes) + _movieHeader.length;
    final isLong = data.getUint8(start) == 1;
    final scaleAt = start + (isLong ? 20 : 12);
    final length = isLong
        ? data.getUint64(scaleAt + 4)
        : data.getUint32(scaleAt + 4);
    return Duration(milliseconds: length * 1000 ~/ data.getUint32(scaleAt));
  }

  int _indexOfHeader(Uint8List bytes) {
    for (var i = bytes.length - _movieHeader.length; i >= 0; i--) {
      if (_matches(bytes, i)) return i;
    }
    throw FormatException('no movie header in $path');
  }

  bool _matches(Uint8List bytes, int at) {
    for (var i = 0; i < _movieHeader.length; i++) {
      if (bytes[at + i] != _movieHeader[i]) return false;
    }
    return true;
  }
}
