import 'package:flutter/widgets.dart';
import 'package:library_bench/bench_app_state.dart';

/// Shows the preview of the library and runs the benchmark once.
final class BenchApp extends StatefulWidget {
  const factory BenchApp({Key? key}) = BenchApp._;

  const BenchApp._({super.key});

  @override
  State<BenchApp> createState() => BenchAppState();
}
