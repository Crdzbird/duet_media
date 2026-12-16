import 'dart:async';

import 'package:duet_media/duet_media.dart';
import 'package:duet_media_example/benchmark/benchmark_launcher.dart';
import 'package:duet_media_example/capture/capture_features.dart';
import 'package:duet_media_example/common/capture_event_log.dart';
import 'package:duet_media_example/common/status_line.dart';
import 'package:duet_media_example/detection/object_detection.dart';
import 'package:duet_media_example/detection_model.dart';
import 'package:duet_media_example/performance/perf_stats.dart';
import 'package:duet_media_example/recording/last_recording.dart';
import 'package:duet_media_example/recording/video_recording.dart';
import 'package:duet_media_example/settings/settings_features.dart';
import 'package:duet_media_example/setup/session_setup.dart';
import 'package:duet_media_example/streaming/frame_streaming.dart';
import 'package:duet_media_example/streaming/stream_frames.dart';

/// Everything the page needs: one [DuetCameraController] and one small
/// object per feature.
///
/// The controller owns the camera session. Its value says whether the app
/// is previewing, recording, analyzing or streaming, so no feature keeps a
/// flag of its own for that. [DuetCameraLifecycle] releases the camera when
/// the app is hidden and brings the preview back when it returns.
final class CameraDemo {
  factory CameraDemo() {
    final controller = DuetCameraController();
    final status = StatusLine();
    final model = DetectionModel(onStatus: (message) => status.value = message);
    return CameraDemo._(controller, status, model);
  }

  CameraDemo._(this.controller, this.status, DetectionModel model)
    : _lifecycle = DuetCameraLifecycle(controller: controller),
      _events = CaptureEventLog(controller, status),
      setup = SessionSetup(controller, status),
      capture = CaptureFeatures(controller, status),
      recording = VideoRecording(controller, status),
      lastRecording = LastRecording(controller, status),
      detection = ObjectDetection(controller, status, model),
      streaming = FrameStreaming(controller, status),
      frames = StreamFrames(controller),
      perf = PerfStats(controller.media),
      settings = SettingsFeatures(controller, status),
      benchmark = BenchmarkLauncher(controller, status, model);

  final DuetCameraController controller;
  final StatusLine status;
  final DuetCameraLifecycle _lifecycle;
  final CaptureEventLog _events;

  final SessionSetup setup;
  final CaptureFeatures capture;
  final VideoRecording recording;
  final LastRecording lastRecording;
  final ObjectDetection detection;
  final FrameStreaming streaming;
  final StreamFrames frames;
  final PerfStats perf;
  final SettingsFeatures settings;
  final BenchmarkLauncher benchmark;

  /// Follows the app lifecycle and asks the device which cameras it has.
  Future<void> start() {
    _lifecycle.attach();
    return setup.loadCapabilities();
  }

  /// Releases the features first and the controller, which closes the
  /// camera, last.
  void dispose() {
    _lifecycle.dispose();
    _events.dispose();
    setup.dispose();
    capture.dispose();
    recording.dispose();
    lastRecording.dispose();
    detection.dispose();
    streaming.dispose();
    frames.dispose();
    perf.dispose();
    settings.dispose();
    status.dispose();
    unawaited(controller.dispose());
  }
}
