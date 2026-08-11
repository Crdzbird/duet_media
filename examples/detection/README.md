# detection_demo

`duet_media` **with** the detection runtime, driving a real model.

The integration is one pubspec entry — `duet_media_detection` — and
nothing is imported from it, because it has no Dart API. Compare with
[`../camera_only`](../camera_only), which is the same app minus that
line and 4.27 MB.

Shows:

- a model loaded from a **file path**, downloaded on first use (never
  bundled), and only after `supportsObjectDetection` confirms a load can
  succeed;
- animated bounding boxes tracked between analyzed frames;
- a class allowlist + consecutive-hit filter (filtering happens
  natively, so rejected classes never cross the channel);
- auto-actions — the plugin taking a photo by itself, debounced;
- the power profiles, switched live without reloading the model;
- live perf stats: analysed fps, inference ms, delegate, effective skip.

The first run downloads EfficientDet-Lite0 (~4.4 MB, Apache-2.0, © The
TensorFlow Authors) into the app-support directory.

> On iOS the opt-in is resolved during `pod install`, so adding or
> removing `duet_media_detection` needs one. `flutter run` does it.

```bash
flutter run
```
