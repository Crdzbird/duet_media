import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// On-demand provider for the example's TFLite object-detection model.
///
/// The plugin loads a model from a file path, so the model is not an asset
/// of the app. The first request downloads it (about 4.4 MB) into the
/// app-support directory; later ones reuse the file.
final class DetectionModel {
  factory DetectionModel({required void Function(String message) onStatus}) =
      DetectionModel._;

  DetectionModel._({required this.onStatus});

  /// Progress/status reporting, wired to the demo's status line.
  final void Function(String message) onStatus;

  String? _path;

  /// EfficientDet-Lite0 object-detection model (int8, with metadata).
  ///
  /// Model by The TensorFlow Authors, licensed under Apache-2.0,
  /// originally published as
  /// `tfhub.dev/tensorflow/lite-model/efficientdet/lite0/detection/metadata/1`
  /// and mirrored by TensorFlow at download.tensorflow.org.
  static const _modelUrl =
      'https://storage.googleapis.com/download.tensorflow.org/models/tflite/'
      'task_library/object_detection/android/'
      'lite-model_efficientdet_lite0_detection_metadata_1.tflite';

  /// Returns the model's path, downloading it on first use.
  Future<String> path() async {
    final cached = _path;
    if (cached != null) return cached;
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/efficientdet_lite0.tflite');
    if (!file.existsSync()) {
      await _download(file);
    }
    _path = file.path;
    return file.path;
  }

  /// Streams [_modelUrl] to `<file>.part`, reporting progress, then
  /// atomically renames it so a failed download never leaves a
  /// half-written model behind.
  Future<void> _download(File file) async {
    onStatus('Downloading detection model...');
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(_modelUrl));
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException(
          'Model download failed: HTTP ${response.statusCode}',
          uri: Uri.parse(_modelUrl),
        );
      }
      final total = response.contentLength;
      final partFile = File('${file.path}.part');
      final sink = partFile.openWrite();
      var received = 0;
      var lastPercent = -1;
      try {
        await for (final chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            final percent = (received * 100) ~/ total;
            if (percent != lastPercent) {
              lastPercent = percent;
              onStatus('Downloading detection model... $percent%');
            }
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      await partFile.rename(file.path);
      onStatus('Detection model ready');
    } finally {
      client.close();
    }
  }
}
