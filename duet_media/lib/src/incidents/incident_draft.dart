import 'package:duet_media/src/incidents/duet_incident.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show
        DuetAnalysisResult,
        DuetCaptureEvent,
        DuetDetectedObject,
        PhotoCaptured,
        VideoFileReady;

/// The incident being assembled by `DuetIncidentRecorder` while it is
/// still open. Sealed into an immutable [DuetIncident] when it closes.
final class IncidentDraft {
  /// Opens a draft at [startedAt].
  factory IncidentDraft({required DateTime startedAt}) = IncidentDraft._;

  IncidentDraft._({required this.startedAt}) : _lastSeenAt = startedAt;

  /// When the first detection arrived.
  final DateTime startedAt;

  final List<String> _photoPaths = [];
  final List<String> _videoPaths = [];
  final Set<DuetDetectedObject> _objects = {};
  final Set<String> _cameraIds = {};
  DateTime _lastSeenAt;
  double _peakScore = 0;

  /// Folds one detection, seen at [at], into the draft.
  void addDetection(DuetAnalysisResult result, DateTime at) {
    _lastSeenAt = at;
    _objects.add(result.objectType);
    final cameraId = result.cameraId;
    if (cameraId != null) _cameraIds.add(cameraId);
    if (result.objectScore > _peakScore) _peakScore = result.objectScore;
  }

  /// Attaches a photo or a finished recording; other events are ignored.
  void addCapture(DuetCaptureEvent event) {
    if (event is PhotoCaptured) _photoPaths.add(event.filePath);
    if (event is VideoFileReady) _videoPaths.add(event.filePath);
  }

  /// The finished incident.
  DuetIncident seal() => DuetIncident(
    startedAt: startedAt,
    endedAt: _lastSeenAt,
    objects: Set.unmodifiable(_objects),
    cameraIds: Set.unmodifiable(_cameraIds),
    peakScore: _peakScore,
    photoPaths: List.unmodifiable(_photoPaths),
    videoPaths: List.unmodifiable(_videoPaths),
  );
}
