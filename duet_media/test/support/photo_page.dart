import 'package:duet_media/duet_media.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A page as an app would write it, with a camera from outside.
final class PhotoPage extends StatefulWidget {
  /// Creates the page for [camera].
  const PhotoPage({required this.camera, super.key});

  /// Takes the photos.
  final DuetCameraController camera;

  @override
  State<PhotoPage> createState() => _PhotoPageState();
}

final class _PhotoPageState extends State<PhotoPage> {
  String _message = '';

  Future<void> _take() async {
    try {
      final path = await widget.camera.takePicture();
      setState(() => _message = path);
    } on PlatformException catch (error) {
      setState(() => _message = error.code);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Text(_message),
    floatingActionButton: IconButton(
      icon: const Icon(Icons.camera_alt),
      onPressed: _take,
    ),
  );
}
