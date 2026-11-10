# duet_media

A Flutter federated plugin for single and dual-camera video capture with photo capture during recording.

[![style: very good analysis][very_good_analysis_badge]][very_good_analysis_link]
[![License: MIT][license_badge]][license_link]

## Features

- **Single-camera** video capture (default) on all devices
- **Dual-camera** simultaneous front + back capture (opt-in, device-dependent)
- **Photo capture** during recording (on-demand or automatic timed/frame-interval)
- **Live preview** via Flutter `Texture` widgets (zero-copy GPU rendering)
- **Interactive preview widget** (`DuetCameraPreview`): pinch-to-zoom with
  latest-wins gesture coalescing, tap-to-focus/expose with an animated focus
  ring, double-tap zoom reset, rotation/mirroring handled for you
- **Live detection overlay** (`DuetDetectionOverlay`): bounding boxes +
  labels for every on-device detection, painted in the preview's own
  coordinate space
- **On-device detection**: native motion analysis plus optional TFLite object
  detection (person/class allowlist, consecutive-hit filter, per-camera target).
  The TFLite runtime lives in a separate package, so a camera-only app
  leaves it out and ships 4.27 MB (Android) / 4.49 MB (iOS) lighter
- **Detection auto-actions**: composable take-photo / record-video /
  stream-frames, each following the camera that detected
- **JPEG frame streaming** (manual or detection-triggered), frames tagged with
  their source camera
- **Camera controls**: torch, zoom, tap-to-focus, exposure point
- **In-place camera switching** (`switchCamera`): flip front/back on a
  single-camera session without re-initializing — the texture and preview
  survive, no black frame
- **Surface-lifecycle safe** (Android): previews rebuild automatically when
  Flutter destroys/recreates the surface on app background/resume
  (Impeller), and a live recording keeps encoding while backgrounded
- **Low-light reporting** with configurable luminance threshold
- **Orientation correction** via sensor orientation degrees
- **Pause/resume** recording
- Type-safe Pigeon bindings (no raw MethodChannel serialization)

## Platform Support

| Feature | Android | iOS | macOS |
|---|---|---|---|
| Single camera | API 24+ | iOS 15+ | 10.15+ |
| Dual camera | API 30+ (device-dependent) | iOS 15+ (A12 Bionic+) | — |
| Default dual resolution | 720p @ 30fps | 1080p @ 30fps | — |
| Photo during recording | Yes | Yes | Yes |
| Motion / human / low-light analysis | Yes | Yes | Yes |
| Object detection | Opt-in (LiteRT) | Opt-in (TensorFlowLiteC) | — |
| JPEG frame streaming | Yes | Yes | Yes |
| Torch / zoom / focus point | Yes | Yes | — |

## Installation

```yaml
dependencies:
  duet_media:
    path: packages/duet_media/duet_media
  # Optional: adds the TFLite runtime for object detection. Leave it out
  # and the app ships 4.27 MB (Android) / 4.49 MB (iOS) lighter, with
  # motion, human and low-light analysis still working.
  duet_media_detection:
    path: packages/duet_media/duet_media_detection
```

Read `queryDeviceCapabilities().supportsObjectDetection` to tell the two
builds apart at runtime. [`examples/`](examples) has both configurations
as runnable apps — `camera_only` and `detection`, identical but for that
one dependency. On iOS the choice is made during `pod install`,
so adding or removing the package needs one (`flutter run` does it).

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

## Quick Start

### Single Camera

```dart
import 'package:duet_media/duet_media.dart';

final media = DuetMedia();

// 1. Query device capabilities
final caps = await media.queryDeviceCapabilities();
final back = caps.cameras.firstWhere(
  (c) => c.lensDirection == DuetLensDirection.back,
);

// 2. Initialize with single-camera mode
final textures = await media.initialize(
  mode: SingleCameraMode(cameraId: back.id),
);

// 3. Start preview
await media.startPreview();

// 4. Use Texture widget in your widget tree
Texture(textureId: textures.primary);
```

### Interactive preview with detection overlay

`DuetCameraPreview` wraps the raw texture with orientation correction and
gestures (pinch-to-zoom, tap-to-focus, double-tap zoom reset). Its
`overlay` slot sits inside the preview's rotation and mirror, which is the
texture space detection boxes are reported in, so `DuetDetectionOverlay`
lines up with the pixels and still draws its labels upright:

```dart
DuetCameraPreview(
  media: media,
  textureIds: textures,
  minZoom: back.minZoom ?? 1.0,
  maxZoom: back.maxZoom ?? 8.0,
  overlay: DuetDetectionOverlay(
    results: media.analysisStream,
    cameraId: back.id,
  ),
);
```

Pass the stream itself and pick the camera with `cameraId`. A stream
filtered inline is a new object on every build and makes the overlay
resubscribe each time its parent rebuilds.

Bounding boxes for every above-threshold detection arrive on
`DuetAnalysisResult.detections` (normalized to the analyzed frame), so you
can also build custom overlays. `DuetCameraDescription.minZoom`/`maxZoom`
report the camera's real zoom range for slider UIs.

### Dual Camera

