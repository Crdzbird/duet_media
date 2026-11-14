import 'package:duet_media/duet_media.dart';
import 'package:material_ui/material_ui.dart';

/// Live view of the detection-triggered JPEG stream: most recent frame
/// plus a running count, proving frames are crossing the channel.
class StreamThumbnail extends StatelessWidget {
  const StreamThumbnail({
    required this.frame,
    required this.frameCount,
    required this.rotationDegrees,
    this.caption,
    super.key,
  });

  final DuetStreamFrame frame;
  final int frameCount;

  /// Display-rotation-compensated rotation for upright rendering.
  final int rotationDegrees;

  /// Identifies the source camera when several streams run at once.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    // Fully bounded: a Positioned child gets unbounded constraints, so the
    // thumbnail sizes itself explicitly rather than relying on the image.
    return Container(
      width: 120,
      height: 140,
      decoration: BoxDecoration(
        border: Border.all(color: Colors.greenAccent),
        borderRadius: BorderRadius.circular(4),
        color: Colors.black87,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Column(
          children: [
            Expanded(
              child: RotatedBox(
                quarterTurns: rotationDegrees ~/ 90,
                child: Image.memory(
                  frame.jpegBytes,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
            Container(
              color: Colors.black54,
              padding: const EdgeInsets.symmetric(vertical: 2),
              alignment: Alignment.center,
              child: Text(
                caption != null
                    ? 'LIVE $frameCount · $caption'
                    : 'LIVE $frameCount',
                style: const TextStyle(fontSize: 10, color: Colors.greenAccent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StatusBar extends StatelessWidget {
  const StatusBar({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: Colors.black26,
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodySmall,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class DualModeToggle extends StatelessWidget {
  const DualModeToggle({
    required this.isDualMode,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final bool isDualMode;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Dual',
          style: TextStyle(
            color: enabled ? null : Colors.white38,
          ),
        ),
        Switch(
          value: isDualMode,
          onChanged: enabled ? onChanged : null,
        ),
      ],
    );
  }
}

class ControlButton extends StatelessWidget {
  const ControlButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: onPressed,
          icon: Icon(icon, color: color),
          iconSize: 32,
        ),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}
