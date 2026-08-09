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
