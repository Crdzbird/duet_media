# duet_media - Improvement Plan

Produced from a four-track code review (Dart/API + packaging, Android, iOS, C++/model)
on 2026-06-11. Every finding cites real code. Phases are ordered by
risk-to-users / effort; tracks within a phase can run in parallel.

> **STATUS (verified 2026-07-06): this plan has been executed.** The cited
> line numbers refer to the pre-fix tree; the current tree (commits `88fbb67`
> + `1a1960a`) already contains the fixes. Phase 1 was re-verified
> item-by-item against current code:
>
> - 1.1 - outputs bound by index, full 4-tensor signature validated at load
>   (`object_detector.cpp` `object_detector_load`)
> - 1.2 - `CaptureCallback.onCaptureFailed` + photo watchdog in both Kotlin
>   sessions
> - 1.3 - `JPEG_ORIENTATION` on stills, `setOrientationHint` on videos,
>   computed at capture/start time
> - 1.4 - `setOnErrorListener`/`setOnInfoListener` wired to Dart error
>   events; max-duration/filesize routes through the normal stop path
> - 1.5 - `MediaFileWriter` latches append failures, checks `writer.status`,
>   deletes partial files, reports the underlying error
> - 1.6 - `detector_last_error()` in the C ABI; Kotlin (`FrameAnalyzer` ->
>   `onModelLoadError`) and Swift (`onAnalyzerError`) surface it to Dart
> - 1.7 - input dims/type read after `AllocateTensors`; non-`[1,H,W,3]`/
>   non-uint8 models rejected with a message
> - 1.8 - start-failure paths release prepared recorders (both recorders in
>   dual); dual recorder start gated on both sessions configured
>
> Spot checks confirm later phases landed too (camera-thread confinement,
> explicit multicam connections + interruption observers + `hardwareCost`
> budgeting on iOS, dual-resolution clamping, XNNPACK + letterbox resize,
> Pigeon `@async`, consumer ProGuard rules, native bridge embedded per
> package). All four Dart test suites pass as of this verification.
>
> **Correction (2026-07-06, second pass):** a deeper 4-track review the same
> day found that iOS items adjacent to 2.3/2.4 were NOT fully done (the
> shared single-slot photo capture and `captureOutput` state sync remain -
> tracked as follow-ups), and it surfaced new findings beyond the plan's
> scope. That second pass also: fixed the Android capture-orientation
> formula (was inverted for landscape), the dual-session pipeline rebuild
> that killed live recordings, the start/stop-mid-configuration races,
> photo capture identity (timestamp + camera matching), stills ignoring
> zoom/torch/metering, the state-clobbering of non-fatal errors in Dart,
> and the SSD `count`-tensor phantom-detection bug; moved TFLite inference
> off the camera/capture threads on both platforms (latest-wins workers);
> added cached tap tables + margin-only fill + direct-tensor resample in
> the C++; hardened the JNI boundary (length validation); added host-side
> native unit tests (`tools/native_tests`), a two-copy sync guard
> (`tools/check_native_sync.sh`, both in CI); and shipped detection
> bounding boxes to Dart plus the interactive `DuetCameraPreview` /
> `DuetDetectionOverlay` widgets and zoom-range capabilities.

## Phase 1 - Silent-failure bugs (small fixes, big trust wins)

Things that fail without telling anyone, or corrupt output while reporting success.

| # | Fix | Evidence | Effort |
|---|-----|----------|--------|
| 1.1 | Bind detector output tensors by `TFLite_Detection_PostProcess` index (boxes/classes/scores/count), not the `[0,1]`-range heuristic - person-only scenes make both tensors qualify and detection can silently die | `object_detector.cpp:81-88` | S |
| 1.2 | Photo capture wedge: pass a `CaptureCallback` so `onCaptureFailed` clears `pendingPhoto` + fails the Dart future; add watchdog timeout | `SingleCameraSession.kt:303`, `DualCameraSession.kt:404` | S |
| 1.3 | Set `CaptureRequest.JPEG_ORIENTATION` on stills and `MediaRecorder.setOrientationHint` on videos (sensor orientation + display rotation - the plugin already tracks it) | `SingleCameraSession.kt:294-303`, `DuetMediaPlugin.kt:52-59` | M |
| 1.4 | Wire `MediaRecorder.setOnErrorListener`/`setOnInfoListener` -> error events (ENOSPC / encoder death currently silent, then corrupt file reported as success) | `SingleCameraSession.kt:758-775` | S |
| 1.5 | iOS `MediaFileWriter`: check `writer.status`/`append` results; `finishWriting` returns nil URL unless `.completed` | `MediaFileWriter.swift:174,181-193` | S |
| 1.6 | Surface model-load/inference failures: `detector_last_error(ctx)` in the C ABI; Kotlin/Swift emit an analysis error to Dart (bad modelPath currently degrades to motion-only with zero signal) | `bridge.cpp:27-38`, `FrameAnalyzer.kt:84` | S |
| 1.7 | Read input tensor dims/type after `AllocateTensors` instead of hardcoding 320/uint8 (a lite2/float model "loads" then produces permanent 0 detections) | `object_detector.cpp:20,127-128` | S |
| 1.8 | Recording-start failure paths: release prepared recorders, rebuild preview (currently leaks recorder + dead preview; dual leaks primary recorder when secondary throws) | `SingleCameraSession.kt:779-819`, `DualCameraSession.kt:261-279` | M |