```dart
final caps = await media.queryDeviceCapabilities();

if (caps.supportsDualCamera) {
  final front = caps.cameras.firstWhere(
    (c) => c.lensDirection == DuetLensDirection.front,
  );
  final back = caps.cameras.firstWhere(
    (c) => c.lensDirection == DuetLensDirection.back,
  );

  final textures = await media.initialize(
    mode: DualCameraMode(
      frontCameraId: front.id,
      backCameraId: back.id,
    ),
    // Conservative resolution for dual mode
    primaryResolution: const DuetResolutionConfig(
      preset: DuetResolutionPreset.hd720,
    ),
    secondaryResolution: const DuetResolutionConfig(
      preset: DuetResolutionPreset.hd720,
    ),
  );

  await media.startPreview();

  // Two Texture widgets side by side
  Row(
    children: [
      Expanded(child: Texture(textureId: textures.primary)),
      Expanded(child: Texture(textureId: textures.secondary!)),
    ],
  );
}
```

### Orientation Correction

The `DuetTextureIds` includes `primaryOrientation` and `secondaryOrientation` (clockwise degrees). Apply rotation in your widget:

```dart
RotatedBox(
  quarterTurns: textures.primaryOrientation ~/ 90,
  child: Texture(textureId: textures.primary),
);
```

### Recording

```dart
// Start recording
await media.startRecording();

// Pause / resume
await media.pauseRecording();
await media.resumeRecording();

// Stop recording — listen for the file path
media.captureEventStream.listen((event) {
  if (event case VideoFileReady(:final filePath, :final cameraId)) {
    print('Video saved: $filePath (camera: $cameraId)');
  }
});
await media.stopRecording();
```

### Photo Capture

```dart
// On-demand photo
final path = await media.takePicture();

// In dual mode, specify which camera
final frontPath = await media.takePicture(cameraId: front.id);

// Automatic timed capture (every 3 seconds)
await media.startAutoCapture(
  const TimedPhotoCapture(interval: Duration(seconds: 3)),
);

// Automatic frame-interval capture (every 30 frames)
await media.startAutoCapture(
  const FrameIntervalPhotoCapture(frameCount: 30),
);

// Stop auto-capture
await media.stopAutoCapture();

// Listen for auto-captured photos
media.captureEventStream.listen((event) {
  if (event case PhotoCaptured(:final filePath, :final cameraId)) {
    print('Photo: $filePath (camera: $cameraId)');
  }
});
```

### Lifecycle

```dart
// Stop preview
await media.stopPreview();

// Release all resources
await media.dispose();
```

## API Reference

### DuetMedia

| Method | Description |
|---|---|
| `queryDeviceCapabilities()` | Discover cameras and dual-camera support |
| `initialize(mode, primaryResolution?, secondaryResolution?)` | Set up camera session, returns texture IDs |
| `startPreview()` | Start live preview |
| `startRecording({outputDirectory?})` | Start video recording |
| `pauseRecording()` | Pause recording |
| `resumeRecording()` | Resume recording |
| `stopRecording()` | Stop recording (emits `VideoFileReady` event) |
| `stopPreview()` | Stop preview |
| `dispose()` | Release all resources |
| `takePicture({cameraId?})` | Capture a single photo |
| `startAutoCapture(config)` | Start automatic photo capture |
| `stopAutoCapture()` | Stop automatic photo capture |
| `captureEventStream` | Stream of `DuetCaptureEvent` |
| `state` | Current `DuetRecordingState` |

### Types

| Type | Description |
|---|---|
| `SingleCameraMode` | Standard single-camera configuration |
| `DualCameraMode` | Simultaneous front + back cameras |
| `DuetResolutionPreset` | `sd480`, `hd720`, `fhd1080`, `uhd2160` |
| `DuetResolutionConfig` | Resolution preset + FPS |
| `DuetDeviceCapabilities` | Available cameras, dual-camera support, max resolutions |
| `DuetTextureIds` | Flutter texture IDs + orientation degrees |
| `DuetCaptureEvent` | `VideoFileReady`, `PhotoCaptured`, `StateChanged`, `CaptureError` |
| `DuetPhotoCaptureConfig` | `TimedPhotoCapture`, `FrameIntervalPhotoCapture` |
| `DuetRecordingState` | `DuetUninitialized`, `DuetInitialized`, `DuetPreviewing`, `DuetRecording`, `DuetPaused`, `DuetError` |

### State Machine

```
Uninitialized -> Initialized     (initialize)
Initialized   -> Previewing      (startPreview)
Previewing    -> Recording       (startRecording)
Recording     -> Paused          (pauseRecording)
Paused        -> Recording       (resumeRecording)
Recording     -> Previewing      (stopRecording)
Paused        -> Previewing      (stopRecording)
Previewing    -> Initialized     (stopPreview)
Any           -> Uninitialized   (dispose)
```

## Architecture

Federated plugin with 6 packages. An app depends on `duet_media`, plus
`duet_media_detection` if it wants object detection; the rest resolve
automatically.

