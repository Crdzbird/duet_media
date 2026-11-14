// The plugin options the main screen has no room for.
//
// The home page covers the common path — init, preview, record, photo,
// flash, zoom, flip. Everything below it was reachable in the API but
// not in this app, which made a chunk of the plugin effectively
// undemonstrated: streaming had its config hardcoded, and auto-capture,
// torch, focus/exposure locking, analysis suspension and model
// hot-swapping had no UI at all.
//
// Kept in one scrollable sheet rather than added to the control row: the
// row is for things you reach for while filming, this is for things you
// set up once.
import 'package:duet_media/duet_media.dart';
import 'package:material_ui/material_ui.dart';

/// Streaming knobs, held by the home page so they survive the sheet
/// being dismissed and reopened.
class StreamOptions {
  /// Creates the default streaming configuration.
  StreamOptions();

  /// Which camera(s) to stream. `both` is dual-mode only; frames are
  /// tagged with `DuetStreamFrame.cameraId` so they can be told apart.
  DuetDetectionCamera camera = DuetDetectionCamera.both;

  /// Target frames per second, capped by the analysis frame rate.
  int fps = 5;

  /// JPEG quality, 1–100.
  int jpegQuality = 70;

  /// Longest-side cap in pixels.
  int maxWidth = 640;

  /// Auto-stop window; null streams until `stopStreaming`.
  Duration? duration;

  /// The config these options describe.
  DuetStreamConfig toConfig() => DuetStreamConfig(
    camera: camera,
    fps: fps,
    jpegQuality: jpegQuality,
    maxWidth: maxWidth,
    duration: duration,
  );

  /// One-line summary for the sheet's header.
  String get summary =>
      '${camera.name} · ${fps}fps · q$jpegQuality · ${maxWidth}px · '
      '${duration == null ? "until stopped" : "${duration!.inSeconds}s"}';
}

/// Auto-capture mode the sheet offers.
enum AutoCaptureMode {
  /// A photo every fixed interval.
  timed,

  /// A photo every N analyzed frames.
  frameInterval,
}

/// Shows the options sheet.
Future<void> showOptionsSheet({
  required BuildContext context,
  required DuetCameraController controller,
  required StreamOptions stream,
  required VoidCallback onStreamOptionsChanged,
  required Future<void> Function(String) onStatus,
  required Future<String> Function() modelPath,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.75,
    maxChildSize: 0.95,
    builder: (context, scrollController) => _OptionsSheet(
      controller: controller,
      stream: stream,
      onStreamOptionsChanged: onStreamOptionsChanged,
      onStatus: onStatus,
      modelPath: modelPath,
      scrollController: scrollController,
    ),
  ),
);

class _OptionsSheet extends StatefulWidget {
  const _OptionsSheet({
    required this.controller,
    required this.stream,
    required this.onStreamOptionsChanged,
    required this.onStatus,
    required this.modelPath,
    required this.scrollController,
  });

  final DuetCameraController controller;
  final StreamOptions stream;
  final VoidCallback onStreamOptionsChanged;
  final Future<void> Function(String) onStatus;
  final Future<String> Function() modelPath;
  final ScrollController scrollController;

  @override
  State<_OptionsSheet> createState() => _OptionsSheetState();
}

class _OptionsSheetState extends State<_OptionsSheet> {
  // Local UI state for the controls that have no listenable of their own.
  AutoCaptureMode _autoMode = AutoCaptureMode.timed;
  int _autoIntervalSeconds = 5;
  int _autoFrameCount = 30;
  bool _autoCaptureOn = false;
  bool _torchOn = false;
  bool _focusLocked = false;
  bool _exposureLocked = false;
  bool _analysisSuspended = false;
  int _recordForSeconds = 5;

  DuetCameraController get _c => widget.controller;

