import 'package:duet_media/src/duet_camera_controller.dart';
import 'package:duet_media/src/widgets/camera/duet_camera_state.dart';
import 'package:duet_media/src/widgets/duet_camera_preview.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/widgets.dart';

/// A camera in one widget: it asks for the permission, opens the camera,
/// shows it, and closes it.
///
/// ```dart
/// DuetCamera(
///   builder: (context, controller) => TextButton(
///     onPressed: controller.takePicture,
///     child: const Text('Photo'),
///   ),
/// )
/// ```
///
/// It releases the camera while the app is hidden and opens it again when the
/// system took it away. [lens], [dual], [audioEnabled] and [resolution] are
/// read when it opens; give the widget another [key] to open it differently.
final class DuetCamera extends StatefulWidget {
  /// Creates a camera that fills the space it is given.
  const factory DuetCamera({
    DuetLensDirection lens,
    bool dual,
    bool audioEnabled,
    DuetResolutionConfig? resolution,
    DuetPreviewFit fit,
    DuetFrameAnalysisConfig? analysis,
    ValueChanged<DuetAnalysisResult>? onAnalysis,
    ValueChanged<DuetCameraController>? onReady,
    Widget Function(BuildContext, DuetCameraController)? builder,
    Widget Function(BuildContext, DuetCameraController)? overlayBuilder,
    Widget Function(BuildContext, Object error, VoidCallback retry)?
    errorBuilder,
    Widget placeholder,
    Key? key,
  }) = DuetCamera._;

  const DuetCamera._({
    this.lens = DuetLensDirection.back,
    this.dual = false,
    this.audioEnabled = true,
    this.resolution,
    this.fit = DuetPreviewFit.contain,
    this.analysis,
    this.onAnalysis,
    this.onReady,
    this.builder,
    this.overlayBuilder,
    this.errorBuilder,
    this.placeholder = const SizedBox.expand(),
    super.key,
  });

  /// The side to open. A device without it opens the camera it has.
  final DuetLensDirection lens;

  /// Opens both sides, with the front one in a corner. A device that cannot
  /// do that opens [lens] alone.
  final bool dual;

  /// False for an app without sound: it never asks for the microphone.
  final bool audioEnabled;

  /// Size and frame rate: 1080p by default, and 720p with [dual].
  final DuetResolutionConfig? resolution;

  /// Whether to show the whole picture or to fill the space with it.
  final DuetPreviewFit fit;

  /// What to look for. Found objects get a box, see [overlayBuilder].
  final DuetFrameAnalysisConfig? analysis;

  /// Called with the result of each analyzed frame.
  final ValueChanged<DuetAnalysisResult>? onAnalysis;

  /// Called once, when the camera is open. Listen to its streams here: they
  /// go on when the camera is lost and opened again.
  final ValueChanged<DuetCameraController>? onReady;

  /// Builds what is shown over the open camera, such as its buttons. It is
  /// built again whenever the value of the controller changes.
  final Widget Function(BuildContext, DuetCameraController)? builder;

  /// Replaces the boxes of [analysis], inside the rotation of the picture.
  final Widget Function(BuildContext, DuetCameraController)? overlayBuilder;

  /// Replaces the message shown when the camera cannot be opened.
  final Widget Function(BuildContext, Object error, VoidCallback retry)?
  errorBuilder;

  /// Shown until the camera is open.
  final Widget placeholder;

  @override
  State<DuetCamera> createState() => DuetCameraState();
}
