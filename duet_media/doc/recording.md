# Recording and photos

[Back to the README](../README.md)

## Recording and photos

```dart
// Fixed-length clip, resolved to the finished file.
final video = await media.recordFor(const Duration(seconds: 10));

// Or drive it manually. stopRecording() returns when the platform
// accepts the stop; the file arrives later, once the container is
// finalized, stopRecordingAndAwaitFile() waits for it.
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

// Typed streams for the common cases, no filtering by hand:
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

Two things happen when a recording starts, and both are deliberate:

- On Android the camera gets a new set of outputs, so the preview stands still for
  about a quarter of a second, and the video begins 0.2 to 0.3 seconds after
  the call. `startRecording` returns before that, and the state is `DuetRecording`
  from then on. Call it a moment early when the first instant matters.
- On iOS the microphone already belongs to the session while the preview runs, so
  that a recording starts without such a pause. iOS shows its microphone indicator
  during the preview for that reason. Nothing is recorded until
  `startRecording`.

When a recording breaks, for example because the disk is full, an error with the
code `recording_failed` arrives and `stopRecordingAndAwaitFile` fails with the same
code. A phone call on iOS pauses a recording, which goes on in the same file when
the camera comes back.

## Recording in the background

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
supported mechanism, and it requires a visible, ongoing notification.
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
the recording, because Android 12+ forbids starting a camera-type service
from the background. It stops when the recording ends by any path, including the
`maxDuration` auto-stop and thermal shutdown.

Also keep your own lifecycle handling from tearing the session down.
Both halves matter, since restarting a preview you never stopped is just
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
backgrounds and offers no exemption for camera capture. There is no
`UIBackgroundModes` entry that grants it. Passing `background` is
therefore harmless but has no effect: instead, an in-flight recording is
**finalized** when the app backgrounds, and a `CaptureInfo` with code
`recording_finalized_in_background` explains why, followed by the usual
`VideoFileReady`. That is deliberate: a writer left open across the
suspension yields a file with no moov atom, so you would lose the clip
entirely rather than keep a shorter one.

## Saving to the gallery

Captures land in app-private directories; `saveToGallery` copies a
finished photo or video into the device gallery and returns its
identifier:

```dart
final id = await media.saveToGallery(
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
