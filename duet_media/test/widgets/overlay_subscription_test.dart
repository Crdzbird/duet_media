import 'package:duet_media/duet_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_host_api.dart';
import '../support/real_media.dart';

void main() {
  late FakeHostApi host;
  late DuetMedia media;

  setUp(() {
    host = FakeHostApi();
    media = realMedia(host);
  });

  Widget app(Widget overlay, {int tick = 0}) => MaterialApp(
    home: Column(
      children: [
        Text('$tick'),
        Expanded(child: overlay),
      ],
    ),
  );

  /// With suspendWhenIdle, every cancel and listen pair on the analysis
  /// stream shows up as a suspend and resume host call.
  Future<void> rebuildThreeTimes(
    WidgetTester tester,
    Stream<DuetAnalysisResult> Function() results,
  ) async {
    await media.startFrameAnalysis(
      const DuetFrameAnalysisConfig(suspendWhenIdle: true),
    );
    for (var tick = 0; tick < 3; tick++) {
      await tester.pumpWidget(
        app(DuetDetectionOverlay(results: results()), tick: tick),
      );
    }
  }

  testWidgets('parent rebuilds leave the subscription alone', (tester) async {
    await rebuildThreeTimes(tester, () => media.analysisStream);

    expect(host.suspendCalls, [true, false]);
  });

  testWidgets('an inline filtered stream does not suspend analysis', (
    tester,
  ) async {
    await rebuildThreeTimes(
      tester,
      () => media.analysisStream.where((r) => r.cameraId == '0'),
    );

    expect(host.suspendCalls, [true, false]);
  });
}
