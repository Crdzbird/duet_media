import 'package:duet_media/duet_media.dart';

/// What the plugin does on its own when it detects something.
enum DetectionAction {
  photo('Take photo'),
  record('Record video'),
  stream('Stream frames');

  const DetectionAction(this.label);

  final String label;

  bool isOn(DuetDetectionActions actions) => switch (this) {
    photo => actions.takePhoto,
    record => actions.startRecording,
    stream => actions.startStreaming,
  };

  /// Returns [actions] with this one turned on or off.
  DuetDetectionActions toggle(DuetDetectionActions actions) => switch (this) {
    photo => actions.copyWith(takePhoto: !actions.takePhoto),
    record => actions.copyWith(startRecording: !actions.startRecording),
    stream => actions.copyWith(startStreaming: !actions.startStreaming),
  };
}
