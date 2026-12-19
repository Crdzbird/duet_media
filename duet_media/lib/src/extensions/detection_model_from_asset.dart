import 'dart:io';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// Copies the detection model at [asset] to a file, and returns the path that
/// `DuetFrameAnalysisConfig.modelPath` needs.
///
/// ```dart
/// final model = await detectionModelFromAsset('assets/model.tflite');
/// ```
///
/// The file is in the temporary folder of the app and is written again on each
/// call, so an update of the app never leaves an old model behind.
Future<String> detectionModelFromAsset(
  String asset, {
  AssetBundle? bundle,
}) async {
  final data = await (bundle ?? rootBundle).load(asset);
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final name = asset.replaceAll(RegExp('[^A-Za-z0-9._-]'), '_');
  final folder = await Directory(
    '${Directory.systemTemp.path}/duet_media_models',
  ).create(recursive: true);
  final path = '${folder.path}/$name';
  final copy = File('$path.${DateTime.now().microsecondsSinceEpoch}');
  await copy.writeAsBytes(bytes, flush: true);
  return (await copy.rename(path)).path;
}
