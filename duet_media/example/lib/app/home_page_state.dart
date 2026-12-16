import 'dart:async';

import 'package:duet_media_example/app/camera_demo.dart';
import 'package:duet_media_example/app/control_bar.dart';
import 'package:duet_media_example/app/home_app_bar.dart';
import 'package:duet_media_example/app/home_page.dart';
import 'package:duet_media_example/app/status_bar.dart';
import 'package:duet_media_example/preview/preview_stack.dart';
import 'package:duet_media_example/recording/last_recording_bar.dart';
import 'package:material_ui/material_ui.dart';

/// Owns the [CameraDemo] for as long as the page is open.
final class HomePageState extends State<HomePage> {
  final _demo = CameraDemo();

  @override
  void initState() {
    super.initState();
    unawaited(_demo.start());
  }

  @override
  void dispose() {
    _demo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: HomeAppBar(demo: _demo),
    body: Column(
      children: [
        Expanded(child: PreviewStack(demo: _demo)),
        LastRecordingBar(recording: _demo.lastRecording),
        StatusBar(status: _demo.status),
        ControlBar(demo: _demo),
      ],
    ),
  );
}
