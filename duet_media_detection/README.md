# duet_media_detection

Adds object detection to [`duet_media`][duet_media]. Put it next to `duet_media` in
your `pubspec.yaml`; there is nothing to import or configure.

```yaml
dependencies:
  duet_media: ^0.11.0
  duet_media_detection: ^0.11.0
```

It brings the LiteRT (TensorFlow Lite) runtime into the app, about 6 MB per ABI on
Android and 8 MB on iOS. It does not bring a model: `duet_media` loads the one you
give it. Leave this package out of an app that only needs the camera.

`queryDeviceCapabilities().supportsObjectDetection` tells whether the runtime is
there. The [detection section][section] of the `duet_media` README lists the
runtime versions and how to change them.

[duet_media]: https://github.com/Crdzbird/duet_media
[section]: https://github.com/Crdzbird/duet_media/blob/main/duet_media/README.md#detection-runtime-litert--tensorflow-lite