  /// Whether the running session actually owns two cameras.
  ///
  /// A dual session is the only one that can stream more than one, so it
  /// is what decides whether the `both` choice means anything.
  bool _isDualSession(DuetCameraValue value) =>
      value.textureIds?.secondary != null;

  /// Whether [v] is a stream target this session can honor.
  ///
  /// In a single-camera session only the active lens works — the native
  /// side refuses a mismatch with `stream_camera_unavailable` rather than
  /// streaming the wrong lens. `both` stays selectable because it is
  /// accepted everywhere; the label and note say what it actually does.
  bool _streamCameraEnabled(DuetDetectionCamera v, DuetCameraValue value) {
    if (!value.isPreviewing) return false;
    if (_isDualSession(value) || v == DuetDetectionCamera.both) return true;
    final lens = value.activeCamera?.lensDirection;
    if (lens == null) return true;
    return switch (v) {
      DuetDetectionCamera.back => lens == DuetLensDirection.back,
      DuetDetectionCamera.front => lens == DuetLensDirection.front,
      DuetDetectionCamera.both => true,
    };
  }

  /// Says why the disabled choices are disabled, in terms of this device
  /// rather than in the abstract.
  String _streamCameraExplanation(DuetCameraValue value) {
    if (!value.isPreviewing) return 'Start a preview to choose a target.';
    if (_isDualSession(value)) {
      return 'Dual session: `both` streams both cameras concurrently, '
          'and frames carry a cameraId to tell them apart.';
    }
    final lens = value.activeCamera?.lensDirection.name ?? 'active';
    final max = value.capabilities?.maxConcurrentCameras ?? 1;
    final why = max > 1
        ? 'This session opened one camera; initialize in dual mode to '
              'stream two.'
        : 'This device runs $max camera at a time '
              '(maxConcurrentCameras = $max), so a dual session is not '
              'available here at all.';
    return '*Single-camera session — `both` streams the $lens camera '
        'only, not two. $why';
  }

