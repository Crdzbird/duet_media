# duet_media_darwin

The iOS and macOS implementation of [`duet_media`][duet_media]. An app gets it with
`duet_media` and does not need to name it in its `pubspec.yaml`.

Works with Swift Package Manager and with CocoaPods.

## What works where

| Feature | iOS 15+ | macOS 10.15+ |
| --- | --- | --- |
| Preview, photos, video with pause and resume | Yes | Yes |
| Switching cameras | Yes | Yes, also USB cameras |
| Two cameras at once | Yes, iPhone XS/XR or newer | No |
| Frame streaming, auto capture | Yes | Yes |
| Motion, human and low-light analysis | Yes | Yes |
| Object detection and its actions | With `duet_media_detection` | With `duet_media_detection`, Swift Package Manager and macOS 12 |
| Torch, zoom, focus, exposure | Yes | No, fails with `unsupported` or `torch_unavailable` |
| HEVC, timelapse, composite recording, saving to the photo library | Yes | No |

On macOS, cameras are upright, so `sensorOrientation` is 0 and the display
rotation is always 0. A camera that is neither front nor back, which is usual on a
Mac, has `lensDirection: external`.

## Permissions

`Info.plist` needs `NSCameraUsageDescription`, `NSMicrophoneUsageDescription` to
record sound and, on iOS, `NSPhotoLibraryAddUsageDescription` to save to the photo
library. iOS closes an app that asks for the camera without them.

A sandboxed macOS app also needs the entitlements
`com.apple.security.device.camera` and `com.apple.security.device.audio-input`.

## Source layout

`darwin/duet_media_darwin/Sources/duet_media_darwin` has the code that both
platforms share, with `iOS/` and `macOS/` for the rest. `duet_media_native` is the
C++ core, a copy of the one in `duet_media_android`.

[duet_media]: https://github.com/Crdzbird/duet_media
