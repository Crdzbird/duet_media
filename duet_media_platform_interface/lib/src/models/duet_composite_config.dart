import 'package:duet_media_platform_interface/src/models/duet_composite_layout.dart';
import 'package:duet_media_platform_interface/src/models/duet_pip_position.dart';
import 'package:equatable/equatable.dart';

/// Configuration for a composited dual recording: both
/// cameras encoded into ONE output file, composited natively into a
/// single encoder surface.
///
/// Android-only for now (OpenGL compositor; the iOS Metal stage is gated
/// on physical-device validation - iOS rejects with `unsupported`).
/// Composited recordings run on the MediaCodec engine and carry the
/// microphone sound unless recording is started with `audioEnabled: false`.
/// Only valid in dual mode.
final class DuetCompositeConfig extends Equatable {
  /// Creates a composite recording configuration.
  const DuetCompositeConfig({
    this.layout = DuetCompositeLayout.pictureInPicture,
    this.pipPosition = DuetPipPosition.bottomRight,
    this.pipFraction = 0.3,
    this.frontIsMain = false,
  });

  /// How the two cameras share the canvas.
  final DuetCompositeLayout layout;

  /// Inset corner for [DuetCompositeLayout.pictureInPicture].
  ///
  /// Positions are in the RECORDED CANVAS frame (the sensor-oriented
  /// video the orientation hint later rotates for playback): on a
  /// portrait-held phone, `bottomRight` plays back at the upright
  /// bottom-LEFT. Pick the corner for how the clip will be viewed.
  final DuetPipPosition pipPosition;

  /// Inset width as a fraction of the canvas width (clamped 0.15-0.5
  /// by the platform).
  final double pipFraction;

  /// When true the front camera is the main/full canvas (or left half)
  /// and the back camera is the inset. Default: back is main.
  final bool frontIsMain;

  @override
  List<Object?> get props => [layout, pipPosition, pipFraction, frontIsMain];
}
