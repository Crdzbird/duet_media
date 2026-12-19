# Detection

[Back to the README](../README.md)

## In short

1. Add `duet_media_detection` to your `pubspec.yaml`, and a model to your assets.
2. Give the model to the camera:

```dart
final model = await detectionModelFromAsset('assets/model.tflite');

DuetCamera(analysis: DuetFrameAnalysisConfig(modelPath: model))
```

The boxes appear by themselves. With your own controller, it is
`controller.startFrameAnalysis(DuetFrameAnalysisConfig(modelPath: model))` and a
`DuetDetectionOverlay`. Start the analysis again after `flipCamera`, which
`DuetCamera` does for you.

## The runtime (LiteRT / TensorFlow Lite)

**The runtime is opt-in.** A camera-only app ships without it and is about 6 MB
smaller per ABI on Android and 8 MB smaller on iOS (measured, see below). Add
one dependency to get detection:

```yaml
dependencies:
  duet_media: ^0.15.0
  duet_media_detection: ^0.15.0   # adds the TFLite runtime
```

Nothing else changes: same imports, same API. Without it, motion, human
and low-light analysis keep working, and only `startFrameAnalysis`'s
model loading reports itself unavailable, read
`queryDeviceCapabilities().supportsObjectDetection` to know which build
you are in, rather than inferring it from a failed load.

Object detection runs on the TensorFlow Lite C API. Google publishes the runtime
and the package manager of your app downloads it:

| Platform | Runtime | Comes from |
|---|---|---|
| Android | LiteRT 2.4.2 | Gradle, from `google()` |
| iOS, Swift Package Manager | LiteRT 2.4.1 | Google's GitHub release, with a checksum |
| iOS, CocoaPods | TensorFlowLiteC 2.17 | the CocoaPods trunk |
| macOS 12 or newer, Swift Package Manager | LiteRT 2.4.1 | Google's GitHub release, with a checksum |
| macOS, CocoaPods | none | Google publishes no pod for macOS |

All of them have the same C API and use XNNPACK. The C++ core looks the functions
up when a model loads, so it is the same with and without the runtime, and adding
or removing the dependency is all there is to do.

