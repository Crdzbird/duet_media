import 'package:duet_media/src/controller/controller_base.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// What the camera tells the app.
abstract class ControllerStreams extends ControllerBase {
  /// The cameras of this device. Needs no permission and no open camera.
  Future<DuetDeviceCapabilities> queryDeviceCapabilities() =>
      media.queryDeviceCapabilities();

  /// What was found in each analyzed frame: motion, people and objects.
  Stream<DuetAnalysisResult> get analysisStream => media.analysisStream;

  /// The JPEG pictures of a running `startStreaming`.
  Stream<DuetStreamFrame> get streamFrameStream => media.streamFrameStream;

  /// Every photo, also one that a timer or a detection took.
  Stream<PhotoCaptured> get photoStream => media.photoStream;

  /// Every finished recording, also one that a detection started.
  Stream<VideoFileReady> get videoFileStream => media.videoFileStream;

  /// Everything that went wrong, with a code from [DuetErrorCode].
  Stream<CaptureError> get errorStream => media.errorStream;

  /// Notices that are not errors, such as a lower quality because of heat.
  Stream<CaptureInfo> get infoStream => media.infoStream;
}
