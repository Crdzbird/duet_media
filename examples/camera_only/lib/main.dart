import 'package:camera_only/camera_page.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const CameraOnlyApp());

/// A small camera app: preview, photo, recording, flip and motion analysis.
///
/// It does not depend on `duet_media_detection`, so the model runtime (about
/// 4.4 MB) is not in the app. Only the dependency in `pubspec.yaml` decides
/// that. Importing `detection.dart`, as this app does, adds nothing.
final class CameraOnlyApp extends StatelessWidget {
  const factory CameraOnlyApp({Key? key}) = CameraOnlyApp._;

  const CameraOnlyApp._({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'duet_media: camera only',
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true),
    home: const CameraPage(),
  );
}
