import 'dart:async';

import 'package:duet_media/src/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetExposureMode, DuetFocusMode, DuetTextureIds;
import 'package:flutter/gestures.dart' show kLongPressTimeout, kTouchSlop;
import 'package:flutter/material.dart';

/// Which camera of a [DuetTextureIds] pair a [DuetCameraPreview] renders.
enum DuetPreviewCamera {
  /// The primary camera (the only camera in single mode).
  primary,

  /// The secondary camera of a dual session.
  secondary,
}

/// Interactive live preview for a duet_media camera.
///
/// Wraps the raw [Texture] with everything an interactive viewfinder needs:
///
/// * orientation correction from [DuetTextureIds] (overridable via
///   [rotationDegrees], e.g. to follow `deviceRotationStream`);
/// * optional horizontal mirroring for front cameras ([mirror]);
/// * pinch-to-zoom with latest-wins coalescing, so a fast pinch never
///   queues stale zoom commands behind the platform channel;
/// * tap-to-focus (and optionally tap-to-expose) with an animated focus
///   ring, sending coordinates in the plugin's normalized upright-preview
///   space;
/// * double-tap to reset zoom.
///
/// The widget is layout-neutral: it sizes itself to the camera's aspect
/// ratio inside whatever constraints it is given. Stack overlays (controls,
/// detection boxes) on top of it with [overlay].
class DuetCameraPreview extends StatefulWidget {
  /// Creates an interactive camera preview.
  const DuetCameraPreview({
    required this.media,
    required this.textureIds,
    this.camera = DuetPreviewCamera.primary,
    this.cameraId,
    this.rotationDegrees,
    this.mirror = false,
    this.enablePinchZoom = true,
    this.enableTapToFocus = true,
    this.tapAlsoSetsExposure = true,
    this.doubleTapResetsZoom = true,
    this.enableLongPressLock = true,
    this.maxZoom = 8.0,
    this.overlay,
    this.onZoomChanged,
    this.onFocusPointSet,
    this.onLockChanged,
    super.key,
  });

  /// The plugin instance the gestures drive.
  final DuetMedia media;

  /// Texture ids returned by [DuetMedia.initialize].
  final DuetTextureIds textureIds;

  /// Which texture of [textureIds] to render.
  final DuetPreviewCamera camera;

  /// Platform camera id passed to zoom/focus calls. Defaults to null
  /// (primary) — set it when rendering the secondary camera of a dual
  /// session so gestures reach the right lens.
  final String? cameraId;

  /// Clockwise display rotation override in degrees (0/90/180/270). When
  /// null, the orientation reported by [textureIds] for [camera] is used.
  final int? rotationDegrees;

  /// Mirrors the preview horizontally (conventional for front cameras).
  /// Focus/exposure tap coordinates are un-mirrored before they are sent,
  /// so the lens focuses on what the user actually tapped.
  final bool mirror;

  /// Enables pinch-to-zoom.
  final bool enablePinchZoom;

  /// Enables tap-to-focus.
  final bool enableTapToFocus;

  /// When tap-to-focus is enabled, also moves the exposure metering point
  /// to the tapped position.
  final bool tapAlsoSetsExposure;

  /// Enables double-tap to reset zoom to 1.0.
  final bool doubleTapResetsZoom;

  /// Enables long-press to lock focus and exposure at the pressed point
  /// (the classic viewfinder AE/AF lock). While locked, the next tap
  /// releases the lock and resumes continuous auto modes.
  final bool enableLongPressLock;

  /// Upper bound for the pinch zoom level (the platform additionally
  /// clamps to the camera's real range).
  final double maxZoom;

  /// Optional widget stacked over the preview (inside the rotation, so it
  /// shares the upright-preview coordinate space — ideal for detection
  /// overlays and grid lines).
  final Widget? overlay;

  /// Called whenever the pinch gesture changes the zoom level.
  final ValueChanged<double>? onZoomChanged;

  /// Called with the normalized upright-preview coordinates sent to the
  /// platform after a focus tap.
  final ValueChanged<Offset>? onFocusPointSet;

  /// Called when the long-press AE/AF lock engages (true) or releases
  /// (false) — e.g. to show an "AE/AF LOCK" badge.
  final ValueChanged<bool>? onLockChanged;

  @override
  State<DuetCameraPreview> createState() => _DuetCameraPreviewState();
}

