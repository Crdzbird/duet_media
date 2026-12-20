# Testing your app

[Back to the README](../README.md)

A test has no camera, so give your page a controller that only pretends. Extend
`DuetCameraController`, override what your page calls, and set `value`:

```dart
final class FakeCamera extends DuetCameraController {
  FakeCamera({this.photoError});

  final Exception? photoError;

  @override
  Future<void> start({
    DuetLensDirection lens = DuetLensDirection.back,
    String? cameraId,
    DuetResolutionConfig? resolution,
    bool previewEnabled = true,
    bool audioEnabled = true,
  }) async => value = const DuetCameraValue(
    isInitialized: true,
    state: DuetPreviewing(),
  );

  @override
  Future<String> takePicture({
    String? cameraId,
    int? jpegQuality,
    DuetFlashMode flash = DuetFlashMode.off,
  }) async {
    final error = photoError;
    if (error != null) throw error;
    return '/photo.jpg';
  }
}
```

Your page, BLoC or notifier takes the controller as a parameter, and the test hands it
the fake:

```dart
testWidgets('shows why a photo failed', (tester) async {
  final camera = FakeCamera(photoError: PlatformException(code: 'no_camera'));
  addTearDown(camera.dispose);
  await tester.pumpWidget(MaterialApp(home: PhotoPage(camera: camera)));
  await tester.tap(find.byIcon(Icons.camera_alt));
  await tester.pump();
  expect(find.text('no_camera'), findsOneWidget);
});
```

To play a recording, set `camera.value` to a `DuetCameraValue` with
`state: DuetRecording()`. Your page then shows what it shows while the camera records.

`DuetCamera` makes its own controller. A page that should be tested like this uses
`DuetCameraView` with a controller of its own, see
[cameras](cameras.md#your-own-controller). Or put your buttons in a widget that takes
the controller, and test that one.

On a device or an emulator the real camera works in an integration test. Grant the
permission first, because nobody is there to answer the question:

```bash
adb shell pm grant <your app id> android.permission.CAMERA
```
