/// Why a camera was lost or refused, carried by `CameraUnavailable`.
///
/// The names are the wire values the native sessions send, so a reason a
/// newer native version introduces arrives as [unknown] on an older Dart
/// layer instead of failing.
enum DuetCameraLossReason {
  /// Android `StateCallback.onDisconnected`: the camera was taken by a
  /// higher-priority client (face unlock opening the front camera on
  /// every wake, for example) or physically removed. Wait for
  /// `CameraAvailable`, then reopen.
  disconnected,

  /// Another client holds the camera (Android `ERROR_CAMERA_IN_USE`, iOS
  /// `videoDeviceInUseByAnotherClient` or
  /// `audioDeviceInUseByAnotherClient`). Wait for `CameraAvailable`.
  inUse,

  /// Too many cameras are open across the system (Android
  /// `ERROR_MAX_CAMERAS_IN_USE`). Wait for `CameraAvailable`.
  maxCamerasInUse,

  /// The system refused the camera by policy (Android
  /// `ERROR_CAMERA_DISABLED`): the app is not visible (keyguard, screen
  /// saver) and holds no camera foreground service, a device policy
  /// disables the camera, or sensor privacy is on. Reopen once the app is
  /// visible again.
  disabled,

  /// The camera is unavailable while the app is in the background or
  /// shares the screen with other apps (iOS). iOS resumes the session by
  /// itself when the interruption ends.
  notAvailableInBackground,

  /// The system stopped the camera under thermal or power pressure (iOS).
  systemPressure,

  /// The camera device hit a fatal error (Android `ERROR_CAMERA_DEVICE`).
  deviceError,

  /// The camera service hit a fatal error (Android
  /// `ERROR_CAMERA_SERVICE`); the device may need a restart.
  serviceError,

  /// The camera permission was revoked or never granted.
  permissionDenied,

  /// A reason this version of the Dart layer does not know.
  unknown;

  /// Parses a wire value, mapping null and unknown values to [unknown].
  static DuetCameraLossReason fromWire(String? value) =>
      _byName[value] ?? DuetCameraLossReason.unknown;

  static final Map<String, DuetCameraLossReason> _byName = DuetCameraLossReason
      .values
      .asNameMap();

  /// Whether another client holds the camera, so it comes back on its own
  /// and the platform reports `CameraAvailable` when it does.
  bool get isContention => switch (this) {
    disconnected || inUse || maxCamerasInUse => true,
    _ => false,
  };
}
