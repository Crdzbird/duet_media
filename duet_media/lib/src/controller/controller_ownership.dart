import 'package:duet_media/src/controller/duet_camera_value.dart';
import 'package:duet_media/src/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, internal;

/// Knows which controller the camera belongs to.
///
/// There is one native session for the whole app. Without this, a screen that
/// closes would close the camera of the screen that replaced it.
abstract class ControllerOwnership extends ValueNotifier<DuetCameraValue> {
  /// Creates the base with the values of a camera that is not open.
  ControllerOwnership() : super(const DuetCameraValue.uninitialized());

  static ControllerOwnership? _owner;

  bool _isDisposed = false;
  bool _hasOpened = false;

  /// The wrapped facade. Its streams stay usable next to the controller.
  DuetMedia get media;

  /// Whether this was disposed.
  @internal
  bool get isDisposed => _isDisposed;

  /// Whether another controller has opened the camera after this one.
  @internal
  bool get isReplaced => _hasOpened && _owner != this;

  /// Whether this was replaced, and the camera is free again.
  @internal
  bool get isLeftBehind => !_isDisposed && isReplaced && _owner == null;

  /// Makes this the controller whose session is open.
  @internal
  void takeCamera() {
    if (_isDisposed) throw StateError('This camera controller is disposed');
    _hasOpened = true;
    _owner = this;
  }

  /// Ends the use of this controller, and returns whether the session is its
  /// own to close.
  @internal
  bool giveUpCamera() {
    final closes = _owner == this || _hasUnownedSession;
    _isDisposed = true;
    if (_owner == this) _owner = null;
    return closes;
  }

  /// Whether an app that only used [media] left a session open.
  bool get _hasUnownedSession =>
      !_hasOpened && _owner == null && media.state is! DuetUninitialized;

  /// Closes the session if this was disposed while it opened.
  @internal
  Future<void> closeIfDisposed() async {
    if (!_isDisposed) return;
    if (_owner == null) await media.dispose();
    throw StateError('The camera controller was disposed while it opened');
  }
}
