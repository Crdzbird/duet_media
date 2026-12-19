import 'dart:async';

import 'package:duet_media/src/controller/duet_camera_value.dart';
import 'package:duet_media/src/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, mustCallSuper;

/// Keeps the value of a camera up to date with what native code reports.
abstract class ControllerBase extends ValueNotifier<DuetCameraValue> {
  /// Creates the base with the values of a camera that is not open.
  ControllerBase() : super(const DuetCameraValue.uninitialized());

  /// The wrapped facade. Its streams stay usable next to the controller.
  DuetMedia get media;

  final List<StreamSubscription<void>> _subscriptions = [];
  bool _isDisposed = false;

  /// Changes the value with [transform], unless the controller is disposed.
  void update(DuetCameraValue Function(DuetCameraValue value) transform) {
    if (_isDisposed) return;
    value = transform(value);
  }

  /// Follows the streams of the platform. Does nothing when it already does.
  ///
  /// The rotation may have been reported before anybody listened, so the last
  /// one is read first.
  void listen() {
    if (_subscriptions.isNotEmpty) return;
    final rotation = media.deviceRotation;
    if (rotation != null) _onRotation(rotation);
    _subscriptions.addAll([
      media.stateStream.listen(onState),
      media.captureEventStream.listen(_onCaptureEvent),
      media.deviceRotationStream.listen(_onRotation),
    ]);
  }

  /// Takes over the new state of the session.
  @mustCallSuper
  void onState(DuetRecordingState state) =>
      update((v) => v.copyWith(state: state));

  void _onRotation(int degrees) =>
      update((v) => v.copyWith(deviceRotationDegrees: degrees));

  void _onCaptureEvent(DuetCaptureEvent event) => update(
    (v) => switch (event) {
      CaptureError() => v.copyWith(lastError: event),
      CaptureInfo() => v.copyWith(lastInfo: event),
      PhotoCaptured(:final filePath) => v.copyWith(lastPhotoPath: filePath),
      VideoFileReady(:final filePath) => v.copyWith(
        lastVideoPath: filePath,
        lastVideo: event,
      ),
      StateChanged() => v,
    },
  );

  /// Clears [DuetCameraValue.lastError].
  void clearError() => update((v) => v.copyWith(lastError: null));

  /// Tears the session down and resets [value]. The controller cannot be
  /// reused afterwards (create a new one), matching [ValueNotifier]'s
  /// dispose contract.
  @override
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    try {
      await media.dispose();
    } finally {
      super.dispose();
    }
  }
}
