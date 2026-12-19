import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';

/// Says why there is no camera, and tries again on a tap.
final class CameraProblem extends StatelessWidget {
  /// Creates the message for [error].
  const factory CameraProblem({
    required Object error,
    required VoidCallback onRetry,
    Key? key,
  }) = CameraProblem._;

  const CameraProblem._({
    required this.error,
    required this.onRetry,
    super.key,
  });

  /// What went wrong.
  final Object error;

  /// Opens the camera again.
  final VoidCallback onRetry;

  String get _message => switch (error) {
    PlatformException(code: DuetErrorCode.permissionDenied) =>
      'This app may not use the camera. Allow it in the settings, then tap '
          'to try again.',
    StateError(:final message) => message,
    _ => 'The camera could not be opened. Tap to try again.',
  };

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onRetry,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_message, textAlign: TextAlign.center),
        ),
      ),
    ),
  );
}
