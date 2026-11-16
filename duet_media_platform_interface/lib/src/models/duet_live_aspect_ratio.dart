import 'package:equatable/equatable.dart';

/// The aspect ratio of a live frame, width over height in sensor
/// orientation.
///
/// Delivered frames are in the sensor's orientation, like every streamed
/// frame, and `DuetStreamFrame.rotationDegrees` turns them upright. So
/// [sixteenByNine] on a phone held upright shows as a 9:16 picture after
/// that rotation.
final class DuetLiveAspectRatio extends Equatable {
  /// A free ratio, given as width over height.
  const factory DuetLiveAspectRatio.free(double widthOverHeight) =
      DuetLiveAspectRatio._;

  const DuetLiveAspectRatio._(this.widthOverHeight)
    : assert(
        widthOverHeight == null || widthOverHeight > 0,
        'widthOverHeight must be positive',
      );

  /// The fixed 4:3 ratio.
  static const fourByThree = DuetLiveAspectRatio._(4 / 3);

  /// The fixed 16:9 ratio.
  static const sixteenByNine = DuetLiveAspectRatio._(16 / 9);

  /// The fixed 1:1 ratio.
  static const square = DuetLiveAspectRatio._(1);

  /// The sensor's native ratio: the camera output is not cropped.
  ///
  /// On Android the live stream uses an output in the sensor's
  /// active-array ratio (4:3 on most phones). On iOS and macOS it is the
  /// ratio of the capture session's output.
  static const sensor = DuetLiveAspectRatio._(null);

  /// Width over height, or null for [sensor].
  final double? widthOverHeight;

  /// Whether this is [sensor], which keeps the camera output uncropped.
  bool get isSensor => widthOverHeight == null;

  @override
  List<Object?> get props => [widthOverHeight];
}
