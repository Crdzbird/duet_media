# duet_media_macos

The macOS (AVFoundation) implementation of [`duet_media`][duet_media].

## Usage

This package is [endorsed][endorsed_link], which means you can simply use
`duet_media` normally. This package will be automatically included in your app
when you do, so you do not need to add it to your `pubspec.yaml`.

However, if you `import` this package to use any of its APIs directly, you
should add it to your `pubspec.yaml` as usual.

## Scope (deliberately reduced vs iOS/Android)

Desktop hardware lacks most of the mobile camera stack, so this
implementation supports a deliberately reduced feature set:

| Feature | macOS support |
| --- | --- |
| Single-camera preview (Flutter texture) | Yes |
| Photo capture | Yes |
| Video recording (pause/resume) | Yes |
| JPEG frame streaming | Yes |
| Frame analysis: motion detection | Yes |
| Frame analysis: human detection (heuristic) | Yes |
| Frame analysis: TFLite object detection | No — the TensorFlowLiteC pod is iOS-only; a configured `modelPath` emits a `model_load_failed` error event |
| Dual camera | No — `initialize` with dual mode fails; capabilities report `supportsDualCamera: false`, `maxDualResolution: null` |
| switchCamera | Yes — swaps between attached cameras (built-in and USB webcams) |
| Torch | No — fails with `torch_unavailable` (macOS `AVCaptureDevice` has no torch) |
| Zoom | No — fails with `unsupported`; capabilities report `minZoom`/`maxZoom` as `null` |
| Focus point / exposure point | No — fails with `unsupported` |
| Auto-capture (timed / frame interval) | Yes |
| Detection auto-actions (photo / recording / streaming) | Effectively no — auto-actions are triggered by object detection, which is unavailable on macOS, so they never fire |

Additional desktop semantics:

- `sensorOrientation` is `0` — desktop cameras are upright, so no rotation is
  applied to recordings or streamed frames.
- A single display-rotation event of `0` degrees is emitted once at startup;
  macOS windows do not rotate.
- Cameras are identified by their AVFoundation `uniqueID`. A camera whose
  position is not front/back (the common case on desktops) is reported with
  `lensDirection: external`.

The host app must declare `NSCameraUsageDescription` (and
`NSMicrophoneUsageDescription` for audio recording) in its `Info.plist`, and
enable the `com.apple.security.device.camera` /
`com.apple.security.device.audio-input` entitlements when sandboxed.

[duet_media]: https://github.com/Crdzbird/duet_media
[endorsed_link]: https://flutter.dev/to/endorsed-federated-plugin
