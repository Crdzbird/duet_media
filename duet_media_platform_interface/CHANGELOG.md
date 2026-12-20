# 1.0.0

The first stable release.

- A failed call also arrives as a `CaptureError` in `captureEventStream`. `quietly` runs
  calls without that.
- `DuetErrorCode` has every code that native code sends: `cameraNotReady`,
  `invalidCameraId`, `torchUnavailable`, `focusPointUnsupported`,
  `exposurePointUnsupported`, `noAnalysis` and `gallerySaveFailed` are new.
- `initialize` takes `audioEnabled`. Classes that implement it need the parameter.
- `CaptureInfo.previewSize` tells when the preview of a camera has another size, which
  Android sends after a flip and when a dual session goes smaller.
- `DuetTextureIds.copyWith` replaces the sizes.

# 0.15.0

- No changes. The version follows the other packages.

# 0.14.0

- No changes. The version follows the other packages.

# 0.13.0

- `DuetResolutionPreset.sd480` is 640 x 480, which is what the platforms use.
- The documentation of `DuetStreamFrame.rotationDegrees`, `droppedFrames` and
  `DuetCompositeConfig.pipPosition` says what they mean now.

# 0.12.0

- No change in the API. Every model, every area of `DuetMediaPlatform` and every
  mapping has its own file.

# 0.11.0

- The generated Swift code goes to `duet_media_darwin`. No API change.

# 0.10.0

- `DuetPowerProfile.eco` sets `analysisThreads` to 1 and `performance` to 4.

# 0.9.0

- No changes. The version follows the other packages.

# 0.8.0

- **Breaking:** `DuetFrameAnalysisConfig.camera` and `DuetStreamConfig.camera`
  are nullable and null by default, and `copyWith(camera:)` takes a getter.
- `DuetErrorCode.analysisCameraUnavailable`.

# 0.7.0

- **Breaking:** needs Flutter 3.44 or newer, and equatable 3.
- Pigeon 31. The async methods keep the callback form on the native side, so a
  platform implementation does not need coroutines or Swift concurrency.
- `preferredDelegate` documents that `'nnapi'` behaves like null.

# 0.6.0

- `VideoFileReady.hasAudio`: true when the finished file holds the
  microphone sound (an audio track with samples), read by the platform
  from the file itself. Defaults to false, also when an older native side
  sends nothing. The Pigeon `ApiCaptureEvent` carries it as `hasAudio`.
- Docs: every recording carries the sound, both files of a dual camera
  recording and composited and MediaCodec engine recordings included,
  unless `audioEnabled` is false or it is a timelapse.
- `CameraUnavailable`, a `CaptureError` subtype for a camera that was lost
  or refused, with a typed `reason` (`DuetCameraLossReason`):
  `disconnected` (evicted by a higher-priority client such as face unlock,
  or removed), `inUse`, `maxCamerasInUse`, `disabled` (refused by policy,
  for example while the app is covered by the keyguard or a screen saver),
  `notAvailableInBackground` and `systemPressure` (iOS), `deviceError`,
  `serviceError`, `permissionDenied` and `unknown`. The error codes stay
  the existing ones (`camera_disconnected`, `camera_error`,
  `camera_interrupted`, `camera_runtime_error`), so code that matches on
  `CaptureError` or its `code` keeps working.
- `CameraAvailable`, a `CaptureInfo` subtype sent when a camera lost to
  another client is free again, so an app can reopen it.
- `DuetCameraLossReason.isContention` tells the reasons that end on their
  own (another client holds the camera) from the ones that need the app
  visible again or a restart.
- Pigeon: `ApiCaptureEvent.reason` and the `cameraAvailable` event type.
  The wire format changed, so the platform packages have to come from the
  same release.
- `DuetStreamConfig.live` takes a `DuetLiveFrameSettings`: the size,
  aspect ratio and JPEG quality of the live frame stream, separate from
  frame analysis.
  - `DuetLiveFrameSize.longEdge(pixels)` or
    `DuetLiveFrameSize.bounds(width:, height:)`.
  - `DuetLiveAspectRatio.fourByThree`, `sixteenByNine`, `square`,
    `free(widthOverHeight)` or `sensor` (the default, no crop).
  - `jpegQuality` (default 70) replaces `DuetStreamConfig.jpegQuality`
    when `live` is set, and `maxWidth` is ignored.
  Null (the default) keeps the stream exactly as before.
- `DuetStreamFrame.sourceWidth` and `sourceHeight` (the camera output a
  frame was cut from) and `droppedFrames` (frames the stream replaced
  because the encoder was still busy, latest wins).
- Pigeon: `ApiLiveFrameConfig`, `ApiStreamConfig.live`, and
  `ApiStreamFrame.sourceWidth`, `sourceHeight` and `droppedFrames`. The
  wire format changed, so the platform packages have to come from the
  same release.
