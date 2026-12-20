# Recording and photos

[Back to the README](../README.md)

`controller` is the one that `DuetCamera` gives to its `builder`, or your own
`DuetCameraController`.

## Photos

```dart
final path = await controller.takePicture(flash: DuetFlashMode.auto);
```

The photo is in the cache folder of your app, and so is every video. The system may
empty that folder, so copy what you want to keep, or
[save it to the gallery](#saving-to-the-gallery). A video can go somewhere else right
away, with `startRecording(outputDirectory: folder)`.

One every three seconds, until you stop it:

```dart
await controller.startAutoCapture(
  const TimedPhotoCapture(interval: Duration(seconds: 3)),
);
controller.photoStream.listen((photo) => print(photo.filePath));

await controller.stopAutoCapture();
```

## Video

```dart
await controller.startRecording();
final video = await controller.stopRecordingAndAwaitFile();
print(video.filePath);
```

`stopRecording()` returns at once, and the file is finished a moment later.
`stopRecordingAndAwaitFile()` waits for it. `recordFor(const Duration(seconds: 10))`
does all three steps.

| Parameter of `startRecording` | What it does |
|---|---|
| `maxDuration` | Stops by itself |
| `codec: DuetVideoCodec.hevc` | Files about half as big |
| `videoBitrate` | Bits per second, when the default is not right |
| `audioEnabled: false` | No sound in this recording. For none at all, [open the camera without](../README.md#permissions) |
| `outputDirectory` | The folder for the file, which has to exist |
| `timelapseSpeed: 8` | Eight minutes become one |
| `composite` | Both cameras in one video, see the [dual vlog](cookbook/dual_vlog.md) |
| `background` | Goes on while the app is hidden, see [below](#recording-in-the-background) |

`pauseRecording()` and `resumeRecording()` keep one file. A recording that ends by
itself, because of `maxDuration`, heat or a detection, arrives in
`controller.videoFileStream` like any other, and in `controller.value.lastVideo`.

Every recorded file carries the microphone sound: on both platforms, with
either Android engine, in both files of a dual camera recording and in a
composited one. Two things record without it: `audioEnabled: false`, and
a timelapse (sped-up sound is noise). `VideoFileReady.hasAudio` says
whether the finished file holds an audio track with sound in it, so an
app never has to guess from the platform or the mode:

```dart
final video = await controller.stopRecordingAndAwaitFile();
if (!video.hasAudio) print('recorded without sound');
```

Two things happen when a recording starts, and both are deliberate:

- On Android the camera gets a new set of outputs, so the preview stands still for
  about a quarter of a second, and the video begins 0.2 to 0.3 seconds after
  the call. `startRecording` returns before that, and the state is `DuetRecording`
  from then on. Call it a moment early when the first instant matters.
- On iOS the microphone already belongs to the session while the preview runs, so
  that a recording starts without such a pause. iOS shows its microphone indicator
  during the preview for that reason. Nothing is recorded until
  `startRecording`. A camera opened with `audioEnabled: false` does neither.

When a recording breaks, for example because the disk is full, an error with the
code `recording_failed` arrives and `stopRecordingAndAwaitFile` fails with the same
code. A phone call on iOS pauses a recording, which goes on in the same file when
the camera comes back.

Stop a recording before your page closes. A controller that is disposed ends it without
telling you: Android keeps the file, and iOS and macOS throw it away.

A recording can also fail before it starts, because the camera or the encoder refuses
it. The reason comes on `controller.errorStream`, and `stopRecordingAndAwaitFile`
then fails at once with the same code instead of waiting.

## Recording in the background

By default a recording ends when the app leaves the foreground. On
Android it can survive, via a foreground service:

```dart
await controller.startRecording(
  background: const DuetBackgroundRecording(
    notificationTitle: 'Recording',
    notificationText: 'Tap to return to the app',
  ),
);
```

Android denies camera access to background apps, so this is the only
supported mechanism, and it requires a visible, ongoing notification.
The plugin declares the service; **your app must declare the
permissions** in `AndroidManifest.xml`. They are not in the plugin, because Google
Play asks every app that has them for an explanation:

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
the recording, because Android 12+ forbids starting a camera-type service
from the background. It stops when the recording ends by any path, including the
`maxDuration` auto-stop and thermal shutdown.

`DuetCamera` and `DuetCameraLifecycle` leave such a recording alone when the app is
hidden. If you handle the app lifecycle yourself, do not stop the preview while
`controller.keepsRecordingInBackground` is true.

**iOS cannot do this.** AVFoundation suspends capture when an app
backgrounds and offers no exemption for camera capture. There is no
`UIBackgroundModes` entry that grants it. Passing `background` is
therefore harmless but has no effect: instead, an in-flight recording is
**finalized** when the app backgrounds, and a `CaptureInfo` with code
`recording_finalized_in_background` explains why, followed by the usual
`VideoFileReady`. That is deliberate: a writer left open across the
suspension yields a file with no moov atom, so you would lose the clip
entirely rather than keep a shorter one.

## Saving to the gallery

Captures land in the cache folder of the app; `saveToGallery` copies a
finished photo or video into the device gallery and returns its
identifier:

```dart
final id = await controller.saveToGallery(
  path,
  album: 'DuetMedia',            // Pictures/<album> or Movies/<album>
  latitude: lat, longitude: lng, // optional, from YOUR location source
);
```

- **Android**: scoped MediaStore insert, no permission on API 29+
  (below 29 the app must hold `WRITE_EXTERNAL_STORAGE`). Coordinates are
  written into the photo's EXIF GPS tags.
- **iOS**: photo-library add, declare `NSPhotoLibraryAddUsageDescription`;
  coordinates attach as the asset's PhotoKit location (photos and
  videos). The album parameter shapes Android's folder layout only.
- Not supported on macOS.
