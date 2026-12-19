# Frame streaming

[Back to the README](../README.md)

Sends camera frames as JPEG pictures, for a server, a second screen or
`Image.memory`. It is independent of the detection, and runs until you stop it or
for a fixed `duration`:

```dart
await controller.startStreaming(
  const DuetStreamConfig(
    camera: DuetDetectionCamera.both, // stream both cameras at once
    fps: 5,
    jpegQuality: 70,
    maxWidth: 640,
  ),
);

controller.streamFrameStream.listen((frame) {
  // frame.jpegBytes, frame.cameraId, frame.rotationDegrees
  // ready for Image.memory(...) or upload to a backend
});

await controller.stopStreaming();
```

### Live frame size

Without further settings a stream sends what the analysis path sees, which
is 320x240 on Android. `DuetStreamConfig.live` sets the size, the aspect
ratio and the JPEG quality of the live frames on their own, without
changing what detection analyzes:

```dart
await controller.startStreaming(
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

controller.streamFrameStream.listen((frame) {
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

Frames never queue up. An older frame that still waits for the encoder is
dropped for the newer one, and while the app has not handled the last two
frames, new ones are dropped too. `droppedFrames` counts both.

`startStreaming` replaces the active config, so calling it again changes
a running stream.
