# camera_only

`duet_media` **without** the detection runtime.

What makes this example what it is, is an absent line: `pubspec.yaml`
has no `duet_media_detection`, so the app carries no TFLite runtime and
its arm64 native payload is **16,731,728 B against 21,206,976 B** for
the otherwise-identical [`../detection`](../detection) - 5.87 MB saved.

Two things it deliberately shows:

1. **It imports `detection.dart` and still ships no runtime.** The
   import controls your API surface; the pubspec controls your binary.
   They are separate decisions and this app takes opposite ones.
2. **Frame analysis works without a model.** Motion, the human
   heuristic and low-light reporting are plain C++ in the platform
   packages - no TFLite involved - so the motion numbers tick live
   while `supportsObjectDetection` reads `false`.

Add `duet_media_detection` back and object detection starts working
with no code change here at all.

```bash
flutter run
```