- `copyWith` on `DuetFrameAnalysisConfig`, `DuetStreamConfig`,
  `DuetDetectionActions` and `DuetResolutionConfig` (as extensions).
  Nullable fields take a getter, so `modelPath: () => null` clears one.
- Config constructors assert their documented ranges in debug builds:
  thresholds 0.0 to 1.0, JPEG quality 1 to 100, positive fps and widths,
  `analysisLoadTarget` 0.05 to 0.9, `analysisThreads` 1 to 8.
- `DuetFrameAnalysisConfig.forProfile` takes `motionThreshold`
  (default 0.05), so a profile-built configuration can set motion
  sensitivity. Its documentation now states what the value means:
  the fraction of the 160x120 analysis grid whose luma changed by more
  than `motionDeadZone`, with motion reported when that fraction is
  strictly greater than the threshold.
- `MethodChannelDuetMedia` no longer closes its event streams in
  `dispose()`. A listener attached before a dispose and initialize cycle
  keeps receiving events from the new session.
- `DuetFrameAnalysisConfig` equality now includes `analysisThreads`,
  `modelOnMotionOnly`, `modelKeepAlive`, `powerProfile`,
  `analysisDutyCycle` and `suspendWhenIdle`.
- A rejected `setAnalysisSuspended` from idle-suspension is logged instead
  of failing unhandled, and `stopFrameAnalysis` and `dispose` clear the
  idle-suspension state.
- `DuetDeviceCapabilities.maxConcurrentCameras` (floor 1),
  `.concurrentCameraSets`, `.supportsConcurrentCameras`,
  `.camerasFacing()`, and `DuetCameraDescription.physicalCameraIds`,
  with the matching `ApiConcurrentCameraSet` wire class. The
  concurrency fields are nullable on the wire; a host predating them
  falls back to `supportsDualCamera ? 2 : 1`, which is what the old
  format could express.
- `DuetDeviceCapabilities.supportsObjectDetection`, and the matching
  `ApiDeviceCapabilities` field. Nullable on the wire so a host that
  predates it still decodes; absent maps to `false`.
- Removed the `avoid_positional_boolean_parameters` ignore above
  `setTorch`; the lint does not fire there and Flutter 3.50.0 reports the
  ignore as unnecessary. No API change.

# 0.5.0

- `DuetDeviceCapabilities.backCamera` / `.frontCamera` /
  `.cameraFacing()` / `.cameraById()` / `.hasFrontCamera`.
# 0.4.0

- `DuetPowerProfile` + `DuetFrameAnalysisConfig.forProfile(...)`, and a
  `powerProfile` field carried to the platform (only `eco` changes
  native behavior: it biases the thermal ladder).
- `DuetFrameAnalysisConfig.modelOnMotionOnly` / `modelKeepAlive` gate
  inference on motion.
- `DuetFrameAnalysisConfig.analysisThreads` caps the inference thread
  pool; null keeps the platform auto policy.
- `DuetFrameAnalysisConfig.analysisDutyCycle` (`DuetAnalysisDutyCycle`)
  runs analysis in bursts; `suspendWhenIdle` plus `setAnalysisSuspended`
  suspend it while nothing observes the results.
- `initialize(previewEnabled:)` for analysis-only sessions.

  **Breaking for platform implementations**: `initialize` takes an extra
  `previewEnabled` argument and the contract adds `setAnalysisSuspended`.

# 0.3.0

- Background-recording contract: `DuetBackgroundRecording` (notification
  title/text/icon) on `startRecording`, plus the
  `background_recording_unavailable` and
  `recording_finalized_in_background` error codes.
- `startPreview` no longer overwrites a `DuetRecording`/`DuetPaused`
  state with `DuetPreviewing` - a recording that outlives a
  backgrounding stays reported as recording.

  **Breaking for platform implementations**: `startRecording` takes an
  extra `background` argument.

# 0.2.0

First published release; consolidates all pre-release work.

- Platform contract for single and dual-camera capture (initialize, preview,
  recording, photos) with Pigeon-generated type-safe bindings.
- Frame-analysis contract: `DuetFrameAnalysisConfig` (model path, thresholds,
  allowlist, consecutive hits, camera target) and `DuetDetectionActions`
  (photo/recording/streaming auto-actions).
- Streaming contract: `DuetStreamConfig` and `DuetStreamFrame`.
- Camera-controls contract: torch, zoom (with ramp duration), focus and
  exposure point, focus/exposure mode locks, exposure compensation,
  flash mode, target fps and stabilization.
- Recording contract: codec, bitrate, duration cap, audio toggle,
  recording engine, timelapse speed, and composite (picture-in-picture /
  side-by-side) configuration.
- `saveToGallery(filePath, album, latitude, longitude)` for copying a
  finished capture into the device gallery.
- Capability contract: per-camera zoom, exposure-compensation and frame
  rate ranges (`maxFps`, `maxHighSpeedFps`), and flash availability.
- State machine (`DuetRecordingState`), capture events, error codes, and
  low-light analysis results.