  Future<void> _run(String label, Future<void> Function() action) async {
    try {
      await action();
      await widget.onStatus(label);
    } on Object catch (e) {
      await widget.onStatus('$label failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DuetCameraValue>(
      valueListenable: _c,
      builder: (context, value, _) => ListView(
        controller: widget.scrollController,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Text('Options', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Everything the control row has no room for.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (!value.isPreviewing)
            const _Note('Most of these need a running preview.'),

          _Section('Streaming', subtitle: widget.stream.summary),
          // The whole DuetStreamConfig, not just the camera: fps and
          // quality are what decide whether streaming is cheap enough to
          // run alongside detection.
          //
          // The camera row is gated rather than offering all three
          // blindly. A single-camera session owns ONE camera, so:
          //   - the other lens is refused natively with
          //     `stream_camera_unavailable`, and
          //   - `both` is ACCEPTED but streams only the active camera,
          //     which looks like "both cameras is broken" when it is
          //     really "this session has one camera".
          // Only a dual session can stream two.
          _EnumChips<DuetDetectionCamera>(
            label: 'Camera',
            values: DuetDetectionCamera.values,
            selected: widget.stream.camera,
            nameOf: (v) =>
                v == DuetDetectionCamera.both && !_isDualSession(value)
                ? 'both*'
                : v.name,
            isEnabled: (v) => _streamCameraEnabled(v, value),
            onChanged: (v) => setState(() {
              widget.stream.camera = v;
              widget.onStreamOptionsChanged();
            }),
          ),
          _Note(_streamCameraExplanation(value)),
          _IntSlider(
            label: 'fps',
            value: widget.stream.fps,
            min: 1,
            max: 30,
            onChanged: (v) => setState(() {
              widget.stream.fps = v;
              widget.onStreamOptionsChanged();
            }),
          ),
          _IntSlider(
            label: 'JPEG quality',
            value: widget.stream.jpegQuality,
            min: 10,
            max: 100,
            onChanged: (v) => setState(() {
              widget.stream.jpegQuality = v;
              widget.onStreamOptionsChanged();
            }),
          ),
          _IntSlider(
            label: 'Max width (px)',
            value: widget.stream.maxWidth,
            min: 160,
            max: 1920,
            step: 160,
            onChanged: (v) => setState(() {
              widget.stream.maxWidth = v;
              widget.onStreamOptionsChanged();
            }),
          ),
          SwitchListTile(
            dense: true,
            value: widget.stream.duration != null,
            onChanged: (on) => setState(() {
              widget.stream.duration = on ? const Duration(seconds: 10) : null;
              widget.onStreamOptionsChanged();
            }),
            title: const Text('Auto-stop after 10 s'),
            subtitle: const Text('Off streams until you stop it'),
          ),
          _Note(
            value.isStreaming
                ? 'Streaming — changes apply on the next start.'
                : 'Start streaming from the main screen.',
          ),

          const _Section('Automatic photo capture'),
          _EnumChips<AutoCaptureMode>(
            label: 'Trigger',
            values: AutoCaptureMode.values,
            selected: _autoMode,
            nameOf: (v) =>
                v == AutoCaptureMode.timed ? 'every N sec' : 'every N frames',
            onChanged: (v) => setState(() => _autoMode = v),
          ),
          if (_autoMode == AutoCaptureMode.timed)
            _IntSlider(
              label: 'Interval (s)',
              value: _autoIntervalSeconds,
              min: 1,
              max: 60,
              onChanged: (v) => setState(() => _autoIntervalSeconds = v),
            )
          else
            _IntSlider(
              label: 'Frames',
              value: _autoFrameCount,
              min: 5,
              max: 300,
              step: 5,
              onChanged: (v) => setState(() => _autoFrameCount = v),
            ),
          FilledButton.tonalIcon(
            onPressed: !value.isPreviewing
                ? null
                : () async {
                    if (_autoCaptureOn) {
                      await _run(
                        'Auto-capture stopped',
                        _c.media.stopAutoCapture,
                      );
                    } else {
                      await _run(
                        'Auto-capture started',
                        () => _c.media.startAutoCapture(
                          _autoMode == AutoCaptureMode.timed
                              ? TimedPhotoCapture(
                                  interval: Duration(
                                    seconds: _autoIntervalSeconds,
                                  ),
                                )
                              : FrameIntervalPhotoCapture(
                                  frameCount: _autoFrameCount,
                                ),
                        ),
                      );
                    }
                    setState(() => _autoCaptureOn = !_autoCaptureOn);
                  },
            icon: Icon(_autoCaptureOn ? Icons.stop : Icons.burst_mode),
            label: Text(_autoCaptureOn ? 'Stop auto-capture' : 'Start'),
          ),
          const _Note(
            'Photos arrive on the same photoStream as manual ones.',
          ),

          const _Section('Recording'),
          _IntSlider(
            label: 'recordFor (s)',
            value: _recordForSeconds,
            min: 1,
            max: 30,
            onChanged: (v) => setState(() => _recordForSeconds = v),
          ),
          FilledButton.tonalIcon(
            // recordFor awaits the finished FILE, not just the stop ack —
            // the boilerplate this replaces was a hand-rolled Completer
            // over the event stream.
            onPressed: !value.isPreviewing || value.isRecording
                ? null
                : () => _run('Recorded', () async {
                    final video = await _c.media.recordFor(
                      Duration(seconds: _recordForSeconds),
                    );
                    await widget.onStatus(
                      'recordFor → ${video.filePath.split("/").last}',
                    );
                  }),
            icon: const Icon(Icons.timer),
            label: Text('Record for ${_recordForSeconds}s (awaits the file)'),
          ),

          const _Section('Camera controls'),
          SwitchListTile(
            dense: true,
            value: _torchOn,
            onChanged: !value.isPreviewing
                ? null
                : (on) async {
                    setState(() => _torchOn = on);
                    await _run(
                      on ? 'Torch on' : 'Torch off',
                      () => _c.setTorch(enabled: on),
                    );
                  },
            title: const Text('Torch'),
            subtitle: const Text('Continuous light, distinct from flash'),
          ),
          SwitchListTile(
            dense: true,
            value: _focusLocked,
            onChanged: !value.isPreviewing
                ? null
                : (on) async {
                    setState(() => _focusLocked = on);
                    await _run(
                      on ? 'Focus locked' : 'Focus auto',
                      () => _c.setFocusMode(
                        on ? DuetFocusMode.locked : DuetFocusMode.auto,
                      ),
                    );
                  },
            title: const Text('Lock focus'),
            subtitle: const Text('Holds the current lens position'),
          ),
          SwitchListTile(
            dense: true,
            value: _exposureLocked,
            onChanged: !value.isPreviewing
                ? null
                : (on) async {
                    setState(() => _exposureLocked = on);
                    await _run(
                      on ? 'Exposure locked' : 'Exposure auto',
                      () => _c.setExposureMode(
                        on ? DuetExposureMode.locked : DuetExposureMode.auto,
                      ),
                    );
                  },
            title: const Text('Lock exposure'),
            subtitle: const Text('Freezes AE at its current values'),
          ),

          const _Section('Analysis'),
          SwitchListTile(
            dense: true,
            value: _analysisSuspended,
            onChanged: !value.isAnalyzing
                ? null
                : (on) async {
                    setState(() => _analysisSuspended = on);
                    await _run(
                      on ? 'Analysis suspended' : 'Analysis resumed',
                      () => _c.media.setAnalysisSuspended(suspended: on),
                    );
                  },
            title: const Text('Suspend analysis'),
            subtitle: const Text(
              'Stops the work, keeps the model loaded — resuming is free',
            ),
          ),
          FilledButton.tonalIcon(
            // Hot-swap: the running analyzer keeps its session, and a
            // failed load leaves the previous model running.
            onPressed: !value.isAnalyzing
                ? null
                : () => _run('Model swapped', () async {
                    final path = await widget.modelPath();
                    await _c.setDetectionModel(path);
                  }),
            icon: const Icon(Icons.swap_horiz),
            label: const Text('Hot-swap detection model'),
          ),
          const _Note(
            'Both need analysis running. Suspend/resume keeps the model '
            'in memory; the swap replaces it without dropping the session.',
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, {this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        if (subtitle != null)
          Text(
            subtitle!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
            ),
          ),
      ],
    ),
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );
}

class _EnumChips<T> extends StatelessWidget {
  const _EnumChips({
    required this.label,
    required this.values,
    required this.selected,
    required this.nameOf,
    required this.onChanged,
    this.isEnabled,
  });

  final String label;
  final List<T> values;
  final T selected;
  final String Function(T) nameOf;
  final ValueChanged<T> onChanged;

  /// Choices this context cannot honor are shown disabled rather than
  /// hidden — the point is that the option exists and why it is
  /// unavailable here.
  final bool Function(T)? isEnabled;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 110, child: Text(label)),
      Expanded(
        child: Wrap(
          spacing: 6,
          children: [
            for (final v in values)
              ChoiceChip(
                label: Text(nameOf(v)),
                selected: v == selected,
                onSelected: (isEnabled?.call(v) ?? true)
                    ? (_) => onChanged(v)
                    : null,
              ),
          ],
        ),
      ),
    ],
  );
}

class _IntSlider extends StatelessWidget {
  const _IntSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(width: 110, child: Text(label)),
      Expanded(
        child: Slider(
          value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: ((max - min) / step).round(),
          label: '$value',
          onChanged: (v) => onChanged(v.round()),
        ),
      ),
      SizedBox(
        width: 46,
        child: Text('$value', textAlign: TextAlign.end),
      ),
    ],
  );
}
