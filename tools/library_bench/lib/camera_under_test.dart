import 'package:flutter/widgets.dart';

/// What every library has to do in the benchmark.
abstract interface class CameraUnderTest {
  /// Whether the library records video.
  bool get recordsVideo;

  /// The preview of the open camera.
  Widget get preview;

  /// Opens the back camera at 720p with sound and starts its preview.
  Future<void> open();

  /// Takes a photo and returns the JPEG bytes.
  Future<List<int>> takePhoto();

  /// Does what the library needs before a recording can start.
  Future<void> prepareVideo();

  /// Starts a recording.
  Future<void> startVideo();

  /// Stops the recording and returns the path of the finished file.
  Future<String> stopVideo();

  /// Changes to the front camera.
  Future<void> switchToFront();

  /// Closes the camera.
  Future<void> close();
}
