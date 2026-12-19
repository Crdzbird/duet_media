import 'package:duet_media/duet_media.dart';

/// What is known and chosen before a session is opened.
final class SetupOptions {
  const factory SetupOptions({
    DuetDeviceCapabilities? capabilities,
    bool isDual,
    int fps,
  }) = SetupOptions._;

  const SetupOptions._({this.capabilities, this.isDual = false, this.fps = 30});

  /// The cameras of this device, or null until the query finishes.
  final DuetDeviceCapabilities? capabilities;

  /// Whether to open the front and the back camera together.
  final bool isDual;

  /// The frame rate for a single session.
  final int fps;

  /// Whether the device can run two cameras at once.
  bool get supportsDual => capabilities?.supportsDualCamera ?? false;

  /// A dual session at 720p runs on most devices that support two cameras.
  DuetResolutionConfig get resolution => isDual
      ? const DuetResolutionConfig(preset: DuetResolutionPreset.hd720)
      : DuetResolutionConfig(fps: fps);

  /// The session to open: both cameras, or the back camera alone (the first
  /// camera when there is no back camera). Null when there is no camera.
  DuetCameraMode? get mode {
    final back = capabilities?.backCamera;
    final front = capabilities?.frontCamera;
    if (isDual && back != null && front != null) {
      return DualCameraMode(frontCameraId: front.id, backCameraId: back.id);
    }
    final camera = back ?? capabilities?.cameras.firstOrNull;
    return camera == null ? null : SingleCameraMode(cameraId: camera.id);
  }

  SetupOptions copyWith({
    DuetDeviceCapabilities? capabilities,
    bool? isDual,
    int? fps,
  }) => SetupOptions(
    capabilities: capabilities ?? this.capabilities,
    isDual: isDual ?? this.isDual,
    fps: fps ?? this.fps,
  );
}