## Phase 2 - Threading model consolidation (kills bug classes, not bugs)

| # | Fix | Evidence | Effort |
|---|-----|----------|--------|
| 2.1 | **Native use-after-free**: `FrameAnalyzer.stop()` closes the JNI detector while a frame may be mid-inference on the camera thread - post `detector.close()` to `cameraHandler`; document destroy-vs-detect contract in `bridge.h` | `FrameAnalyzer.kt:89-92,123` | S |
| 2.2 | Android: confine ALL session state to the camera handler (post every public entry point), deleting the @Volatile check-then-act races (pendingPhoto clobber, stopRecording double-entry, streamer-vs-autostop orphaning). State is currently mutated from 3 threads (main for sync Pigeon handlers, executor for async, camera handlers for timers) | `SingleCameraSession.kt:273-288,217-225,556-571`, `DuetMediaPlugin.kt:108-152` | L |
| 2.3 | iOS: route all `CameraSessionProtocol` entry points through `sessionQueue` (recording/analyzer/auto-capture state currently mutated on plugin cameraQueue, read on capture queues - Swift data races) | `DuetMediaPlugin.swift:281`, `DualCameraSession.swift:146,175,344` | M-L |
| 2.4 | iOS: per-capture photo delegate objects keyed by `AVCapturePhotoSettings.uniqueID` (single-slot completion is clobbered by concurrent manual + front + back detection photos; wrong cameraId/directory attribution) | `DualCameraSession.swift:46-50,287,525,870` | M |

## Phase 3 - iOS hardware readiness (before the first physical iPhone run)

Simulator has no camera and no multicam: none of this code has ever executed.

| # | Fix | Evidence | Effort |
|---|-----|----------|--------|
| 3.1 | Rewrite multicam wiring with `addInputWithNoConnections`/`addOutputWithNoConnections` + explicit `AVCaptureConnection` per camera (implicit connections with two video inputs are ambiguous/likely-failing) | `DualCameraSession.swift:826-856` | M |
| 3.2 | Session interruption/runtimeError/background observers (phone call, Control Center, FaceTime kill the session permanently today); restart on `.mediaServicesWereReset`; state events to Dart | no `NotificationCenter` usage in either session | M |
| 3.3 | Orientation + mirroring: `AVAssetWriterInput.transform` from device orientation, `connection.isVideoMirrored` for front, real `rotationDegrees` into `FrameStreamer` (recordings currently play sideways; stream frames carry nil rotation) | `MediaFileWriter.swift:141`, `DualCameraSession.swift:680` | M |
| 3.4 | Multicam cost budgeting: prefer binned formats, check `hardwareCost <= 1.0` and downgrade in a loop; observe system pressure/thermal state and throttle fps | `DualCameraSession.swift:768-852` | M-L |
| 3.5 | Audio: make the writer's audio input optional - front writer is video-only today but still configures a starved AAC track (or tee audio to both) | `DualCameraSession.swift:926-930`, `MediaFileWriter.swift:144-153` | S |

## Phase 4 - Android device compatibility

Works on the Pixel 7 Pro by luck; guaranteed-stream tables say otherwise elsewhere.

| # | Fix | Evidence | Effort |
|---|-----|----------|--------|
| 4.1 | Clamp dual resolutions to the checker's own `maxDualResolution` (720p) - manager currently defaults primary to 1080p; validate via `isSessionConfigurationSupported` before configuring; reconsider the always-attached photo surface in dual sessions | `CameraSessionManager.kt:68-70`, `DeviceCapabilityChecker.kt:96`, `DualCameraSession.kt:979-1077` | M |
| 4.2 | Single-mode recording: max-resolution JPEG photo surface pushes PRIV+PRIV+YUV+JPEG(max) past LIMITED-device tables - size it down or detach during recording | `SingleCameraSession.kt:792,833-872` | M |
| 4.3 | Dual open partial failure: close the camera that DID open; replace the 5s latch (which blocks the shared executor) with callback-driven continuation | `DualCameraSession.kt:232-240` | M |
| 4.4 | Disconnect recovery: stop recording cleanly, release recorder, emit a distinct state so Dart can re-init (stale captureSession/mediaRecorder left behind today) | `SingleCameraSession.kt:148-158` | M |
| 4.5 | Dual recording: gate recorder `start()` on BOTH sessions configured; don't `sendVideoFileReady` when `stop()` threw | `DualCameraSession.kt:1095-1120` | M |
| 4.6 | `pauseRecording` should pause/extend the auto-stop timer (paused recordings are killed mid-pause when the window elapses) | `SingleCameraSession.kt:192-201` | S |

## Phase 5 - Performance