```
duet_media/                         # Public facade (DuetMedia class)
duet_media_platform_interface/      # Abstract contract + Pigeon schema
duet_media_android/                 # Kotlin/Camera2 + the C++ core
duet_media_ios/                     # Swift/AVFoundation + the same C++ core
duet_media_macos/                   # AVFoundation, TFLite-free subset
duet_media_detection/               # OPTIONAL — the TFLite runtime, nothing else
```

`duet_media_detection` implements no platform (deliberately no
`implements:`) and has no Dart API. It exists only to carry the
detection runtime, which is what lets an app choose whether to ship it —
two packages claiming the same platform could not coexist under
Flutter's one-implementation-per-platform rule, but a package that
implements nothing can sit alongside them. Omitting it saves **4.27 MB
per ABI on Android and 4.49 MB on iOS** (measured; iOS saves a little
more because its opt-in is compile-time and drops the detector source
too, while Android keeps it compiled and merely finds no runtime to
`dlopen`).

The **model** is separate again, and has never been bundled: it is
loaded from a file path the app supplies, so its size is the app's
choice and it can be downloaded on first use.

### Data Flow

```
Flutter Texture widget  <--GPU-->  SurfaceProducer (Android) / FlutterTexture (iOS)
DuetMedia (Dart)  <--Pigeon-->  DuetMediaHostApi (Kotlin/Swift)
Native session    --FlutterApi-->  captureEventStream (Dart)
```

- **Frames**: zero-copy GPU path via `TextureRegistry` (never cross the channel)
- **Commands**: type-safe Pigeon `@HostApi` (Dart -> Native)
- **Events**: type-safe Pigeon `@FlutterApi` (Native -> Dart)
- **Heavy work**: dispatched to background threads (Android `Executor`, iOS `DispatchQueue`)

## Dual-Camera Requirements

### Android
- API 30+ (Android 11)
- Device must support `getConcurrentCameraIds()` (flagship 2020+)
- Guaranteed resolution: 720p per camera

### iOS
- iOS 15+ with A12 Bionic chip (iPhone XS/XR 2018+)
- `AVCaptureMultiCamSession.isMultiCamSupported` must return `true`
- Typical resolution: 1080p per camera

Always check `queryDeviceCapabilities().supportsDualCamera` before using `DualCameraMode`. The plugin throws `PlatformException` with code `DUAL_CAMERA_NOT_SUPPORTED` if the device cannot handle it.

[coverage_badge]: duet_media/coverage_badge.svg
[license_badge]: https://img.shields.io/badge/license-MIT-blue.svg
[license_link]: https://opensource.org/licenses/MIT
[very_good_analysis_badge]: https://img.shields.io/badge/style-very_good_analysis-B22C89.svg
[very_good_analysis_link]: https://pub.dev/packages/very_good_analysis

## Native detection bridge

The frame-analysis C++ (motion, human heuristic, TFLite object detection)
is embedded in the platform packages and compiled automatically by the
plugin's own build — CMake/NDK on Android, the CocoaPods target on Apple.
Adding `duet_media` as a dependency is the entire setup; there is nothing
native to install or configure. The sources are vendored byte-identically
into each platform package and `tools/check_native_sync.sh` fails the
build if the copies drift.

The TensorFlow Lite runtime it drives is **not** part of that, and not
vendored here. It comes from each platform's package manager via
`duet_media_detection`: the `com.google.ai.edge.litert:litert` AAR on
Android and the `TensorFlowLiteC` pod on iOS. Same C API and XNNPACK
delegate on both — only the packaging differs, since Google publishes no
LiteRT CocoaPod.

Because the runtime is the expensive half (4.27 MB on Android against
the C++ core's 430 KB), it is the part an app opts into:

- **Android** binds the ~18 TFLite C API functions with
  `dlopen`/`dlsym` at model-load time, so `libduet_media_native.so`
  carries no link-time dependency on it. Whether the runtime is in the
  APK is purely a packaging question, decided by the pubspec.
- **iOS** cannot do that — `TensorFlowLiteC` is a static framework, so
  its symbols are linked in at build time. The podspec resolves the same
  pubspec question during `pod install` instead
  (`DUET_MEDIA_DETECTION=0|1` overrides it), and prints which
  configuration it chose.
- **macOS** has never compiled the object detector; it is the
  detection-free configuration the other two now borrow.

Without the runtime, `startFrameAnalysis(modelPath: ...)` reports
`model_load_failed` carrying "TFLite is not linked" and everything else
keeps working. `queryDeviceCapabilities().supportsObjectDetection`
reports the state directly, so it never has to be inferred from that
failure — on Android it reflects whether the `dlopen` actually
succeeded, not merely how the code was compiled.

Both configurations are held by CI: `tools/detection_free_build.sh`
asserts zero `tensorflowlite` entries in an Android APK built without
the package, and `tools/detection_free_ios.sh` asserts zero TFLite
symbols in the iOS binary — each with a positive control, so a broken
artifact cannot pass by containing nothing.

See [duet_media/README.md](duet_media/README.md#detection-runtime-litert--tensorflow-lite)
for version pinning, per-ABI size, and what to do when an app already
depends on another TFLite copy.