class _DuetCameraPreviewState extends State<DuetCameraPreview>
    with SingleTickerProviderStateMixin {
  double _zoom = 1;
  double _baseZoom = 1;

  // Latest-wins coalescing: at most one setZoom call is ever in flight;
  // while it runs, newer values overwrite _pendingZoom instead of queuing
  // a channel call each. This is what keeps a fast pinch from rubber-band
  // lagging behind a backlog of stale zoom commands.
  bool _zoomInFlight = false;
  double? _pendingZoom;
  double _lastSentZoom = 1;

  Offset? _focusRingPosition;
  // Long-press AE/AF lock (F1.3): engaged by the manual long-press below,
  // released by the next tap (which then re-runs normal tap-to-focus).
  //
  // The long-press is detected with a raw [Listener] instead of a
  // GestureDetector long-press callback: a long-press recognizer competes
  // in the gesture arena and steals the first pointer from a starting
  // pinch, halving the scale gesture. The Listener sees every pointer
  // event without entering the arena, so pinch/tap behavior is untouched.
  bool _aeAfLocked = false;
  int _downPointers = 0;
  Timer? _longPressTimer;
  Offset? _pressOrigin;
  Size _lastLayoutSize = Size.zero;
  // A long-press that fired swallows the tap-up that ends the same press
  // (a tap recognizer has no maximum duration, and that tap would
  // immediately release the lock the press just engaged).
  bool _suppressNextTap = false;
  // Created in initState — a `late final` initialized on first use would be
  // *created* inside dispose() when no tap ever happened, which crashes the
  // ticker provider's TickerMode lookup during unmount.
  late final AnimationController _focusRing;
  Timer? _focusRingFadeOut;

  @override
  void initState() {
    super.initState();
    _focusRing = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
  }

  bool get _isPrimary => widget.camera == DuetPreviewCamera.primary;

  int get _rotationDegrees =>
      widget.rotationDegrees ??
      (_isPrimary
          ? widget.textureIds.primaryOrientation
          : widget.textureIds.secondaryOrientation);

  double get _aspectRatio => _isPrimary
      ? widget.textureIds.primaryAspectRatio
      : widget.textureIds.secondaryAspectRatio;

  int? get _textureId =>
      _isPrimary ? widget.textureIds.primary : widget.textureIds.secondary;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    _focusRingFadeOut?.cancel();
    _focusRing.dispose();
    super.dispose();
  }

  Future<void> _sendZoom(double zoom) async {
    if (_zoomInFlight) {
      _pendingZoom = zoom;
      return;
    }
    _zoomInFlight = true;
    try {
      await widget.media.setZoom(zoom, cameraId: widget.cameraId);
      _lastSentZoom = zoom;
    } on Exception {
      // Zoom is cosmetic; a rejected call must not break the gesture.
    } finally {
      _zoomInFlight = false;
      final pending = _pendingZoom;
      _pendingZoom = null;
      if (pending != null && (pending - _lastSentZoom).abs() > 0.001) {
        unawaited(_sendZoom(pending));
      }
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    _baseZoom = _zoom;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    // A one-finger pan reports scale 1.0 the whole way; ignore it.
    if (details.pointerCount < 2) return;
    final zoom = (_baseZoom * details.scale).clamp(1.0, widget.maxZoom);
    if ((zoom - _zoom).abs() < 0.001) return;
    setState(() => _zoom = zoom);
    widget.onZoomChanged?.call(zoom);
    unawaited(_sendZoom(zoom));
  }

  Future<void> _onDoubleTap() async {
    if (_zoom == 1.0) return;
    setState(() => _zoom = 1.0);
    widget.onZoomChanged?.call(1);
    await _sendZoom(1);
  }

  /// Converts a local gesture position to the platform's normalized
  /// un-mirrored upright-preview coordinates.
  Offset _normalizedPoint(Offset local, Size size) {
    var x = (local.dx / size.width).clamp(0.0, 1.0);
    final y = (local.dy / size.height).clamp(0.0, 1.0);
    // The gesture surface shows the mirrored image; the platform expects
    // un-mirrored upright-preview coordinates.
    if (widget.mirror) x = 1.0 - x;
    return Offset(x, y);
  }

  void _showFocusRing(Offset local) {
    _focusRingFadeOut?.cancel();
    setState(() => _focusRingPosition = local);
    unawaited(_focusRing.forward(from: 0));
    _focusRingFadeOut = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusRingPosition = null);
    });
  }

  Future<void> _setLocked(bool locked) async {
    _aeAfLocked = locked;
    widget.onLockChanged?.call(locked);
    final focus = locked ? DuetFocusMode.locked : DuetFocusMode.auto;
    final exposure = locked ? DuetExposureMode.locked : DuetExposureMode.auto;
    await widget.media.setFocusMode(focus, cameraId: widget.cameraId);
    await widget.media.setExposureMode(exposure, cameraId: widget.cameraId);
  }

  void _onPointerDown(PointerDownEvent event) {
    _downPointers++;
    // A stale suppress flag (the long-press's own tap-up never fired,
    // e.g. absorbed by the double-tap deadline) must not eat this new
    // press's tap.
    if (_downPointers == 1) _suppressNextTap = false;
    if (!widget.enableLongPressLock || _downPointers != 1) {
      // A second finger means a pinch - never a long-press.
      _longPressTimer?.cancel();
      return;
    }
    _pressOrigin = event.localPosition;
    _longPressTimer?.cancel();
    _longPressTimer = Timer(kLongPressTimeout, () {
      final origin = _pressOrigin;
      if (!mounted || origin == null || _downPointers != 1) return;
      _suppressNextTap = true;
      unawaited(_onLongPress(origin, _lastLayoutSize));
    });
  }

  void _onPointerMove(PointerMoveEvent event) {
    // Movement past touch slop is a drag/pinch, not a long-press.
    final origin = _pressOrigin;
    if (origin != null &&
        (event.localPosition - origin).distance > kTouchSlop) {
      _longPressTimer?.cancel();
    }
  }

  void _onPointerEnd(PointerEvent event) {
    _downPointers = (_downPointers - 1).clamp(0, 8);
    _longPressTimer?.cancel();
    _pressOrigin = null;
  }

  /// Long-press: focus + expose on the pressed point, then lock both
  /// there (the classic viewfinder AE/AF lock).
  Future<void> _onLongPress(Offset local, Size size) async {
    if (size.width <= 0 || size.height <= 0) return;
    final point = _normalizedPoint(local, size);
    _showFocusRing(local);
    try {
      await widget.media.setFocusPoint(point, cameraId: widget.cameraId);
      await widget.media.setExposurePoint(point, cameraId: widget.cameraId);
      await _setLocked(true);
      widget.onFocusPointSet?.call(point);
    } on Exception {
      // Best-effort, like tap-to-focus.
    }
  }

  Future<void> _onTapUp(TapUpDetails details, Size size) async {
    if (_suppressNextTap) {
      _suppressNextTap = false;
      return;
    }
    if (size.width <= 0 || size.height <= 0) return;
    final local = details.localPosition;
    final point = _normalizedPoint(local, size);
    _showFocusRing(local);

    try {
      // A tap while AE/AF-locked releases the lock first, then focuses
      // normally — one gesture to get back to continuous auto.
      if (_aeAfLocked) await _setLocked(false);
      await widget.media.setFocusPoint(point, cameraId: widget.cameraId);
      if (widget.tapAlsoSetsExposure) {
        await widget.media.setExposurePoint(point, cameraId: widget.cameraId);
      }
      widget.onFocusPointSet?.call(point);
    } on Exception {
      // Focus taps are best-effort; surfacing per-tap errors would just
      // spam UIs on devices without focus support.
    }
  }

  @override
  Widget build(BuildContext context) {
    final textureId = _textureId;
    if (textureId == null) {
      // Secondary requested on a single-camera session.
      return const SizedBox.shrink();
    }

    Widget preview = Texture(textureId: textureId);

    final quarterTurns = (_rotationDegrees ~/ 90) % 4;
    if (widget.overlay != null) {
      // Overlays live inside the rotation so their coordinate space is the
      // upright preview — the same space detection boxes are reported in.
      preview = Stack(
        fit: StackFit.expand,
        children: [preview, widget.overlay!],
      );
    }
    if (quarterTurns != 0) {
      preview = RotatedBox(quarterTurns: quarterTurns, child: preview);
    }
    if (widget.mirror) {
      preview = Transform.flip(flipX: true, child: preview);
    }

    return AspectRatio(
      aspectRatio: _aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          _lastLayoutSize = size;
          return Listener(
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerEnd,
            onPointerCancel: _onPointerEnd,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: widget.enablePinchZoom ? _onScaleStart : null,
              onScaleUpdate: widget.enablePinchZoom ? _onScaleUpdate : null,
              onDoubleTap: widget.doubleTapResetsZoom ? _onDoubleTap : null,
              onTapUp: widget.enableTapToFocus
                  ? (details) => _onTapUp(details, size)
                  : null,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  preview,
                  if (_focusRingPosition != null)
                    _FocusRing(
                      position: _focusRingPosition!,
                      animation: _focusRing,
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The animated ring shown where the user tapped to focus.
class _FocusRing extends StatelessWidget {
  const _FocusRing({required this.position, required this.animation});

  final Offset position;
  final Animation<double> animation;

  static const double _size = 72;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: position.dx - _size / 2,
      top: position.dy - _size / 2,
      width: _size,
      height: _size,
      child: IgnorePointer(
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.4, end: 1).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          ),
          child: FadeTransition(
            opacity: Tween<double>(begin: 0, end: 1).animate(animation),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [
                  BoxShadow(color: Colors.black26, blurRadius: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
