import 'package:duet_media/duet_media.dart';

/// The fake camera of `doc/testing.md`, word for word.
final class FakeCamera extends DuetCameraController {
  FakeCamera({this.photoError});

  final Exception? photoError;

  @override
  Future<void> start({
    DuetLensDirection lens = DuetLensDirection.back,
    String? cameraId,
    DuetResolutionConfig? resolution,
    bool previewEnabled = true,
    bool audioEnabled = true,
  }) async => value = const DuetCameraValue(
    isInitialized: true,
    state: DuetPreviewing(),
  );

  @override
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  }) async {
    final error = photoError;
    if (error != null) throw error;
    return '/photo.jpg';
  }
}