**Android.** The `google()` repository must be present in your app's
repositories (Flutter's default template already has it).

- `duet_media_android` contains the C headers and no runtime.
- The runtime comes without its Google Play dependencies, which are for downloading
  models. An app that uses them adds them itself.
- `duet_media_detection` carries the dependency that packages `libLiteRt.so`
  into the APK. `libduet_media_native.so` is not linked against it: the C API
  functions are bound with `dlopen` when a model loads, so the plugin's own
  library loads the same way with or without the runtime present.

That is why adding or removing a pubspec line is the whole mechanism.

To pin a different version, set the property from your app's root Gradle file.
`subprojects { }` is evaluated before the plugin, and the plugin only supplies
its default when the property is absent:

```kotlin
// android/build.gradle.kts
subprojects {
    extra["litertVersion"] = "2.4.2"
}
```

```gradle
// android/build.gradle (Groovy)
subprojects {
    project.ext.litertVersion = '2.4.2'
}
```

Check the result with
`./gradlew :duet_media_detection:dependencies --configuration releaseRuntimeClasspath`.

LiteRT 1.4 and 2.4 both work, because the plugin uses only the C API functions
that both export.

**iOS and macOS.** Swift Package Manager and CocoaPods both work, and neither
needs configuration. Use Swift Package Manager if you can: it gets a newer runtime,
and it is the only one with object detection on macOS. Two limits come from what
Google publishes:

- With Swift Package Manager, the iOS simulator of an Intel Mac has no runtime.
  The app builds and runs there without object detection.
- With Swift Package Manager, `duet_media_detection` needs macOS 12. The camera
  alone needs macOS 10.15.

**App size.** The runtime is the plugin's dominant size contribution.
Measured on the example app, release builds:

The same app built both ways, release, arm64:

| Android (`lib/arm64-v8a/`, bytes) | detection on | detection off |
|---|---|---|
| `libLiteRt.so` | 5,935,696 | absent |
| `liblitert_jni.so` | 220,808 | absent |
| `libduet_media_native.so` | 414,688 | 414,688 |
| **saved** | | **5.87 MB** |

| iOS (arm64, Swift Package Manager) | detection on | detection off | saved |
|---|---|---|---|
| `Runner.app` | 25.7 MB | 17.6 MB | **8.1 MB** |

The difference is the runtime. The plugin's own native code is the same in both
builds. An Android app bundle delivers one ABI, so a phone downloads only the
arm64 column. With CocoaPods the iOS runtime is linked into the app binary and adds
about 4.5 MB.

Ship an Android app bundle (`flutter build appbundle`) so Play delivers
one ABI per device, or set `ndk.abiFilters` if you distribute APKs
directly.

**If your app already depends on TFLite** (`org.tensorflow:tensorflow-lite`,
`tflite_flutter`, ML Kit's bundled variants) two runtimes can land in one
APK and the second `System.loadLibrary` wins, usually surfacing as a
missing-symbol crash at model load. Align on a single artifact, and prefer
LiteRT: it is where TensorFlow Lite's Android releases continue.

## Detection with auto-actions

Detection runs natively on the camera thread. Without a model it does
motion-only analysis; point `modelPath` at a TFLite object-detection model
(e.g. EfficientDet-Lite0) to enable object/person detection.

```dart
await controller.startFrameAnalysis(
  DuetFrameAnalysisConfig(
    modelPath: modelFile.path,            // TFLite model on disk
    detectionThreshold: 0.55,             // min confidence
    camera: DuetDetectionCamera.both,     // back / front / both
    allowedObjects: {DuetDetectedObject.person}, // class allowlist
    consecutiveHits: 3,                   // debounce one-frame misfires
    debounce: const Duration(seconds: 2), // min gap between triggers
    actions: const DuetDetectionActions(
      takePhoto: true,                    // photo of the detecting camera
      startRecording: true,               // record on detection
      recordingDuration: Duration(seconds: 10), // stop after last hit
      startStreaming: true,               // stream JPEG frames
    ),
    stream: const DuetStreamConfig(duration: Duration(seconds: 5)),
  ),
);

controller.analysisStream.listen((r) {
  if (r.objectDetected) {
    print('${r.objectType.label} ${(r.objectScore * 100).round()}%');
  } else if (r.isLowLight) {
    print('Low light, detection unreliable (${r.luminance})');
  }
});

await controller.stopFrameAnalysis();
```

### Motion sensitivity

Each analyzed frame is reduced to a 160x120 luma grid and compared with
the previous analyzed frame. A cell counts as changed when its luma moves
by more than `motionDeadZone` (0-255, default 15), and
`changePercentage` is the fraction of cells that changed.
`motionDetected` is true when that fraction is strictly greater than
`motionThreshold` (0.0-1.0, default 0.05): 0.0 reports any changed cell
but never a still frame, and 1.0 never reports motion. The flag also
gates `enableHumanDetection` and `modelOnMotionOnly`. Values outside
0.0-1.0 fail an assertion in debug builds and are clamped by the native
detector, which treats NaN as 0.05. Profiles take it too:

```dart
DuetFrameAnalysisConfig.forProfile(
  DuetPowerProfile.eco,
  motionThreshold: 0.02,
);
```

## Model asset setup

Two separate costs, often confused:

| | What it is | Where it comes from | Size |
|---|---|---|---|
| **Runtime** | The TFLite interpreter every model runs on | `duet_media_detection`, if you depend on it | about 6 MB (Android) / 8 MB (iOS) |
| **Model** | The weights, EfficientDet-Lite0 etc. | You, at a file path | your choice (~4.5 MB for Lite0 int8) |

Neither is bundled by default, and they are independent: without
`duet_media_detection` the runtime is absent and no model will load;
with it, you still have to supply a model.

The model is loaded from a **file path**. For a model in your assets,
`detectionModelFromAsset` copies it to a file and returns the path. To keep it out of
the app, download it on first use, as the example does. It uses
[EfficientDet-Lite0](https://www.kaggle.com/models/tensorflow/efficientdet),
Apache-2.0, (c) The TensorFlow Authors.
Any single-input object-detection model with the standard
boxes/classes/scores/count output signature works.

Check `supportsObjectDetection` before you spend a download:

```dart
final caps = await controller.queryDeviceCapabilities();
if (!caps.supportsObjectDetection) {
  // This build has no runtime, motion and human analysis still work.
  return;
}
await ensureModelDownloaded();
```

### Choosing a model

Accepted input formats: **uint8** (fully-quantized, recommended) and
**float32** ([1,H,W,3]; pixels are fed as `(v - 127.5) / 127.5`, the
standard SSD/EfficientDet float-export contract). fp16-quantized models
expose float32 I/O, so they work too. The input size is read from the
model, any EfficientDet-Lite variant loads unmodified.

Measured on a Pixel 7 Pro (XNNPACK, 4 threads, see
`baselines/pixel-7-pro.md` for methodology):

| Model | Input | Inference | Notes |
|-------|-------|-----------|-------|
| EfficientDet-Lite0 int8 | 320x320 | **~42 ms** | the measured default; ~15 fps analysis single-camera |
| EfficientDet-Lite1 int8 | 384x384 | not yet measured | expect roughly 1.5-2x Lite0 (scales with input area + depth) |
| EfficientDet-Lite2 int8 | 448x448 | not yet measured | expect roughly 2.5-3.5x Lite0; pair with `analysisLoadTarget` |

Run the example app's flask-button benchmark with your model to get real
numbers before committing to a variant, estimates above are
input-area scaling, not measurements. Related knobs on
`DuetFrameAnalysisConfig`: `detectionThreshold` (score floor),
`maxDetections` (1-64 boxes per frame, default 16),
`analysisLoadTarget` (auto-tunes cadence to a CPU budget), and
`preferredDelegate` (`'cpu'` skips XNNPACK, anything else uses it).

## Handy extensions

Small helpers for the things every app ends up writing.

```dart
// Analysis stream: filter, throttle, track, watch zones.
final people = controller.analysisStream
    .forCamera(back.id)
    .whereObject(DuetDetectedObject.person);
final status = controller.analysisStream.latestEvery(
  const Duration(milliseconds: 250),
);
final tracked = controller.analysisStream.forCamera(back.id).tracked();
tracked.entered.listen((e) => print(e.detection.box.object.label));
tracked
    .inZones([driveway], rotationDegrees: 90)
    .listen((frame) => print(frame.occupancy));

// Boxes: geometry, and the box as the user sees it.
final upright = box.toUpright(rotationDegrees: 90, mirrored: isFront);
print('${box.area} ${box.center} ${box.iou(other)}');

// State and configs.
if (controller.value.state.canRecord) await controller.startRecording();
final quieter = config.copyWith(skipFrames: 5, modelPath: () => null);

// Controller.
await controller.flipCamera();
final (:min, :max) = controller.value.zoomRange;
final elapsed = controller.recordingElapsed; // pause-aware
```

The model sees every frame upright, however the phone is held. Detection boxes
are reported in sensor orientation. Use `toUpright` before
reasoning about top, bottom, left or right as seen on screen. Zones do it for
you: give `inZones` or `DuetZoneMonitor` the rotation and mirroring of the
preview.

Config constructors assert their documented ranges in debug builds, so a
`jpegQuality` of 0 or a `detectionThreshold` of 1.5 fails where it is
written instead of being clamped silently on the platform.

### Incidents

`DuetIncidentRecorder` groups detections and the media they triggered
into one object per episode, which is the unit a monitoring app stores
and lists:

```dart
final recorder = DuetIncidentRecorder(media: controller.media)..start();
recorder.incidents.listen((incident) {
  print('${incident.objects} for ${incident.duration}, '
      '${incident.photoPaths.length} photos, '
      '${incident.videoPaths.length} clips');
});
```

An incident opens on the first detection and closes after `quietPeriod`
without one. If a recording is still running at that point, the incident
waits for the file.

### Localized labels

Both detection overlays take a `labelBuilder`:

```dart
DuetDetectionOverlay(
  results: controller.analysisStream,
  labelBuilder: (object, score) => l10n.categoryName(object),
)
```
