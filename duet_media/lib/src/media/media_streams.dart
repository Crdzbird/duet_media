import 'package:duet_media/src/media/media_calls.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// The streams of a session.
abstract class MediaStreams extends MediaCalls {
  /// Stream of lifecycle-state changes, emitted whenever [state] changes
  /// - whether from native state events, command successes, or failures.
  Stream<DuetRecordingState> get stateStream => platform.stateStream;

  /// Stream of capture events from the native session.
  ///
  /// Emits [VideoFileReady], [PhotoCaptured], [StateChanged], and
  /// [CaptureError] events.
  Stream<DuetCaptureEvent> get captureEventStream =>
      platform.captureEventStream;

  /// Finished recordings only - the common case, without the
  /// `where`/`cast` dance over [captureEventStream].
  ///
  /// ```dart
  /// media.videoFileStream.listen((v) => gallery.add(v.filePath));
  /// ```
  Stream<VideoFileReady> get videoFileStream =>
      captureEventStream.where((e) => e is VideoFileReady).cast();

  /// Captured photos only.
  Stream<PhotoCaptured> get photoStream =>
      captureEventStream.where((e) => e is PhotoCaptured).cast();

  /// Errors only. Worth listening to even in a prototype: camera loss,
  /// permission and thermal shutdowns all arrive here.
  Stream<CaptureError> get errorStream =>
      captureEventStream.where((e) => e is CaptureError).cast();

  /// Informational events (thermal degradation, quality downgrades,
  /// background finalization) - never fatal.
  Stream<CaptureInfo> get infoStream =>
      captureEventStream.where((e) => e is CaptureInfo).cast();

  /// Cameras lost or refused, with a typed [CameraUnavailable.reason]:
  /// evicted by another client (face unlock, another camera app),
  /// refused by policy while the app is covered, interrupted, or failed.
  /// Also on [errorStream], as a [CaptureError].
  ///
  /// ```dart
  /// media.cameraUnavailableStream.listen((e) => showCameraOff(e.reason));
  /// ```
  Stream<CameraUnavailable> get cameraUnavailableStream =>
      captureEventStream.where((e) => e is CameraUnavailable).cast();

  /// Cameras lost to another client that are free again: the moment to
  /// reopen with `startPreview`. Also on [infoStream], as a
  /// [CaptureInfo].
  Stream<CameraAvailable> get cameraAvailableStream =>
      captureEventStream.where((e) => e is CameraAvailable).cast();

  /// Stream of display-rotation changes in degrees (0/90/180/270), emitted
  /// on device rotation and once at startup. Combine with each camera's
  /// sensor orientation to keep previews upright:
  /// back camera: `(sensorOrientation - rotation + 360) % 360`,
  /// front camera: `(sensorOrientation + rotation) % 360` (then mirrored).
  Stream<int> get deviceRotationStream => platform.deviceRotationStream;

  /// The most recent display rotation in degrees (0/90/180/270), or null
  /// when the platform has not reported one yet. Use this to seed rotation
  /// state when subscribing to [deviceRotationStream] after
  /// initialization.
  int? get deviceRotation => platform.deviceRotation;

  /// The current recording state.
  DuetRecordingState get state => platform.state;
}
