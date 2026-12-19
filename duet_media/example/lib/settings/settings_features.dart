import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/common/status_line.dart';
import 'package:duet_media_example/settings/analysis_pause.dart';
import 'package:duet_media_example/settings/auto_capture.dart';
import 'package:duet_media_example/settings/camera_switches.dart';
import 'package:duet_media_example/settings/timed_recording.dart';

/// The features that only the options sheet uses.
///
/// They are kept here and not in the sheet, so they survive closing it.
final class SettingsFeatures {
  factory SettingsFeatures(DuetCameraController controller, StatusLine status) =
      SettingsFeatures._;

  SettingsFeatures._(DuetCameraController controller, StatusLine status)
    : autoCapture = AutoCapture(controller, status),
      timedRecording = TimedRecording(controller, status),
      switches = CameraSwitches(controller, status),
      analysisPause = AnalysisPause(controller, status);

  final AutoCapture autoCapture;
  final TimedRecording timedRecording;
  final CameraSwitches switches;
  final AnalysisPause analysisPause;

  void dispose() {
    autoCapture.dispose();
    timedRecording.dispose();
    analysisPause.dispose();
  }
}
