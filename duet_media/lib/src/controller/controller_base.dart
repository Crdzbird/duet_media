import 'dart:async';

import 'package:duet_media/src/controller/controller_ownership.dart';
import 'package:duet_media/src/controller/duet_camera_value.dart';
import 'package:duet_media/src/controller/preview_resize.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/foundation.dart' show mustCallSuper;

/// Keeps the value of a camera up to date with what native code reports.
abstract class ControllerBase extends ControllerOwnership {
  final List<StreamSubscription<void>> _subscriptions = [];

  /// Changes the value with [transform], unless the controller is disposed.
  void update(DuetCameraValue Function(DuetCameraValue value) transform) {
    if (isDisposed) return;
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
      CaptureInfo() => v.copyWith(
        lastInfo: event,
        textureIds: v.texturesAfter(event),
      ),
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

  /// Closes the session, unless another controller has opened one since. This
  /// controller cannot be used again.
  @override
  Future<void> dispose() async {
    if (isDisposed) return;
    final closes = giveUpCamera();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    try {
      if (closes) await media.dispose();
    } finally {
      super.dispose();
    }
  }
}