| # | Fix | Evidence | Effort |
|---|-----|----------|--------|
| 5.1 | Android: pooled YUV/NV21/JPEG buffers + dedicated encode thread (3 fresh ByteArrays + NV21 + JPEG per frame on the camera callback thread today) | `SingleCameraSession.kt:604-609`, `FrameStreamer.kt:132-156` | M |
| 5.2 | iOS: native `detect_motion_bgra` sampling the 160x120 grid directly (current Swift `extractGrayscale` walks/allocates full-res per frame - ~8MB per call at 4K); merge the luminance pass | `FrameAnalyzer.swift:321-348` | S-M |
| 5.3 | iOS: JPEG encode off the capture queue (1-deep latest-frame queue) | `FrameStreamer.swift:65-89` | S-M |
| 5.4 | XNNPACK delegate + threads knob in the C library (2-3x on int8 EfficientDet; hardcoded 2 threads, no delegate today) | `object_detector.cpp:118-119` | M |
| 5.5 | Letterbox + 2x2 area-average resize into the model input (current nearest-neighbor + aspect squash costs mAP, hurts small/distant persons most); evaluate lite2 after 5.4 | `object_detector.cpp:159-267` | M |

## Phase 6 - API polish & tests

| # | Fix | Evidence | Effort |
|---|-----|----------|--------|
| 6.1 | `DuetFrameAnalysisConfig` object - the 13-param `startFrameAnalysis` is duplicated across 4 signatures with re-duplicated defaults | `duet_media.dart:157-186` + 3 more | M |
| 6.2 | Camera table-stakes: torch (pairs with the low-light signal!), zoom, tap-to-focus/expose, `enableAudio` on recording, orientation lock | absent from entire Pigeon surface | L |
| 6.3 | Mark `startFrameAnalysis`/`startStreaming`/auto-capture `@async` (model load currently answers synchronously on the platform thread) | `pigeons/duet_media_api.dart:429-447` | S |
| 6.4 | Typed error codes (cameraInUse, permissionDenied, storageFull, sessionInterrupted...) documented on `CaptureError.code`; normalize state names; expose `Stream<DuetRecordingState>` | `duet_capture_event.dart:56-71` | M |
| 6.5 | Fix the `DuetStreamConfig()` vs `startStreaming()` duration-default trap (explicit default config silently auto-stops at 10s) | `duet_stream_config.dart:13` vs `duet_media.dart:197-200` | S |
| 6.6 | Harden the FlutterApi handler (no force-unwraps on native events; unknown event types != errors); fix `{unknown}`-only allowlist becoming "accept everything" | `method_channel_duet_media.dart:76-91,357-360` | S |
| 6.7 | Real tests: HostApi-mock tests for mapping/state logic (seam already exists); native unit tests for the detector parser | `method_channel_duet_media_test.dart` (22 lines) | M-L |

## Phase 7 - Publishing readiness

| # | Fix | Evidence | Effort |
|---|-----|----------|--------|
| 7.1 | Resolve the `guard_nest_native` out-of-tree dependency (vendor the C++/JNI/pod into the platform packages, or publish it first) - THE extraction blocker | both platform pubspecs, `build.gradle:46`, podspec | L |
| 7.2 | 16KB page alignment: replace vendored 4KB-aligned `libtensorflowlite_jni.so` with official >=2.16.1/LiteRT AAR; bump compileSdk | ELF headers verified 4KB; `CMakeLists.txt:38` | M |
| 7.3 | Metadata sweep: pubspec descriptions/homepage/repository, podspec placeholders (`example.com`, BSD-vs-MIT mismatch, version drift), LICENSE copyright + per-package copies, CHANGELOGs, real README in `duet_media/` | `duet_media/pubspec.yaml:2-4`, `duet_media_ios.podspec:11-14`, `LICENSE:3` | M |
| 7.4 | Example model: download at startup instead of bundling 4.4MB in the pub archive; add EfficientDet attribution | `example/assets/models/` | S |
| 7.5 | ProGuard consumer rules keeping `ni.devotion.guard_nest_native.NativeDetector` (JNI registration silently no-ops under R8 today) | `jni_bridge.cpp:243-250` | S |
| 7.6 | Two-copy sync guard: the podspec references a `sync-native` Makefile target that doesn't exist; add the script + CI checksum (copies are identical today - by discipline only) | `guard_nest_native.podspec:17-18` | S |

---

## Suggested execution order

1. **Phase 1 + 2.1** in one pass (~1 session) - all S/M, removes every silent failure.
2. **Phase 3** before any physical-iPhone work; pair with the first device run to validate.
3. **Phase 2.2/2.3** (threading) as dedicated focused efforts - they touch everything, do them without feature work in flight.
4. **Phase 4** next time another Android device is available to test against.
5. **Phases 5-7** in any order; 7.1/7.2 are prerequisites for the standalone release.

## Verified healthy (no action)

Federated plugin wiring (`default_package`, `implements:`), per-stream native detector contexts, stride/bounds math in the C++ (clamped everywhere), MediaFileWriter queue confinement + strong-self finalize, FlutterCameraTexture buffer swap, deadlock audit clean on both platforms, per-package CI workflows.
