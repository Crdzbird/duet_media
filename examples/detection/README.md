# detection_demo

Object detection with `duet_media`: a box around each object, and a photo taken by
the plugin itself when you turn that on.

```bash
flutter run
```

- `lib/detection_page_state.dart` is the whole screen: a `DuetCamera` with an
  `analysis`.
- `lib/detection_settings.dart` turns the switches into a configuration.
- `lib/detection_model.dart` downloads the model on the first start. An app with the
  model in its assets calls `detectionModelFromAsset` instead.
- `lib/detection_readout_state.dart` shows the speed and what was found.

It is [camera_only](../camera_only) plus the line `duet_media_detection` in
`pubspec.yaml`.
