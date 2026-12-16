import 'package:duet_media/detection.dart';

/// What the user can change, and the configuration it stands for.
final class DetectionSettings {
  const factory DetectionSettings({
    DuetPowerProfile profile,
    bool personOnly,
    bool autoPhoto,
  }) = DetectionSettings._;

  const DetectionSettings._({
    this.profile = DuetPowerProfile.balanced,
    this.personOnly = true,
    this.autoPhoto = false,
  });

  /// How much battery the analysis may use.
  final DuetPowerProfile profile;

  /// Report people and nothing else.
  final bool personOnly;

  /// Let the plugin take a photo when it detects something.
  final bool autoPhoto;

  /// Two analyzed frames in a row must agree before the plugin acts, so one
  /// wrong result takes no photo. After a photo it waits five seconds.
  DuetFrameAnalysisConfig toConfig(String modelPath) =>
      DuetFrameAnalysisConfig.forProfile(
        profile,
        modelPath: modelPath,
        detectionThreshold: 0.55,
        consecutiveHits: 2,
        debounce: const Duration(seconds: 5),
        allowedObjects: personOnly ? const {DuetDetectedObject.person} : {},
        actions: DuetDetectionActions(takePhoto: autoPhoto),
      );

  DetectionSettings copyWith({
    DuetPowerProfile? profile,
    bool? personOnly,
    bool? autoPhoto,
  }) => DetectionSettings(
    profile: profile ?? this.profile,
    personOnly: personOnly ?? this.personOnly,
    autoPhoto: autoPhoto ?? this.autoPhoto,
  );
}
