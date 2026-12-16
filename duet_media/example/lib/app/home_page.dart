import 'package:duet_media_example/app/home_page_state.dart';
import 'package:material_ui/material_ui.dart';

/// The only page of the demo.
final class HomePage extends StatefulWidget {
  const factory HomePage({Key? key}) = HomePage._;

  const HomePage._({super.key});

  @override
  State<HomePage> createState() => HomePageState();
}
