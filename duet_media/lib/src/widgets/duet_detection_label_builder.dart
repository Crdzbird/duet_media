import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show DuetDetectedObject;

/// Builds the text of a detection label chip from the detected [object]
/// and its [score] (0.0 to 1.0).
///
/// Supply one to the detection overlays to localize category names or to
/// change what a chip shows:
///
/// ```dart
/// DuetDetectionOverlay(
///   results: media.analysisStream,
///   labelBuilder: (object, score) => l10n.categoryName(object),
/// )
/// ```
typedef DuetDetectionLabelBuilder =
    String Function(DuetDetectedObject object, double score);

/// The default chip text: the English category name and the score as a
/// whole percentage, for example `person 87%`.
String defaultDetectionLabel(DuetDetectedObject object, double score) =>
    '${object.label} ${(score * 100).round()}%';
