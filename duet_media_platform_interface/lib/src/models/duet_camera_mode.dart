import 'package:equatable/equatable.dart';

part 'duet_dual_camera_mode.dart';
part 'duet_single_camera_mode.dart';

/// The camera mode configuration.
///
/// Use [SingleCameraMode] for standard single-camera capture (default).
/// Use [DualCameraMode] for simultaneous front + back capture (opt-in).
sealed class DuetCameraMode extends Equatable {
  const DuetCameraMode();

  @override
  List<Object?> get props => const [];
}
