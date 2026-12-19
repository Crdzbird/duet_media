import 'package:duet_media_example/app/home_page.dart';
import 'package:material_ui/material_ui.dart';

/// The root of the demo: a dark theme and a single page.
final class ExampleApp extends StatelessWidget {
  const factory ExampleApp({Key? key}) = ExampleApp._;

  const ExampleApp._({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData.dark(useMaterial3: true),
    home: const HomePage(),
  );
}
