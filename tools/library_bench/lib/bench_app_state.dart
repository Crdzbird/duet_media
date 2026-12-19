import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:library_bench/adapter.dart';
import 'package:library_bench/bench_app.dart';
import 'package:library_bench/bench_run.dart';
import 'package:library_bench/camera_under_test.dart';
import 'package:library_bench/preview_probe.dart';

/// Runs the benchmark when the app starts.
final class BenchAppState extends State<BenchApp> {
  final _probe = PreviewProbe();
  late final CameraUnderTest _camera = createCamera(
    onPreviewChanged: () => setState(() {}),
  );
  bool _isVisible = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    await Future<void>.delayed(const Duration(seconds: 3));
    final run = BenchRun(camera: _camera, probe: _probe, show: _show);
    try {
      await run.run();
    } on Object catch (error, stack) {
      debugPrint('BENCH|failed|$error\n$stack');
    }
  }

  void _show({required bool visible}) => setState(() => _isVisible = visible);

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery.fromView(
      view: View.of(context),
      child: Center(
        child: RepaintBoundary(
          key: _probe.key,
          child: SizedBox(
            width: 270,
            height: 360,
            child: ColoredBox(
              color: const Color(0xFF000000),
              child: _isVisible ? _camera.preview : null,
            ),
          ),
        ),
      ),
    ),
  );
}
