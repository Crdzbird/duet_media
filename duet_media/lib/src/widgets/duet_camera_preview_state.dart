import 'dart:async';

import 'package:duet_media/src/widgets/duet_camera_preview.dart';
import 'package:duet_media/src/widgets/focus_ring_display.dart';
import 'package:duet_media/src/widgets/long_press_detector.dart';
import 'package:duet_media/src/widgets/preview_focus.dart';
import 'package:duet_media/src/widgets/preview_frame.dart';
import 'package:duet_media/src/widgets/preview_layers.dart';
import 'package:duet_media/src/widgets/preview_source.dart';
import 'package:duet_media/src/widgets/preview_zoom.dart';
import 'package:flutter/widgets.dart';

/// Connects the gestures of a [DuetCameraPreview] to its camera.
final class DuetCameraPreviewState extends State<DuetCameraPreview>
    with SingleTickerProviderStateMixin {
  late final FocusRingDisplay _ring;
  late final PreviewFocus _focus;
  late final PreviewZoom _zoom;
  late final LongPressDetector _longPress;
  Size _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _ring = FocusRingDisplay(vsync: this, onChanged: () => setState(() {}));
    _focus = PreviewFocus(preview: this, onAim: _ring.showAt);
    _zoom = PreviewZoom(preview: this);
    _longPress = LongPressDetector(
      onLongPress: (position) => unawaited(_lockAt(position)),
    );
  }

  @override
  void didUpdateWidget(DuetCameraPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.drivesSameCameraAs(oldWidget)) return;
    _focus.forgetLock();
  }

  @override
  void dispose() {
    _longPress.dispose();
    _ring.dispose();
    super.dispose();
  }

  Future<void> _onTapUp(TapUpDetails details) async {
    if (_longPress.claimTap()) return;
    if (!widget.enableTapToFocus) return await _focus.unlock();
    await _focus.focusAt(details.localPosition, _size);
  }

  /// Builds again, because a tap has to end the lock.
  Future<void> _lockAt(Offset position) async {
    await _focus.lockAt(position, _size);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final textureId = widget.textureId;
    if (textureId == null) return const SizedBox.shrink();
    return PreviewFrame(
      fit: widget.fit,
      aspectRatio: widget.aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _size = constraints.biggest;
          return Listener(
            onPointerDown: (event) => _longPress.onPointerDown(
              event,
              isEnabled: widget.enableLongPressLock,
            ),
            onPointerMove: _longPress.onPointerMove,
            onPointerUp: _longPress.onPointerEnd,
            onPointerCancel: _longPress.onPointerEnd,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: widget.enablePinchZoom ? _zoom.onScaleStart : null,
              onScaleUpdate: widget.enablePinchZoom
                  ? _zoom.onScaleUpdate
                  : null,
              onDoubleTap: widget.doubleTapResetsZoom ? _zoom.reset : null,
              onTapUp: widget.enableTapToFocus || _focus.isLocked
                  ? _onTapUp
                  : null,
              child: PreviewLayers(
                preview: widget,
                textureId: textureId,
                ring: _ring,
              ),
            ),
          );
        },
      ),
    );
  }
}
