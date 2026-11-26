# duet_media

[![style: very good analysis][very_good_analysis_badge]][very_good_analysis_link]
[![License: MIT][license_badge]][license_link]

Dual-camera capture for Flutter: simultaneous front+back preview, recording
and photos, on-device TFLite person/object detection with configurable
auto-actions, JPEG frame streaming, and low-light reporting.

This is the app-facing package of the federated `duet_media` plugin.

## Features

- **Single-camera** video capture (default) on all devices
- **Dual-camera** simultaneous front + back capture (opt-in, device-dependent)
- **Live preview** via Flutter `Texture` widgets (zero-copy GPU rendering)
- **Recording** with pause/resume, bitrate and max-duration caps, optional audio
- **Photos** on demand or automatic timed/frame-interval capture, configurable JPEG quality
- **On-device detection** (motion + optional TFLite object detection) running
  entirely in native code — no pixel data crosses the platform channel
- **Detection auto-actions**: any combination of take-photo, record-video, and
  stream-frames, targeting the camera that detected
- **JPEG frame streaming** (manual or detection-triggered), frames tagged with
  their source camera — ready for `Image.memory` or upload
- **Camera controls**: torch, zoom, tap-to-focus, exposure point
- **Low-light reporting** with configurable luminance threshold
- Type-safe Pigeon bindings (no raw MethodChannel serialization)

## Platform support

| Feature | Android | iOS |
|---|---|---|
| Single camera | API 24+ | iOS 15+ |
| Dual camera | API 30+ (device must support `getConcurrentCameraIds()`) | iOS 15+ (`AVCaptureMultiCamSession.isMultiCamSupported`, A12 Bionic+ — iPhone XS/XR and newer) |
| Default dual resolution | 720p @ 30fps | 1080p @ 30fps |
| Motion / human / low-light analysis | Always | Always |
| Object detection | Opt-in — LiteRT, XNNPACK-accelerated | Opt-in — TensorFlowLiteC, XNNPACK-accelerated |

macOS is also supported for single-camera capture and motion/human
analysis; it has never shipped the object detector.

### How many cameras, and how many at once

Two different numbers, and they do not track each other:

```dart
final caps = await media.queryDeviceCapabilities();
caps.cameras.length          // how many cameras exist
caps.maxConcurrentCameras    // how many can run AT ONCE (always >= 1)
caps.concurrentCameraSets    // which combinations, where the platform says
```

Measured, to show why the second is reported separately:

| Device | `cameras.length` | `maxConcurrentCameras` |
|---|---|---|
| Galaxy Tab Active5 Pro | **3** | **1** |
| Pixel 7 Pro | 2 | 2 |

More cameras, fewer simultaneous streams. Never infer one from the
other, and never assume a device with several lenses can use them
together.

`cameras` lists **every** camera, including a second one on the same
side — which `frontCamera`/`backCamera` cannot return, since they give
you the first. Use `camerasFacing()` when the app offers a choice, and
`start(cameraId: ...)` to open a specific one:

```dart
final fronts = caps.camerasFacing(DuetLensDirection.front);
if (fronts.length > 1) {
  await controller.start(cameraId: fronts[1].id);   // the other front camera
}
```

On Android, `DuetCameraDescription.physicalCameraIds` reports the
sensors hidden behind a logical multi-camera — a Pixel 7 Pro puts five
back sensors behind camera `0`. They are informational: this plugin
cannot open an individual physical sensor.

Always check `queryDeviceCapabilities().supportsDualCamera` before using
`DualCameraMode` — the plugin throws a `PlatformException` with code
`DUAL_CAMERA_NOT_SUPPORTED` if the device cannot handle it. Object
detection has the same rule and its own flag:
`queryDeviceCapabilities().supportsObjectDetection` is false when the
app did not add `duet_media_detection`, and model loading then fails
rather than crashing.

## Setup

### Android

Add permissions to your `AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.RECORD_AUDIO" />
```

### iOS

Add usage descriptions to your `Info.plist`:

```xml
<key>NSCameraUsageDescription</key>
<string>Camera access is required for video capture.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Microphone access is required for audio recording.</string>
```

### Detection runtime (LiteRT / TensorFlow Lite)

**The runtime is opt-in.** A camera-only app ships without it and saves
**4.27 MB** per ABI on Android and **4.49 MB** on iOS (measured — see
below). Add one dependency to get detection back:

```yaml
dependencies:
  duet_media: ^0.7.0
  duet_media_detection: ^0.6.0   # adds the TFLite runtime
```

Nothing else changes: same imports, same API. Without it, motion, human
and low-light analysis keep working, and only `startFrameAnalysis`'s
model loading reports itself unavailable — read
`queryDeviceCapabilities().supportsObjectDetection` to know which build
you are in, rather than inferring it from a failed load.

Object detection runs on the TensorFlow Lite C API. Each platform pulls
the maintained distribution from its own package manager; nothing is
vendored into this repo:

