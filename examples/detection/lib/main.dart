import 'package:detection_demo/detection_page.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const DetectionApp());

/// A small detection app: boxes around objects, automatic photos, power
/// profiles and live measurements.
///
/// The `duet_media_detection` dependency in `pubspec.yaml` adds the model
/// runtime (about 4.4 MB). It has no Dart code, so nothing imports it.
final class DetectionApp extends StatelessWidget {
  const factory DetectionApp({Key? key}) = DetectionApp._;

  const DetectionApp._({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'duet_media: detection',
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true),
    home: const DetectionPage(),
  );
}
