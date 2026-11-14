import 'dart:async';

import 'package:duet_media/src/duet_media.dart';
import 'package:duet_media/src/extensions/duet_recording_state_checks.dart';
import 'package:duet_media/src/incidents/duet_incident.dart';
import 'package:duet_media/src/incidents/incident_draft.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

/// Groups detections and the media they triggered into [DuetIncident]s.
///
/// An incident opens on the first detection and closes after [quietPeriod]
/// without one, or later if a recording is still running. Photos and
/// recordings that arrive while it is open are attached, manual ones too:
/// the platform does not say which trigger produced a file.
///
/// ```dart
/// final recorder = DuetIncidentRecorder(media: controller.media)..start();
/// recorder.incidents.listen(store.save);
/// ```
final class DuetIncidentRecorder {
  /// Creates a recorder over [media]. Call [start] to begin listening.
  factory DuetIncidentRecorder({
    required DuetMedia media,
    Duration quietPeriod,
    DateTime Function() clock,
  }) = DuetIncidentRecorder._;

  DuetIncidentRecorder._({
    required this.media,
    this.quietPeriod = const Duration(seconds: 5),
    this.clock = DateTime.now,
  });

  /// The facade whose streams are grouped.
  final DuetMedia media;

  /// How long without a detection before an incident closes.
  final Duration quietPeriod;

  /// Time source, replaceable in tests.
  final DateTime Function() clock;

  final StreamController<DuetIncident> _incidents =
      StreamController<DuetIncident>.broadcast();
  final List<StreamSubscription<void>> _subscriptions = [];
  IncidentDraft? _draft;
  Timer? _quiet;
  bool _graceOwed = false;

  /// Closed incidents, one event each.
  Stream<DuetIncident> get incidents => _incidents.stream;

  /// Whether an incident is currently open.
  bool get isOpen => _draft != null;

  /// Starts listening. Idempotent.
  void start() {
    if (_subscriptions.isNotEmpty) return;
    _subscriptions
      ..add(media.detectionStream.listen(_onDetection))
      ..add(media.captureEventStream.listen(_onCapture));
  }

  void _onDetection(DuetAnalysisResult result) {
    final now = clock();
    (_draft ??= IncidentDraft(startedAt: now)).addDetection(result, now);
    _quiet?.cancel();
    _quiet = Timer(quietPeriod, _onQuiet);
  }

  void _onCapture(DuetCaptureEvent event) => _draft?.addCapture(event);

  /// While a recording is running the incident stays open and the check
  /// repeats, plus once more after it ends, so the file lands in it.
  void _onQuiet() {
    final recording = media.state.isRecording;
    final wait = recording || _graceOwed;
    _graceOwed = recording;
    if (wait) _quiet = Timer(const Duration(milliseconds: 500), _onQuiet);
    if (!wait) _close();
  }

  void _close() {
    _quiet?.cancel();
    _quiet = null;
    final draft = _draft;
    _draft = null;
    if (draft != null) _incidents.add(draft.seal());
  }

  /// Stops listening. An open incident is closed and delivered first.
  Future<void> dispose() async {
    _close();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _incidents.close();
  }
}