| Platform | Artifact | Resolved by | Opt-in |
|---|---|---|---|
| Android | `com.google.ai.edge.litert:litert:1.4.2` (LiteRT — TFLite's current distribution) | Gradle, from `google()`, via `duet_media_detection` | Yes — depend on the package |
| iOS | `TensorFlowLiteC` `~> 2.17` | CocoaPods, from the trunk, via `duet_media_detection` | Yes — depend on the package |
| macOS | none — detection APIs report "TFLite is not linked on this platform" | — | Never shipped |

Both are the same TFLite C API and the same XNNPACK delegate; only the
packaging differs, because Google publishes no LiteRT CocoaPod.

**Android.** The `google()` repository must be present in your app's
repositories (Flutter's default template already has it). Headers and
symbols are deliberately separated:

- `duet_media_android`'s `unpackLiteRt` Gradle task extracts the AAR's
  **headers** so CMake can compile the detector. This happens in every
  build, and packages nothing.
- `duet_media_detection` carries the `implementation` dependency that
  packages `libtensorflowlite_jni.so` into the APK. `libduet_media_native.so`
  has no `DT_NEEDED` on it — the ~18 C API functions are bound with
  `dlopen`/`dlsym` at model-load time — so the plugin's own library loads
  identically with or without the runtime present.

That is what makes the runtime a packaging decision rather than a build
one, and why adding or removing a pubspec line is the whole mechanism.

To pin a different version, set the property from your app's root
Gradle file — `subprojects { }` is evaluated before the plugin, and the
plugin only supplies its default when the property is absent:

```kotlin
// android/build.gradle.kts
subprojects {
    extra["litertVersion"] = "1.4.2"
}
```

```gradle
// android/build.gradle (Groovy)
subprojects {
    project.ext.litertVersion = '1.4.2'
}
```

Verify with
`./gradlew :duet_media_android:dependencies --configuration litertNative`.

Stay on LiteRT **1.x**. The 2.x line is a different runtime
(`libLiteRt.so`) with a new API — it does not expose the TFLite C API this
plugin links against, so it is a rewrite, not an upgrade.

**iOS.** `pod install` handles it, and the same pubspec line drives it —
but the mechanism underneath is different, and the difference is worth
knowing because it changes *when* the decision is made.

`TensorFlowLiteC` is a **static** framework: its symbols are linked into
the plugin's binary at build time, so there is no `dlopen` seam to defer
the choice to runtime the way Android does. The opt-in is therefore
**compile-time**. `duet_media_ios.podspec` works out at `pod install`
time whether your app depends on `duet_media_detection` (it looks for it
in `ios/.symlinks/plugins/`, the tree Flutter generates), and compiles
either with `GUARD_NEST_TFLITE` and the runtime, or without both. It
prints which it chose:

```
duet_media_ios: object detection ENABLED (duet_media_detection / $DUET_MEDIA_DETECTION)
```

Two consequences:

- **Changing the dependency needs a `pod install`.** `flutter run` does
  this for you; a stale `Pods/` directory does not. If detection is
  unexpectedly on or off, re-run `pod install` and read that line.
- **`DUET_MEDIA_DETECTION` overrides the probe.** Set it to `1` or `0`
  before `pod install` for a build system whose layout the probe cannot
  read (a vendored plugin, a monorepo that does not use Flutter's
  symlinks, `pod lib lint`). Where the probe cannot tell, it defaults to
  **on** — a silently detection-free build would surface only as a
  runtime "TFLite is not linked", which is the worst place to find out.

```bash
DUET_MEDIA_DETECTION=0 pod install    # force the runtime out
```

macOS needs none of this: it has never compiled the object detector, and
is the configuration the other two now borrow.

**App size.** The runtime is the plugin's dominant size contribution.
Measured on the example app, release builds:

The same app built both ways, release, arm64:

| Android (`lib/arm64-v8a/`) | detection on | detection off |
|---|---|---|
| `libflutter.so` | 11,581,856 | 11,581,856 |
| `libapp.so` | 4,588,432 | 4,588,432 |
| `libtensorflowlite_jni.so` | **4,475,248** | **absent** |
| `libduet_media_native.so` | 430,008 | 430,008 |
| **native payload** | **21,206,976** | **16,731,728** |
| | | **saved 4.27 MB** |

| iOS (arm64) | detection on | detection off | saved |
|---|---|---|---|
| `Runner.app` | 21.5 MB | 16.8 MB | 4.7 MB |
| **`Runner` binary** | 5.72 MB | 1.02 MB | **4.49 MB** |

**Android saves 4.27 MB, iOS 4.49 MB.** On Android the delta is
*exactly* `libtensorflowlite_jni.so` — `libduet_media_native.so` is
byte-identical in both builds, which is the mechanism working as
designed: the detector still compiles, it just finds no runtime to
`dlopen`. iOS saves ~220 KB more because its opt-in is compile-time, so
`object_detector.cpp` is genuinely excluded from the build.

An Android app bundle delivers one ABI, so a phone downloads the arm64
column; across all three ABIs the runtime is 13.4 MB. On iOS the saving
lands in the app binary itself, because the pod is statically linked.

Ship an Android app bundle (`flutter build appbundle`) so Play delivers
one ABI per device, or set `ndk.abiFilters` if you distribute APKs
directly.

**If your app already depends on TFLite** (`org.tensorflow:tensorflow-lite`,
`tflite_flutter`, ML Kit's bundled variants) two runtimes can land in one
APK and the second `System.loadLibrary` wins — usually surfacing as a
missing-symbol crash at model load. Align on a single artifact, and prefer
LiteRT: it is where TensorFlow Lite's Android releases continue.

## Three imports, pick one

The package ships as three libraries so you only take on the surface you
use:

| Import | Contains | Use when |
|---|---|---|
| `package:duet_media/camera.dart` | Preview, photos, recording, camera controls | You need a camera |
| `package:duet_media/detection.dart` | Frame analysis, power profiles, tracking, zones, overlays | You add on-device detection |
| `package:duet_media/duet_media.dart` | Exactly the two above, combined | You use both, or don't want to choose |

`detection.dart` is additive, not a replacement — detection analyses
frames from a camera session, so import it *alongside* `camera.dart`.

**The import is not what shrinks your binary — the pubspec is.**
Importing only `camera.dart` keeps autocomplete and the API docs to the
half you are working in; it has no effect on what ships. What removes
the TFLite runtime is *omitting `duet_media_detection` from your
dependencies* — worth 4.27 MB on Android, 4.49 MB on iOS. See
[Detection runtime](#detection-runtime-litert--tensorflow-lite).

The two go together in practice: an app that imports only `camera.dart`
is exactly the app that should leave `duet_media_detection` out.

Two runnable apps make the pair concrete — the same plugin, one
dependency apart:
[`examples/camera_only`](../examples/camera_only) (no runtime, live
motion analysis, 16.7 MB of arm64 native payload) and
[`examples/detection`](../examples/detection) (model, boxes,
auto-actions, power profiles, 21.2 MB).

## Quick start

The shortest thing that works — a live camera on screen:

```dart
import 'package:duet_media/duet_media.dart';

final controller = DuetCameraController();
await controller.start();   // back camera, initialized and previewing

// in build():
ValueListenableBuilder<DuetCameraValue>(
  valueListenable: controller,
  builder: (context, value, _) => value.textureIds == null
      ? const SizedBox.shrink()
      : DuetCameraPreview(
          media: controller.media,
          textureIds: value.textureIds!,
        ),
);
```

`start()` resolves the camera for you. `start(lens: DuetLensDirection.front)`
opens the selfie camera; `startDual()` opens both at once — it throws a
`StateError` on devices that cannot, so check
`capabilities.supportsDualCamera` when that is a real possibility.

Then the three things most apps do next:

```dart
// A photo.
final path = await controller.takePicture();

// A 10-second clip, with the finished file (not just a "stopped" ack).
final video = await controller.media.recordFor(const Duration(seconds: 10));
await controller.media.saveToGallery(video.filePath);

// Detection, tuned so the device stays cool. See "Reducing heat and power".
await controller.media.startFrameAnalysis(
  DuetFrameAnalysisConfig.forProfile(DuetPowerProfile.eco, modelPath: model),
);
controller.media.detectionStream.listen((r) => print(r.objectClassId));
```

Listen to `errorStream` even in a prototype — camera loss, denied
permissions and thermal shutdowns all arrive there:

```dart
controller.media.errorStream.listen((e) => debugPrint('${e.code}: ${e.message}'));
```

Everything below is the detail behind those calls.

### With DuetCameraController (recommended)

`DuetCameraController` is a `ValueListenable<DuetCameraValue>` that
mirrors the native session into one listenable — recording/preview flags
come from the native state stream (so auto-stops, thermal stops and
detection-triggered recordings are reflected without app bookkeeping),
capture events land as `lastError`/`lastInfo`/`lastPhotoPath`/
`lastVideoPath`, and control calls (zoom, torch, EV, locks) track their
last value:

```dart
final controller = DuetCameraController();
await controller.initialize(mode: SingleCameraMode(cameraId: back.id));
await controller.startPreview();

ValueListenableBuilder<DuetCameraValue>(
  valueListenable: controller,
  builder: (context, value, _) => Column(children: [
    if (value.textureIds != null)
      DuetCameraPreview(
        media: controller.media,
        textureIds: value.textureIds!,
      ),
    value.isRecording
        ? IconButton(
            icon: const Icon(Icons.stop),
            onPressed: controller.stopRecording,
          )
        : IconButton(
            icon: const Icon(Icons.fiber_manual_record),
            onPressed: controller.startRecording,
          ),
  ]),
);
```

The raw `DuetMedia` facade below stays fully supported (and available
as `controller.media`) for anything the controller does not surface.


```dart
import 'package:duet_media/duet_media.dart';

final media = DuetMedia();

// 1. Discover cameras and dual-camera support.
final caps = await media.queryDeviceCapabilities();
final back = caps.backCamera!;          // also: frontCamera, cameraById(id)

// 2. Initialize (single camera here; see below for dual).
final textures = await media.initialize(
  mode: SingleCameraMode(cameraId: back.id),
);

// 3. Start preview and render the texture.
await media.startPreview();
// Texture(textureId: textures.primary) in your widget tree
```

### Dual camera

```dart
if (caps.supportsDualCamera) {
  final front = caps.cameras
      .firstWhere((c) => c.lensDirection == DuetLensDirection.front);
  final textures = await media.initialize(
    mode: DualCameraMode(frontCameraId: front.id, backCameraId: back.id),
    primaryResolution:
        const DuetResolutionConfig(preset: DuetResolutionPreset.hd720),
    secondaryResolution:
        const DuetResolutionConfig(preset: DuetResolutionPreset.hd720),
  );
  await media.startPreview();
  // textures.primary (back) and textures.secondary (front)
}
```

### Recording and photos

```dart
// Fixed-length clip, resolved to the finished file.
final video = await media.recordFor(const Duration(seconds: 10));

// Or drive it manually. stopRecording() returns when the platform
// accepts the stop; the file arrives later, once the container is
// finalized — stopRecordingAndAwaitFile() waits for it.
await media.startRecording(
  videoBitrate: 8_000_000,            // optional, bits/second
  maxDuration: const Duration(minutes: 5), // optional auto-stop
);
await media.pauseRecording();
await media.resumeRecording();
final finished = await media.stopRecordingAndAwaitFile();
print(finished.filePath);

final photoPath = await media.takePicture(jpegQuality: 90);

// Automatic capture: every 3 seconds, or every N frames.
await media.startAutoCapture(
  const TimedPhotoCapture(interval: Duration(seconds: 3)),
);
await media.stopAutoCapture();

// Typed streams for the common cases — no filtering by hand:
media.videoFileStream.listen((v) => print(v.filePath));
media.photoStream.listen((p) => print(p.filePath));
media.errorStream.listen((e) => print('${e.code}: ${e.message}'));
media.infoStream.listen((i) => print(i.message));   // thermal, downgrades

// Or handle everything in one place:
media.captureEventStream.listen((event) {
  switch (event) {
    case VideoFileReady(:final filePath):  // saved video
    case PhotoCaptured(:final filePath):   // captured photo
    case StateChanged(:final stateName):   // lifecycle
    case CaptureError(:final message):     // errors
  }
});
```

Every recorded file carries the microphone sound: on both platforms, with
either Android engine, in both files of a dual camera recording and in a
composited one. Two things record without it: `audioEnabled: false`, and
a timelapse (sped-up sound is noise). `VideoFileReady.hasAudio` says
whether the finished file holds an audio track with sound in it, so an
app never has to guess from the platform or the mode:

```dart
final video = await media.stopRecordingAndAwaitFile();
if (!video.hasAudio) print('recorded without sound');
```

### Recording in the background

By default a recording ends when the app leaves the foreground. On
Android it can survive, via a foreground service:

```dart
await media.startRecording(
  background: const DuetBackgroundRecording(
    notificationTitle: 'Recording',
    notificationText: 'Tap to return to the app',
  ),
);
```

Android denies camera access to background apps, so this is the only
supported mechanism — and it requires a visible, ongoing notification.
The plugin declares the service; **your app must declare the
permissions**, because Google Play requires a foreground-service
declaration from every app that requests them, and apps that never
record in the background should not owe one:

```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_CAMERA" />
<!-- only when recording audio -->
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MICROPHONE" />
<!-- so the notification is visible on Android 13+ -->
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
```

Without them `startRecording` throws
`DuetErrorCode.backgroundRecordingUnavailable` rather than starting a
recording the system would kill seconds later. The service starts with
the recording — Android 12+ forbids starting a camera-type service from
the background, so it cannot be deferred to the moment the app pauses —
and stops when the recording ends by any path, including the
`maxDuration` auto-stop and thermal shutdown.

Also keep your own lifecycle handling from tearing the session down —
both halves matter, since restarting a preview you never stopped is just
as wrong as stopping one you meant to keep:

```dart
var _keptAlive = false;

@override
void didChangeAppLifecycleState(AppLifecycleState state) {
  switch (state) {
    case AppLifecycleState.paused:
      if (controller.value.isRecording) {
        _keptAlive = true; // the service is holding the camera
        return;
      }
      controller.stopPreview();
    case AppLifecycleState.resumed:
      if (_keptAlive) {
        _keptAlive = false;
        return; // nothing was torn down
      }
      controller.startPreview();
    default:
      break;
  }
}
```

**iOS cannot do this.** AVFoundation suspends capture when an app
backgrounds and offers no exemption for camera capture — there is no
`UIBackgroundModes` entry that grants it. Passing `background` is
therefore harmless but has no effect: instead, an in-flight recording is
**finalized** when the app backgrounds, and a `CaptureInfo` with code
`recording_finalized_in_background` explains why, followed by the usual
`VideoFileReady`. That is deliberate — a writer left open across the
suspension yields a file with no moov atom, so you would lose the clip
entirely rather than keep a shorter one.

### Frame rate

`fps` is a session-creation knob: it pins the sensor cadence (Android AE
target range, iOS frame durations) and is the rate recordings are muxed
at, so a 60 fps session produces a genuine 60 fps file rather than one
that claims 30 and plays back at half speed.

```dart
final caps = await media.queryDeviceCapabilities();
final back = caps.cameras.firstWhere(
  (c) => c.lensDirection == DuetLensDirection.back,
);

await media.initialize(
  mode: SingleCameraMode(cameraId: back.id),
  primaryResolution: DuetResolutionConfig(
    fps: (back.maxFps ?? 30) >= 60 ? 60 : 30,
  ),
);
```

Check `maxFps` first: asking for more than a camera sustains is not an
error, the platform simply keeps the rate it can deliver. `maxHighSpeedFps`
reports the device's slow-motion ceiling (120/240 on many flagships) —
those rates need a dedicated high-speed capture session that cannot run
the analysis stream, which this plugin does not create. Dual mode runs at
30: two concurrent streams are already at the hardware's limit.

### Detection with auto-actions

Detection runs natively on the camera thread. Without a model it does
motion-only analysis; point `modelPath` at a TFLite object-detection model
(e.g. EfficientDet-Lite0) to enable object/person detection.

```dart
await media.startFrameAnalysis(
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

media.analysisStream.listen((r) {
  if (r.objectDetected) {
    print('${r.objectType.label} ${(r.objectScore * 100).round()}%');
  } else if (r.isLowLight) {
    print('Low light — detection unreliable (${r.luminance})');
  }
});

await media.stopFrameAnalysis();
```

#### Motion sensitivity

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

### Reducing heat and power

Sustained camera + inference work heats phones, and a hot phone gets
slower: Android throttles, and the plugin's own thermal ladder starts
dropping analysis cadence. If your device runs hot, these are the levers
in rough order of effect.

**Start with a profile.** The knobs below all exist individually, but
the good combinations are not obvious — `DuetPowerProfile` picks them:

```dart
await media.startFrameAnalysis(
  DuetFrameAnalysisConfig.forProfile(
    DuetPowerProfile.eco,
    modelPath: model,
  ),
);
```

`eco` gates the model on motion, holds analysis to ~20% of the frame
budget, caps inference threads, and sheds cadence one thermal rung
earlier than the others — it degrades while the device is warming rather
than after it is hot. `balanced` caps analysis at about half the frame
budget; `performance` caps nothing and is roughly the configuration that
gets devices hot, which is fine for short interactive sessions. Any
derived knob can be overridden by naming it explicitly.

#### Which to pick: it depends on whether your scene moves

Measured on a Pixel 7 Pro, one run, one scene, one thermal state
(`cpu_cores` is process CPU divided by wall time — cores busy):

| Setting | CPU | Analysed fps | vs `performance` |
|---|---|---|---|
| `performance` | 0.53 | 7.5 | — |
| `balanced` | 0.37 | 3.7 | −30% |
| `eco` | 0.20 | 1.8 | **−62%** |
| `modelOnMotionOnly` alone | 0.23 | **7.5** | −57% |

Note the last two rows. **On a scene that is mostly still, motion gating
alone costs the same as full `eco` while analysing four times as many
frames.** Gating has already removed the inference; `eco`'s extra
cadence reduction then buys almost no further power and only costs
responsiveness. So:

- **Mostly-still scene** (tripod, doorbell, a phone watching a room) —
  use `modelOnMotionOnly: true` on its own. Same power as `eco`, far
  quicker to react when something finally happens.
- **Scene that moves** (handheld, a busy street, anything where the
  gate passes often) — use `eco`. Here the gate stops helping and the
  load target is what caps the work, which is exactly what `eco` adds.
- **Short interactive session** — `performance` is fine. Heat is a
  sustained-use problem.

The individual levers, in measured order of effect:

**1. Run the model only when something moves.** Motion detection costs
well under a millisecond; inference costs tens of milliseconds. A camera
watching a still scene otherwise pays full inference to find nothing.
This is the single biggest lever, and on a still scene it is the ONLY
one you need (see the table above).

```dart
await media.startFrameAnalysis(
  DuetFrameAnalysisConfig(
    modelPath: model,
    modelOnMotionOnly: true,
    modelKeepAlive: const Duration(seconds: 5), // forced periodic run
  ),
);
```

Measured on a Pixel 7 Pro, static scene: analysis CPU drops from 0.76 to
**0.24 cores (-68%)** with the analyzed frame rate unchanged — the same
cost as running no model at all. On a scene that IS moving the gate
simply passes, so there is nothing to lose. While the scene is still the
last detections are replayed (nothing moved, so they still hold) and
detection actions only fire on frames that actually ran inference.

**2. Cap the inference threads.** Measured as a *small* effect —
0.59 → 0.54 cores from 4 threads down to 1, within run-to-run noise — so
reach for it after the levers above. It does make each inference ~19%
faster on this device, which helps latency more than heat.

```dart
await media.startFrameAnalysis(
  DuetFrameAnalysisConfig(
    modelPath: model,
    analysisThreads: 2,        // null = auto (4 on most phones)
    analysisLoadTarget: 0.3,   // let cadence adapt to slower inference
  ),
);
```

**3. Analyze in bursts.** When a periodic check is genuinely enough,
`analysisDutyCycle` trades whole spans of blindness for idle time, and
power scales with the ratio:

```dart
DuetFrameAnalysisConfig(
  modelPath: model,
  analysisDutyCycle: const DuetAnalysisDutyCycle(
    on: Duration(seconds: 2),
    off: Duration(seconds: 8),   // ~1/5 the analysis work
  ),
)
```

The camera keeps streaming, so a burst starts immediately when the
window opens — but understand what you are buying: events inside the
idle span are missed outright, unlike a cadence target which thins
coverage evenly.

**4. Analyze fewer frames.** `analysisLoadTarget` (0.05–0.9) auto-tunes
the skip so analysis stays within that fraction of the frame budget —
better than a fixed `skipFrames`, because it holds the budget as
conditions change. A target of 0.3 with `skipFrames: 1` as the floor
suits most monitoring apps.

**5. Analyze one camera.** In dual mode `camera:
DuetDetectionCamera.both` doubles the most expensive work in the
pipeline. Prefer a single lens unless you genuinely need both.

**6. Don't capture faster than you need.** 60 fps doubles ISP and
encoder work versus 30. Leave `fps` at 30 unless the output calls for
more, and prefer 720p analysis-heavy sessions over 1080p.

**7. Skip the preview stream entirely.** A detection-only session — a
background monitor with no camera UI — still drives a full preview
stream into a texture nobody looks at. `previewEnabled: false` stops the
camera producing those frames at all, leaving only the analysis stream:

```dart
await media.initialize(
  mode: SingleCameraMode(cameraId: back.id),
  previewEnabled: false,
);
```

Android single-camera only. iOS feeds preview and analysis from one
`AVCaptureVideoDataOutput`, so there is no separate stream to switch off
and the flag does nothing there. The texture id is still returned but
stays black — do not render it.

**8. Stop what you are not using.** `stopFrameAnalysis()` and
`stopStreaming()` when the UI is not showing results; JPEG frame
streaming encodes every delivered frame.

The plugin already degrades itself under thermal pressure (analysis
cadence, then stream fps, then recording), reporting each step as a
`CaptureInfo`. Reaching that ladder means the device is already hot —
the settings above are how you avoid getting there.

### Frame streaming

Manual streaming is independent of detection and runs until stopped (or for
a fixed `duration`):

```dart
await media.startStreaming(
  const DuetStreamConfig(
    camera: DuetDetectionCamera.both, // stream both cameras at once
    fps: 5,
    jpegQuality: 70,
    maxWidth: 640,
  ),
);

media.streamFrameStream.listen((frame) {
  // frame.jpegBytes, frame.cameraId, frame.rotationDegrees
  // ready for Image.memory(...) or upload to a backend
});

await media.stopStreaming();
```

#### Live frame size

Without further settings a stream sends what the analysis path sees, which
is 320x240 on Android. `DuetStreamConfig.live` sets the size, the aspect
ratio and the JPEG quality of the live frames on their own, without
changing what detection analyzes:

```dart
await media.startStreaming(
  const DuetStreamConfig(
    fps: 10,
    live: DuetLiveFrameSettings(
      size: DuetLiveFrameSize.bounds(width: 1280, height: 720),
      aspectRatio: DuetLiveAspectRatio.sixteenByNine, // or fourByThree,
      // square, free(1.5), or sensor (the default: no crop)
      jpegQuality: 75,
    ),
  ),
);

media.streamFrameStream.listen((frame) {
  // frame.width x frame.height is what was delivered; never assume the
  // request was met. frame.sourceWidth x sourceHeight is the camera
  // output it was cut from, frame.droppedFrames the latest-wins drops.
});
```

The size is a bound, as a long edge (`DuetLiveFrameSize.longEdge(1280)`)
or a box (`DuetLiveFrameSize.bounds(width: 640, height: 480)`). The
platform picks the camera output closest to the request, crops it around
the centre to the ratio and scales it down to the bound. It never scales
up, so a frame can be smaller than asked for. Sizes and ratios are in
sensor orientation, like every streamed frame: rotate by
`frame.rotationDegrees` to show it upright.

- **Android** reads one YUV output per camera for both analysis and the
  live stream (a second YUV output would not fit next to the preview,
  recorder and photo outputs on most devices). It is the supported YUV
  size that delivers the biggest frame for the request, up to the session
  resolution's long edge (at least 640, at most 1920x1080; in dual mode
  within the camera's resolution). Among sizes that deliver the same, one
  in the sensor's ratio wins, so the crop happens in software and
  analysis keeps its field of view; `DuetLiveAspectRatio.sensor` only
  uses sensor-ratio sizes. When no sensor-ratio size delivers as much
  (dual mode at 720p with a 16:9 request), the output takes the
  requested ratio and analysis sees that narrower field of view while
  the stream runs. Analysis always receives a frame 320 pixels on its
  long edge, and the live crop, scale and JPEG encode run on the
  stream's own thread. Changing to a setting that needs a different output size
  reconfigures the capture session once: a short preview stall, and a
  short gap if a recording is running. Shrinking never reconfigures a
  running recording: the output stays big until the recording stops (in
  dual mode, until the next stream or analysis change after it).
- **iOS and macOS** cut the live frame from the capture output the
  preview and analysis already use, so it never exceeds the session
  resolution, and a change applies to the next frame without touching
  the session.

Frames never queue behind a slow encode: an older frame still waiting is
dropped for the newer one, and `droppedFrames` counts it.

`startStreaming` replaces the active config, so calling it again changes
a running stream.

### Camera controls

```dart
await media.setTorch(true);                 // torch on (back camera)
await media.setZoom(2.0);                   // clamped to supported range
await media.setFocusPoint(const Offset(0.5, 0.5)); // tap-to-focus (normalized)
await media.setExposurePoint(const Offset(0.5, 0.3));
await media.setFocusPoint(null);            // back to continuous AF
```

All controls accept an optional `cameraId` to target a camera in dual mode.

### Orientation

`DuetTextureIds` carries each camera's sensor orientation, and
`deviceRotationStream` emits display-rotation changes. Keep previews upright
with:

```dart
// back:  (sensorOrientation - displayRotation + 360) % 360
// front: (sensorOrientation + displayRotation) % 360, then mirror
RotatedBox(
  quarterTurns: rotationDegrees ~/ 90,
  child: Texture(textureId: textures.primary),
);
```

`DuetCameraView` does this for you. It reads the rotation, the lens, the
zoom range and the active camera from a `DuetCameraController` and
rebuilds when any of them changes:

```dart
DuetCameraView(
  controller: controller,
  overlay: DuetDetectionOverlay(results: controller.media.analysisStream),
)
```

The same rule is available on its own as
`camera.uprightRotation(displayRotation)` and `camera.isFrontFacing`.

### Lifecycle

```dart
await media.stopPreview();
await media.dispose(); // release everything; initialize() to reuse
```

`DuetCameraLifecycle` follows the app lifecycle for a controller: when
the app is hidden it finalizes a running recording and stops the preview,
and when the app returns it starts the preview again. A recording started
with a `background` configuration is left running.

```dart
final lifecycle = DuetCameraLifecycle(controller: controller)..attach();
// in dispose():
lifecycle.dispose();
```

## Handy extensions

Small helpers for the things every app ends up writing.

```dart
// Analysis stream: filter, throttle, track, watch zones.
final people = media.analysisStream
    .forCamera(back.id)
    .whereObject(DuetDetectedObject.person);
final status = media.analysisStream.latestEvery(
  const Duration(milliseconds: 250),
);
final tracked = media.analysisStream.forCamera(back.id).tracked();
tracked.entered.listen((e) => print(e.detection.box.object.label));
tracked.inZones([driveway]).listen((frame) => print(frame.occupancy));

// Boxes: geometry, and the box as the user sees it.
final upright = box.toUpright(rotationDegrees: 90, mirrored: isFront);
print('${box.area} ${box.center} ${box.iou(other)}');

// State and configs.
if (media.state.canRecord) await media.startRecording();
final quieter = config.copyWith(skipFrames: 5, modelPath: () => null);

// Controller.
await controller.flipCamera();
final (:min, :max) = controller.value.zoomRange;
final elapsed = controller.recordingElapsed; // pause-aware
```

Detection boxes are reported in sensor orientation. Use `toUpright` before
reasoning about top, bottom, left or right as seen on screen, for example
when testing a box against a zone drawn over the preview.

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
  results: media.analysisStream,
  labelBuilder: (object, score) => l10n.categoryName(object),
)
```

## Automatic recovery

Cameras die mid-session — unplugged, claimed by another app, or shut
down by the OS under thermal pressure. The native sessions emit typed
events for all of these (`camera_disconnected`, `camera_error`,
`camera_pressure_shutdown`); `DuetCameraRecovery` turns them into the
documented reaction so your app does not need its own state machine:

```dart
final recovery = DuetCameraRecovery(
  controller: controller,
  onRecovering: (attempt) => showSnack('Reconnecting… ($attempt)'),
  // Analysis/streaming configs are app-specific, so restart them here.
  onRecovered: () => controller.startFrameAnalysis(myConfig),
  onGaveUp: (error) => showError(error.message),
)..start();
```

Each attempt tries the **soft** fix first (`startPreview` — sufficient
for Android disconnects, which drop the session to `initialized`), then
escalates to a **hard** re-initialize replaying your last `initialize`
call, with doubling backoff up to `maxAttempts`. iOS
`camera_interrupted`/`camera_runtime_error` are excluded by default —
the platform resumes those itself.

### Why the camera went away

A lost or refused camera arrives as `CameraUnavailable`, a
`CaptureError` with a typed `reason`, and a camera that is free again
arrives as `CameraAvailable`, a `CaptureInfo`:

```dart
media.cameraUnavailableStream.listen((lost) {
  switch (lost.reason) {
    case DuetCameraLossReason.disabled:
      showCameraOff('Camera blocked while the screen is locked');
    case _ when lost.reason.isContention:
      showCameraOff('Camera in use by another app');
    case _:
      showCameraOff(lost.message);
  }
});
media.cameraAvailableStream.listen((_) => controller.startPreview());
```

`disabled` means the system refused the camera by policy: the app is
covered (keyguard, screen saver) without a camera foreground service, a
device policy disables the camera, or sensor privacy is on; reopen once
the app is visible. On Android, `CameraAvailable` follows a loss to
another client
(`disconnected`, `inUse`, `maxCamerasInUse`) once the camera service
reports the camera free; on a Pixel, face unlock opens the front camera
on every wake and closes it again after unlocking. On iOS it is sent when
a session interruption ends.

## Cookbook

Task-oriented guides with complete, working snippets:

- [Selfie recorder](doc/cookbook/selfie_recorder.md) — mirrored front
  camera, AE/AF lock, flash photos, HEVC and timelapse clips.
- [Security camera](doc/cookbook/security_cam.md) — person-triggered
  recording, detection zones, adaptive cadence, thermal awareness and
  auto-recovery.
- [Dual vlog](doc/cookbook/dual_vlog.md) — both cameras live, two
  synchronized files or one composited picture-in-picture clip.
- [Detection doorbell](doc/cookbook/detection_doorbell.md) — on-device
  person detection with snapshots, event-driven JPEG streaming, per-class
  actions and model hot-swap.

## Saving to the gallery

Captures land in app-private directories; `saveToGallery` copies a
finished photo or video into the device gallery and returns its
identifier:

```dart
final id = await media.saveToGallery(
  path,
  album: 'DuetMedia',            // Pictures/<album> or Movies/<album>
  latitude: lat, longitude: lng, // optional — from YOUR location source
);
```

- **Android**: scoped MediaStore insert — no permission on API 29+
  (below 29 the app must hold `WRITE_EXTERNAL_STORAGE`). Coordinates are
  written into the photo's EXIF GPS tags.
- **iOS**: photo-library add — declare `NSPhotoLibraryAddUsageDescription`;
  coordinates attach as the asset's PhotoKit location (photos and
  videos). The album parameter shapes Android's folder layout only.
- Not supported on macOS.

## Model asset setup

Two separate costs, often confused:

| | What it is | Where it comes from | Size |
|---|---|---|---|
| **Runtime** | The TFLite interpreter every model runs on | `duet_media_detection`, if you depend on it | 4.27 MB (Android) / 4.49 MB (iOS) |
| **Model** | The weights — EfficientDet-Lite0 etc. | You, at a file path | your choice (~4.5 MB for Lite0 int8) |

Neither is bundled by default, and they are independent: without
`duet_media_detection` the runtime is absent and no model will load;
with it, you still have to supply a model.

The model is loaded from a **file path**, not a Flutter asset. Either
bundle a model as an asset and copy it to disk once, or download it on
first use (see the example app, which downloads
[EfficientDet-Lite0](https://www.kaggle.com/models/tensorflow/efficientdet)
— Apache-2.0, © The TensorFlow Authors — into the app-support directory).
Downloading is usually the better trade: it keeps the model out of your
store listing and lets you swap it without a release.
Any single-input object-detection model with the standard
boxes/classes/scores/count output signature works.

Check `supportsObjectDetection` before you spend a download:

```dart
final caps = await media.queryDeviceCapabilities();
if (!caps.supportsObjectDetection) {
  // This build has no runtime — motion and human analysis still work.
  return;
}
await ensureModelDownloaded();
```

### Choosing a model

Accepted input formats: **uint8** (fully-quantized, recommended) and
**float32** ([1,H,W,3]; pixels are fed as `(v - 127.5) / 127.5`, the
standard SSD/EfficientDet float-export contract). fp16-quantized models
expose float32 I/O, so they work too. The input size is read from the
model — any EfficientDet-Lite variant loads unmodified.

Measured on a Pixel 7 Pro (XNNPACK, 4 threads — see
`baselines/pixel-7-pro.md` for methodology):

| Model | Input | Inference | Notes |
|-------|-------|-----------|-------|
| EfficientDet-Lite0 int8 | 320×320 | **~42 ms** | the measured default; ~15 fps analysis single-camera |
| EfficientDet-Lite1 int8 | 384×384 | not yet measured | expect roughly 1.5–2× Lite0 (scales with input area + depth) |
| EfficientDet-Lite2 int8 | 448×448 | not yet measured | expect roughly 2.5–3.5× Lite0; pair with `analysisLoadTarget` |

Run the example app's flask-button benchmark with your model to get real
numbers before committing to a variant — estimates above are
input-area scaling, not measurements. Related knobs on
`DuetFrameAnalysisConfig`: `detectionThreshold` (score floor),
`maxDetections` (1–64 boxes per frame, default 16),
`analysisLoadTarget` (auto-tunes cadence to a CPU budget), and
`preferredDelegate` (the auto ladder is XNNPACK → CPU; NNAPI measured
~10× slower than XNNPACK on Tensor G2 and is opt-in only).

## Architecture

Federated plugin, six packages. You depend on one or two of them; the
rest are resolved for you.

| Package | Role | Native it ships |
|---|---|---|
| **`duet_media`** | Public facade — this package. The three libraries, controller, recovery, preview widget, tracker, zones, overlays | none |
| `duet_media_platform_interface` | The contract: Pigeon schema + models (detection types included — they are just data) | none |
| `duet_media_android` | Camera2 sessions, recording engines, GL compositor, foreground service, and the C++ core | `libduet_media_native.so`, ~470 KB/ABI |
| `duet_media_ios` | AVFoundation sessions, writer, the same C++ core | linked into your app binary, ~1 MB |
| `duet_media_macos` | AVFoundation, the TFLite-free subset of the C++ core | linked into your app binary |
| **`duet_media_detection`** | **Optional.** The detection runtime, and nothing else — no Dart API, no native sources of its own | **the TFLite runtime, 4.27 MB (Android) / 4.49 MB (iOS)** |

Only the two bold packages go in your `pubspec.yaml`. The three platform
implementations are pulled in automatically by `duet_media`; adding them
by hand does nothing.

**The C++ detection core is shared, not duplicated.** Motion, human
heuristics, the resampler, the bridge and the object detector are one
set of sources vendored byte-identically into each platform package
(`tools/check_native_sync.sh` fails the build on drift), compiled by the
standard plugin build — CMake/NDK on Android, the CocoaPods target on
Apple. Analysis therefore runs on the camera thread as a function call,
never a channel round-trip.

### Why the runtime is a separate package

The C++ core is small; the TensorFlow Lite runtime it drives is not.
Splitting them lets a camera-only app skip **4.27 MB per ABI on Android
and 4.49 MB on iOS** while keeping motion, human and low-light analysis,
which do not touch TFLite at all.

It is a separate *package* rather than a build flag because Flutter
resolves one implementation per platform — two packages both claiming
to implement Android cannot coexist. `duet_media_detection` sidesteps
that by implementing **nothing**: it declares no `implements:`, carries
no Dart API, and exists only to bring `com.google.ai.edge.litert`
(Android) and `TensorFlowLiteC` (iOS) into the build. Its Kotlin and
Swift classes are empty registrars, present because Flutter wants a
plugin class.

What that buys, and what it costs:

- Android binds the TFLite C API with `dlopen`/`dlsym` at model-load
  time, so `libduet_media_native.so` has no link-time dependency on the
  runtime and loads identically with or without it.
- iOS cannot do the same — `TensorFlowLiteC` is a static framework — so
  the choice is made at `pod install` time instead. Same pubspec
  gesture, different binding moment; see
  [Detection runtime](#detection-runtime-litert--tensorflow-lite).
- Either way `queryDeviceCapabilities().supportsObjectDetection` tells
  you which build you are in, so nothing has to be inferred from a
  failed model load.

### What is NOT in any package: the model

The detection **model** has never been bundled by this plugin, in any
configuration — see [Model asset setup](#model-asset-setup). It is
loaded from a file path you provide, so its size is yours to choose
(EfficientDet-Lite0 int8 is ~4.5 MB) and it can be downloaded on first
use rather than shipped. The 4.3-4.5 MB above is the *runtime*, a
separate cost that every model shares.

[license_badge]: https://img.shields.io/badge/license-MIT-blue.svg
[license_link]: https://opensource.org/licenses/MIT
[very_good_analysis_badge]: https://img.shields.io/badge/style-very_good_analysis-B22C89.svg
[very_good_analysis_link]: https://pub.dev/packages/very_good_analysis
