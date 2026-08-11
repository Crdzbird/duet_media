# 0.6.0 (unreleased)

- Reports `supportsObjectDetection` in `queryDeviceCapabilities()`,
  read from the native bridge so it tracks how the pod was actually
  built. `TensorFlowLiteC` is still an unconditional dependency here —
  a static framework has no runtime-binding seam — so this reports
  `true` today.

# 0.5.0

- No functional changes; released in lockstep with the federated
  packages. The 0.5.0 changes are Dart-side ergonomics (a split public API and convenience helpers); nothing in this package changed.

# 0.4.0

- Motion-gated inference, duty-cycled analysis and idle suspension are
  implemented symmetrically with Android.
- `previewEnabled` is accepted and documented as a no-op: iOS feeds
  preview and analysis from one `AVCaptureVideoDataOutput`, so there is
  no separate preview stream to switch off.

# 0.3.0

- Recordings are finalized when the app enters the background: iOS
  suspends capture with no exemption available, and a writer left open
  across the suspension produces an unplayable file. Reported as a
  `recording_finalized_in_background` info event alongside the usual
  `VideoFileReady`.

# 0.2.0

First published release; consolidates all pre-release work.

- AVFoundation single-camera and AVCaptureMultiCamSession dual-camera
  (front + back) capture on supported devices (iOS 15+).
- Video recording with pause/resume, bitrate/duration caps, and photo
  capture during recording; H.264/HEVC, timelapse, and the session frame
  rate carried into the writer.
- Native TFLite frame analysis via an embedded C/C++ detection bridge
  compiled with the pod, linking the `TensorFlowLiteC` pod resolved by
  CocoaPods — with per-camera analysis, class allowlist, consecutive-hit
  filtering, and detection auto-actions.
- `saveToGallery`: PhotoKit add-only authorization
  (`NSPhotoLibraryAddUsageDescription`) with the capture location
  attached to photos and videos alike.
- CVPixelBuffer-to-JPEG frame streaming off the capture queue.
- Torch, zoom, focus/exposure point controls; low-light reporting.
