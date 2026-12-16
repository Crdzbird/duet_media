# duet_media - Performance & Feature Roadmap

Drafted 2026-08-07 from the 2026-07-06 four-track review, the host-side
benchmarks, and the first Pixel 7 Pro hardware session. Supersedes the
(fully executed) IMPROVEMENT_PLAN.md as the forward-looking plan.

Two hard lessons already paid for, baked in as rules:

1. **Measure on device before optimizing.** The separable+NEON resampler
   was predicted at 3-5x and measured **1.0x** on an out-of-order core -
   the gather-bound horizontal pass dominates at 6:1 downscale and SIMD
   cannot touch it. Every performance item below is gated on a device
   measurement, and Phase P0 builds the harness that makes those
   measurements cheap.
2. **iOS has one hardware run of zero.** Nothing iOS-perf gets optimized
   before the deferred correctness batch (S4 mirror composition, S6/S7
   writer dimensions, S15 thermal, S20 mic-at-init) is validated on a
   physical iPhone. Optimizing unvalidated code is building on sand.

---

## Part 1 - Performance

### P0. Measurement infrastructure (prerequisite for everything)

The library currently has zero on-device observability. Build once, use
for every item below and for regression-guarding releases.

| # | Item | Detail | Effort |
|---|------|--------|--------|
| P0.1 (done) (platform-side; C++ ATrace still open) | Native stage timers | Cheap `ATrace`/`os_signpost` sections + a rolling per-stage us accumulator in the C++ core (resample, invoke, motion) and the platform frame paths (plane copy, JPEG encode, writer append). Zero overhead when disabled. | S |
| P0.2 (done) (`getPerfStats` pull API) | Perf event surface | Opt-in `DuetPerfStats` stream (or field on `DuetAnalysisResult`): analyzed-fps, dropped-frame ratio from the latest-wins gates, per-stage timings, thermal status. Lets the example (and users) see cost live; lets us A/B changes on device without a debugger. | M |
| P0.3 (done) (overlay + scripted flask-button runner) | On-device benchmark mode | Example-app screen that runs scripted scenarios (preview-only / analysis / streaming / recording / dual, N seconds each) and dumps a comparable report. This is how every claim below gets accepted or rejected. | M |
| P0.4 (done) Pixel (single+dual - baselines/pixel-7-pro.md; iPhone pending) | Baseline capture | Run P0.3 on the Pixel 7 Pro (and an iPhone when available); commit the numbers. All later work quotes deltas against this file. | S |

**Success gate for the whole roadmap:** no perf PR merges without a
before/after from P0.3.

### P1. Frame-path cost (per analyzed/streamed frame)

Ordered by expected-value / risk given what we already know.

| # | Item | Why / evidence | Expected | Effort |
|---|------|----------------|----------|--------|
| P1.1 (no) measured, rejected (P5.7: 82 us/frame, 0.16% of analysis; see baselines/pixel-7-pro.md) | Kill the double plane copy (Android) | The session copies planes into reusable arrays, then `FrameAnalyzer.analyzeYuvFrame` copies AGAIN into staging (added for the async handoff). Rotate ownership of 2 buffer sets between session and analyzer instead - same safety, one copy (~1-2 MB/frame saved). | 0.5-1.5 ms/frame on LITTLE cores | M |
| P1.2 (no) measured, rejected with P1.1 (the JNI copy sits inside a 41 ms analyze budget that XNNPACK inference alone nearly fills) | Direct-ByteBuffer JNI entry points | Review finding CPP13, deferred: `GetByteArrayElements` may copy on ART. Add `GetDirectBufferAddress`-based overloads; combined with P1.1 the camera->native path approaches zero-copy. Gate: P0 numbers must show the copy actually costs on device. | measure first | M |
| P1.3 | iOS grayscale via vImage | S13: the human-detection path allocates + walks a full-res gray array per analyzed frame in Swift. vImage or reuse of a persistent buffer; better: feed native `detect_human` from the already-downsampled context grid (CPP16 - deletes the full-res walk entirely). | removes an 8 MB/frame alloc at 4K | S-M |
| P1.4 | Resampler: area-average pre-reduction | The honest fix for the gather-bound horizontal pass at >2:1 downscale: a 2x2 (or 4x4) box-filter pre-reduce is sequential-read, NEON-friendly, and *improves* detection quality at heavy minification (less aliasing). Changes bytes -> must be validated for mAP on-device with the real model, and differential-tested for the <=2:1 path which keeps exact bilinear. | 2-3x preprocessor (hypothesis) + quality win | M |
| P1.5 | Analysis-event batching knob | Per-analyzed-frame Pigeon messages encode on the main thread (S14). Add `analysisEventInterval`/coalescing (deliver latest at <=N Hz) for apps that only drive UI. Boxes overlay wants every event; default unchanged. | main-thread relief in dual mode | S |
| P1.6 | Streaming: hardware JPEG / smaller pipeline | Android `YuvImage` software-encodes every streamed frame. Evaluate `ImageReader(JPEG)` tap or MediaCodec JPEG; iOS already uses a reused `CIContext`. Gate on P0 numbers. | measure first | M |

### P2. Inference acceleration (likely the biggest single win)

The detector runs XNNPACK-CPU only. Inference dominates the analysis
budget (tens of ms) - a delegate that halves it beats every us-level
item above combined.

| # | Item | Detail | Effort |
|---|------|--------|--------|
| P2.1 (done) (Android on `com.google.ai.edge.litert:litert:1.4.2` from Maven - byte-identical to the vendored .so, sha256-verified; 19 MB + 14 headers deleted; iOS pod pinned `~> 2.17`, no LiteRT CocoaPod exists; device-verified XNNPACK 253/267 nodes, 46.2 ms/frame) | Migrate vendored TFLite -> LiteRT official artifacts | Replaces the hand-vendored 4KB-era `libtensorflowlite_jni.so` + header copies with maintained Maven/CocoaPods deps; unlocks GPU/NNAPI/CoreML delegates, shrinks repo, removes the two-copy C header burden for TFLite itself. Prereq for the rest of P2. | M-L |
| P2.2 (done) (measured on Pixel: NNAPI loses badly - auto is XNNPACK->CPU, NNAPI opt-in only; baselines/pixel-7-pro.md) | Delegate ladder with fallback | Try GPU delegate -> (Android) NNAPI / (iOS) CoreML -> XNNPACK, verified at model-load with a one-off timed smoke inference; report the chosen delegate in `detector_last_error`-style diagnostics + capabilities. Never crash on an unsupported graph - fall through. | M |
| P2.3 (done) (float32 inputs + maxDetections knob device-verified; input size already model-read; README model guide) | Model flexibility | Accept float32/float16 inputs (resampler already rejects them deliberately); expose input-size/threshold/max-detections knobs; document EfficientDet-Lite0/1/2 tradeoffs with P0-measured device numbers. | M |
| P2.4 (done) (`analysisLoadTarget` opt-in; on-device: target 0.3 -> skip=5, drops 52%->9%) | Frame-rate-aware skipping | Auto-tune `skipFrames` from measured inference time (target: analysis <= X% of frame budget) instead of a fixed N - the latest-wins worker already self-paces; this makes cadence predictable and battery-friendlier. | S |

### P3. Capture pipeline & lifecycle

| # | Item | Why | Effort |
|---|------|-----|--------|
| P3.1 (done) (completion-based release; no joins - device-verified dispose->re-init) | Async session teardown on re-init (K7, deferred) | `initialize()` can block the Android main thread up to ~2.3 s joining old teardown (mode switches!). Make teardown fully async with a completion, then create textures. Directly felt as app jank today. | M |
| P3.2 (done) Android (ladder device-verified via thermalservice override; iOS single-session S15 stays hardware-gated) | Thermal-adaptive quality (both platforms) | Android has *no* thermal handling; iOS single-session has none (S15). Use `PowerManager.getThermalHeadroom` / `ProcessInfo.thermalState`: shave analysis fps -> stream fps -> recording fps before the OS kills the session. Emit the existing informational events. | M |
| P3.3 | iOS writer dimensions (S6/S7) | Writers use requested target dims while the session may deliver 4:3/downgraded buffers -> anamorphic recordings; secondaryResolution resolved then ignored. Correctness *and* wasted encode budget. **Hardware-gated.** | M |
| P3.4 (done) spike (verdict below; engine behind `RecordingEngine`, opt-in via `startRecording(engine: mediaCodec)`) | Recording engine evaluation: MediaCodec/AVAssetWriter parity | Android's MediaRecorder limits us (no HEVC config surface here, coarse pause behavior, no per-frame control for future PiP composition). Spike a MediaCodec+MediaMuxer writer behind the same interface; decide with data. Prereq for F3.1. | L (spike M) |
| P3.5 (done) measured (Pixel 7 Pro: ~282 ms ->front / ~364 ms ->back tap->first-frame, inside the 400 ms budget; warm-open prototyped and REVERTED - no win, the cost is HAL-side stream teardown, not thread serialization; native latency diagnostic retained - see baselines/pixel-7-pro.md) | Switch latency polish | Switch now resolves on first new-camera frame (correct); measure tap->frame latency in P0.3 and, if >400 ms, keep the new device warm-opening while the old closes (Camera2 allows concurrent opens on most devices). | S-M |
| P3.6 (done) knob + measurement (`analysisThreads`; Pixel: dual = 3x single CPU, CPU-delegate = 4.5x, thread count flat 1-4 while throttled - default unchanged, cool-device sweep pending; baselines/pixel-7-pro.md) | Power/thermal budget controls | Devices run hot under sustained camera + inference: measured 68  degC idle-warm -> 89  degC on the big cores during the analysis benchmark on a Pixel 7 Pro. Inference threads were hardcoded (`min(4, cores/2)`) and doubled in dual mode. Expose `analysisThreads`, measure the CPU/latency trade, and document the power levers. | S-M |

### P5. Sustained power (the overheating track)

Opened 2026-08-09 after a user report of devices running hot, and the
P3.6 measurements that followed: a Pixel 7 Pro sat at 68  degC before the
benchmark and hit 89  degC during it, with the thermal ladder marching
skip 2 -> 4 -> 8. The knob sweep (P3.6) showed thread width is
second-order - CPU was flat across 1-4 threads. What the same run showed
clearly is that cost is structural, in this order:

| Workload | CPU (cores busy) |
|---|---|
| Motion+human only, no model | 0.20 |
| Model (XNNPACK), single camera | 0.40 |
| Model + recording | 0.69 |
| Model, dual camera | 1.20 |
| Model, CPU delegate | 1.78 |

So the strategy is not to make inference cheaper - it is to **run it
less often, on fewer streams, and only when it can pay for itself.**
Ordered by measured effect / effort. Each item lands with a
`cpu_cores` before/after from the P0.3 benchmark, per the roadmap gate.

| # | Item | Why / expected | Effort |
|---|------|----------------|--------|
| P5.1 (done) (`modelOnMotionOnly` + keep-alive; measured cool on Pixel: 0.76 -> 0.24 cores, -68%, at unchanged 15.1 fps analysis cadence - equals the motion-only floor) | **Motion-gated inference** | The asymmetry that costs the most: human detection already runs only `if (enableHumanDetection && motionDetected)`, but the TFLite model runs on EVERY analyzed frame whether the scene moved or not (`if (modelLoaded)`, Android FrameAnalyzer ~L452; iOS the same). Motion costs 0.7 ms; inference costs 42 ms cool and 88-116 ms hot. A static scene - tripod, doorbell, desk, i.e. exactly the sustained sessions that overheat - pays full inference to find nothing. Gate the model on motion with a keep-alive (force one inference every N seconds so a slow/static subject is not missed forever), opt-in. Expected: idle-scene analysis 0.40 -> ~0.20 cores, the measured motion-only floor. | S-M |
| P5.2 (done) device-confirmed (eco -62% analysis CPU vs performance, balanced -30%, same scene/run; on a STATIC scene gating alone matches eco at 4x the cadence - eco earns its keep on moving scenes) (`DuetFrameAnalysisConfig.forProfile`; eco = motion-gated + loadTarget 0.2 + 2 threads + thermal ladder biased one rung earlier; explicit args override) | **`DuetPowerProfile` (eco / balanced / performance)** | Every lever already exists (`analysisLoadTarget`, `skipFrames`, `analysisThreads`, `fps`, detection camera) but each app must discover and combine them. A profile presets a coherent combination - eco ~ loadTarget 0.2, 15 fps, single-camera analysis, motion-gated model. Also makes the thermal ladder *proactive*: today it waits for the device to get hot, then degrades. Cheap to build (composition), immediate relief, and the honest default answer to "why is my phone hot". | S |
| P5.3 (done) (one shared worker in BOTH mode; measured on Pixel: dual:single inference ratio 4.9x -> 2.3x - the serialization floor - and drops 19% -> 3-9%; CPU 1.44 -> 1.11 cores but across different thermal rungs, so latency/freshness is the defensible win, not joules-per-detection) | **Shared inference for dual mode** | Dual is 3x single (1.20 vs 0.40 cores) and worse than 2x because each analyzer spins its OWN interpreter and thread pool - 8 threads on 8 cores, contending (flagged in the 08-07 baseline, unaddressed). Serialize both cameras through one interpreter + one worker, alternating frames. Expected dual 1.20 -> ~0.7 cores, and lower latency variance. | M |
| P5.4 (done) (`analysisDutyCycle`, gated before any per-frame work on both platforms; power scales with the ratio) | **Duty-cycled analysis** | `analysisDutyCycle` (e.g. analyze 2 s in every 10) for monitoring apps that do not need continuous coverage. Linear power reduction with a directly stated cost - the honest knob for battery-first apps, and simpler to reason about than a cadence target. | S |
| P5.5 (done) (`suspendWhenIdle` + `setAnalysisSuspended`; driven by stream-listener count and whether auto-actions are configured, model stays loaded) | **Auto-suspend idle analysis** | If nothing subscribes to the analysis stream and no detection actions are configured, analysis is pure waste - an app that navigates away from its camera screen without calling `stopFrameAnalysis` keeps paying. Suspend when there is no consumer; resume on subscribe. | S |
| P5.6 (done) (`initialize(previewEnabled: false)`, Android single-camera: the capture session drops the preview target; iOS shares one video output so it is a documented no-op there) | **Analysis without a preview stream** | A detection-only session still runs a full preview stream into a texture nobody shows (background monitoring, service use). Each camera stream costs ISP bandwidth and power. Allow analysis-only sessions and document a 15 fps analysis floor. | M |
| P5.7 (done) measured, REJECTED (staging copy is 82 us/frame = 0.16% of the analysis budget; both copies together would save 0.40% - the 0.5-1.5 ms/frame prediction assumed full-res frames, but the analysis reader is a fixed 320x240/112 KB. Revisit only if analysis resolution becomes configurable) | **Frame-path copies (P1.1 + P1.2), re-justified on power** | Two full-frame copies per analyzed frame plus possible JNI array copies. Memory bandwidth is power on mobile, and these were previously deferred for lack of a metric - `cpu_cores` is now that metric. Re-measure with it before building. | M |

**Not doing** (measured twice, rejected): changing the default thread
count. P3.6 found CPU flat across 1-4 threads on a hot device, and the
cool re-run agreed - 0.59 -> 0.54 cores across 4 -> 1, smaller than the
0.27 spread between two runs of the SAME configuration. The knob stays
available for apps that want it. (Fewer threads is consistently ~19%
faster per inference, in both runs; that is a latency finding, not a
power one.)

### P4. Delivery & footprint

| # | Item | Why | Effort |
|---|------|-----|--------|
| P4.1 | Stream back-pressure option (B1) | JPEG frames are fire-and-forget; a slow consumer buffers unboundedly. Add `latestOnly` delivery (native holds 1, Dart acks) as opt-in. | M |
| P4.2 | Raw-frame streaming format | JPEG-only today. Optional NV21/BGRA (or YUV plane) delivery for consumers doing their own encode/ML - avoids decode-re-encode round trips. | M |
| P4.3 | Binary size audit | After P2.1: measure per-ABI .so + pod contribution; strip, LTO, and document the number in the README. | S |

---

## Part 2 - Features

### F1. Camera-controls parity (usability: table stakes vs. the official plugin)

All small-to-medium, all reuse the existing `CameraControlState` /
control-refresh machinery and capability plumbing:

- **F1.1 (done) Exposure compensation** - `setExposureOffset(ev)` + min/max/step
  in `DuetCameraDescription` (K23/S18).
- **F1.2 (done) Smooth zoom** - `setZoom(ramp:)`: `ramp(toVideoZoomFactor:)` on iOS; stepped
  per-frame `CONTROL_ZOOM_RATIO` interpolation on Android (K22/S17).
- **F1.3 (done) Focus/exposure lock** - `DuetFocusMode.locked` / AE lock; the
  long-press-to-lock gesture lands in `DuetCameraPreview` (Listener-based
  so it never steals a pinch pointer).
- **F1.4 (done) Photo flash** - one-shot flash for stills (today only torch);
  `hasFlash` exposed in capabilities.
- **F1.5 (done) FPS range control** - the config fps now pins
  `CONTROL_AE_TARGET_FPS_RANGE` / `activeVideoMin/MaxFrameDuration`
  (K24; single-session iOS - dual manages its own hardware-cost fps).
- **F1.6 (done) Stabilization control** - `DuetResolutionConfig.stabilization`
  off/standard/cinematic/auto (Android maps cinematic to ON).

### F2. Detection UX (differentiator: nobody else ships this integrated)

- **F2.1 (done) Stable track IDs** - greedy IoU matcher over `detections` in the
  platform interface (pure Dart, testable): boxes gain `trackId`, the
  overlay can animate boxes smoothly instead of popping. | M
- **F2.2 (done) Enter/exit events** - `DuetDetectionEvent(appeared/left, track)`
  derived from F2.1; apps get "person entered frame" without polling. | S
- **F2.3 (done) (Dart layer; native action-gating still open) Detection zones** - normalized ROI polygon(s) in the config;
  native filters box-center-in-zone before actions fire (doorbell/corner
  use cases). | M
- **F2.4 (done) (`perClassActions` map; winner class resolves override->default on all four sessions) Per-class actions** - today one action set for the allowlist;
  allow `{person: record, dog: photo}` maps. | M
- **F2.5 (done) (`setDetectionModel(path)`; atomic native swap - a failed load keeps the old model running) Model hot-swap** - `setDetectionModel(path)` without restarting
  analysis (the load already lives on the worker thread). | S
- **F2.6 (done) (animated overlay; goldens swapped for deterministic interpolation tests) Overlay polish** - animated box transitions (uses F2.1), per-class
  colors, score-fade; goldens for the painter. | S

### F3. Capture features (new capabilities)

- **F3.1 Composited dual recording (flagship)** - Stages 1-2 (done)
  DEVICE-VALIDATED: `DuetCompositeConfig` + Android GL compositor into
  the MediaCodec engine. Pixel run: one finalized file (6.4 s clip for
  6.5 s wall), ~30 fps composited render, mid-clip poster shows the
  front-camera inset (luma-matched to the live preview) over the back
  canvas. The stale-session guard needed a composite-aware fix (per-
  camera recorders are null in composite mode). `pipPosition` is in the
  recorded-canvas frame (documented). Stage 3 (iOS Metal) stays gated
  on the iOS hardware batch. | XL, staged
- **F3.2 (done) Timelapse & high-fps** - `startRecording(timelapseSpeed: 8)`:
  MediaRecorder captureRate / MediaCodec+iOS pts scaling; device-verified
  ~7 s wall -> 0.86-0.88 s clips on both Android engines. High-fps:
  `fps` now reaches the encoders (they hardcoded 30, which muxed a 60 fps
  feed at half speed), and `maxFps`/`maxHighSpeedFps` are reported per
  camera. Device-verified 60 fps end-to-end (ffprobe: 59.94 declared,
  59.5 actual; 30 fps control unchanged). 120/240 stay out of scope -
  they need a constrained high-speed session that cannot carry the
  analysis stream, so they are reported, not offered. | M-L
- **F3.3 (done) HEVC + bitrate/codec config** - `startRecording(codec: hevc)`
  (Android MediaRecorder HEVC on API 24+ with H.264 fallback below; iOS
  writer codec flag). Bitrate was already exposed. | S-M
- **F3.6 (done) Background recording** - `startRecording(background:)`:
  Android `camera|microphone` foreground service (plugin declares the
  service, app declares the permissions) keeps capture alive while
  backgrounded; iOS finalizes the clip instead, since AVFoundation
  suspends capture with no exemption. | M
- **F3.4 (done) Gallery/MediaStore save + EXIF** - `saveToGallery(path,
  album:, latitude:, longitude:)`: Android scoped MediaStore
  (IS_PENDING pattern; EXIF GPS into JPEGs), iOS PHPhotoLibrary
  add-only (PhotoKit location covers videos too), macOS unsupported.
  Device-verified via the hardware smoke (content:// URI asserted on
  the Pixel). | M
- **F3.5 (done) Video thumbnails** - `VideoFileReady.thumbnailPath` carries a
  JPEG poster frame (`<video>.thumb.jpg`; MediaMetadataRetriever /
  AVAssetImageGenerator, null on failure). | S

### F4. API ergonomics & adoption (usability)

- **F4.1 (done) `DuetCameraController`** - a `ValueListenable<DuetCameraValue>`
  controller wrapping the streams/state (zoom, torch, recording,
  activeCamera, lastError), mirroring the official plugin's ergonomics so
  UIs rebuild off one listenable. The raw streams stay for power users.
  This also fixes the example's hand-rolled `_isRecording` bookkeeping
  class of bugs (review D1). | M
- **F4.2 (done) Recovery helper** - `DuetCameraRecovery`: soft
  (startPreview) -> hard (controller.reinitialize replaying the last
  init) with doubling backoff; iOS self-recovering codes excluded by
  default. | S
- **F4.3 (done) Docs & cookbook** - four task-oriented guides
  (doc/cookbook/: selfie recorder, security cam, dual vlog, detection
  doorbell) linked from the README; dartdoc builds warning-free on both
  Dart packages (public_member_api_docs already enforced full
  coverage). | M
- **F4.4 (done) Publishing readiness** - publish_to removed, hosted
  constraints + pubspec_overrides.yaml monorepo wiring, pana 150/160
  (94% - homepage check pends on the repo going public), dry-runs
  clean, PUBLISHING.md with order + per-release checklist. | S
- **F4.5 (done) Hardware CI smoke** - integration_test lifecycle smoke
  (init->preview->photo->record+thumbnail+gallery->switch->dispose, no
  capture errors) + tools/hardware_smoke.sh (grant-loop survives the
  tooling's permission-dropping reinstall) + a disabled-until-registered
  self-hosted CI job; PASSING on the Pixel over Wi-Fi adb. | M

---

## Part 3 - Packaging: shipping only what the app uses (done)

Opened 2026-08-09, **closed 2026-08-11 - D1-D7 all done.** An app that
leaves `duet_media_detection` out of its pubspec ships **4.27 MB less
per ABI on Android and 4.49 MB less on iOS**, keeps motion, human and
low-light analysis, and can read
`queryDeviceCapabilities().supportsObjectDetection` instead of inferring
the state from a failed model load. Both configurations are defended by
CI, and the Android path is device-verified on a Pixel 7 Pro. The one
thing still gated is iOS *runtime* behaviour on a physical iPhone; the
builds are proven.

The 0.5.0 library split fixed the *import* surface,
not the *binary*: `package:duet_media/camera.dart` still pulls a build
that contains the TFLite runtime, because the runtime is compiled into
the platform packages regardless of which Dart library you import. A
camera-only app carries roughly **4.5 MB per ABI** it never executes.

### What is actually costing bytes

Measured from the example APK (`unzip -l`, 0.4.0):

| Artifact | arm64-v8a | armeabi-v7a | Source |
|---|---|---|---|
| `libtensorflowlite_jni.so` | 4.47 MB | 2.64 MB | LiteRT Maven AAR |
| `libduet_media_native.so` | 470 KB | 290 KB | this repo's C++ (motion, human, resample, object detector, bridge) |

So the prize is the TFLite runtime. Our own native library is small,
and most of it (motion, human, resample) is **not** detection - dropping
`object_detector.cpp` from it saves only a fraction of 470 KB. The
detection *model* is not bundled at all (the example downloads it), so
it is not part of this.

### The enabler already exists

`bridge.cpp` guards every TFLite call behind `#ifdef GUARD_NEST_TFLITE`
and degrades to a readable "TFLite is not linked on this platform"
error. **macOS already ships that configuration** and works, and
`tools/native_tests/run_tests.sh` builds the core without TFLite on the
host. A detection-free build is therefore not new engineering - it is an
existing, exercised configuration that Android and iOS do not currently
expose.

### The constraint that shapes the design

Flutter federated plugins resolve **one implementation per platform**.
Two packages that both declare an Android implementation of
`duet_media_platform_interface` cannot both register - so "core package
+ AI package, app picks" is not a free choice, and the frame path makes
it harder: analysis runs natively on the camera thread today, so moving
detection into a *separate plugin* would put a process/channel boundary
where a function call is, at a cost the P5 measurements say we cannot
afford (inference is 41 ms; a Dart round-trip per frame is not viable).

| # | Item | Detail | Effort |
|---|------|--------|--------|
| D1 (done) GO (spike measured **4.41 MB** on arm64; the SHIPPED mechanism delivers **4.27 MB** - the spike also dropped object_detector.cpp, which runtime binding keeps. Correction in baselines/pixel-7-pro.md - 18% of the app's native payload; 13.36 MB across all 3 ABIs, but a bundle ships one. 4.27 MB is the TFLite runtime, 148 KB our object detector. See baselines/pixel-7-pro.md) | **Measure the prize first** | Build the example twice (detection on/off) and compare per-ABI `.so` totals, APK, and app-bundle delivery size. Everything below is gated on this number being worth the complexity: ~4.5 MB/ABI is the expectation, but an app bundle already delivers one ABI, so the user-visible delta is what counts. Roadmap rule - no packaging change without a before/after. | S |
| D2 (done) Android (the D1 spike build passed the full hardware smoke - the native library loads and the camera path is intact with no TFLite present; iOS podspec variant still to prove) | **Prove the detection-free build on device** | Android: CMake without `object_detector.cpp`/`GUARD_NEST_TFLITE` and without the LiteRT dep. iOS: podspec without `TensorFlowLiteC`. Run the hardware smoke on both, and confirm `startFrameAnalysis(modelPath: ...)` fails with a clear `model_load_failed` rather than crashing - the macOS path already behaves this way. | M |
| D3 (done) decided: **candidate (d)**, runtime-bound symbols + a provider package (verdict and the header/symbol distinction below) | **Decide the opt-in mechanism** (design gate) | Three candidates, to be chosen with D1/D2 in hand: **(a) build flags** - one package per platform, detection enabled by a Gradle property + a CocoaPods subspec/env var. No new packages, no federated conflict, least code; opt-in lives in build config, which is less discoverable. **(b) parallel implementation packages** - `duet_media_android` + `duet_media_android_ai`, app endorses one. Idiomatic to pub, but needs verification that a non-endorsed implementation in the graph does not double-register. **(c) separate detection plugin** - cleanest packaging, rejected on the frame path unless a native-to-native handoff proves cheap. Write the verdict down with the reason, as with every other rejected option in this file. | M |
| D4 (done) device-verified on a Galaxy Tab Active5 Pro (SM-X356B): logcat `TFLite runtime bound: yes`, inference at **45.8 ms/frame, 10.1 fps, 0% drops** - XNNPACK's measured range and ~50x the motion-only floor, so the resolved pointers really are carrying inference. ELF `DT_NEEDED` reduced to liblog/libm/libdl/libc | **Implement the chosen mechanism (Android)** | Conditional native build + conditional LiteRT dependency; default stays detection-ON so existing apps are unaffected by an upgrade. | M |
| D5 (done) same pubspec gesture, different mechanism: the open question is answered **no** - a pod cannot set a sibling pod's build settings, so `duet_media_ios.podspec` detects the provider package itself at `pod install` time (`ios/.symlinks/plugins/`), with `DUET_MEDIA_DETECTION` as the override. Measured **4.49 MB** off the `Runner` binary and **0** TFLite symbols. Simulator/device builds verified on this Mac; on-iPhone runtime still gated | **Implement the chosen mechanism (iOS)** | Same, via subspec or podspec env var. macOS needs nothing - it is already detection-free. | M |
| D6 (done) `supportsObjectDetection` plumbed pigeon -> Dart model -> all three platforms. Android reports the honest runtime answer (`duet_tfl::available()` via a new `nObjectDetectionAvailable` JNI entry point), not the compile-time define. Verified in BOTH directions on a **Pixel 7 Pro** - `true` with `duet_media_detection`, `false` without - by `tools/detection_capability_check.sh`, with `hardware_smoke.sh` passing on the same build | **Report the capability** | `queryDeviceCapabilities().supportsObjectDetection` (or equivalent) so an app can tell a detection-free build from a device limitation, instead of inferring it from a failed model load. Motion/human analysis keeps working in both builds and should say so. | S |
| D7 (done) README rewritten around the opt-in (with the measured saving - later corrected to 4.27 MB, see below - and the now-false "changes what you import, not what you ship" sentence corrected); `detection_free_build` CI job runs `tools/detection_free_build.sh`, which builds the example without the package and asserts `unzip -l` finds **0** `tensorflowlite` entries - plus a positive control so a broken APK cannot pass vacuously. Run locally: 0 entries, `libduet_media_native.so` present | **Document + CI both configurations** | README section on choosing a build, and a CI job that builds detection-off so the configuration cannot rot - it is exactly the kind of second configuration that silently breaks. | S |

### Candidate (d): a runtime-provider package - the leading design

Candidates (a)-(c) all fight the federated rule that one package
implements one platform. There is a fourth shape that sidesteps it: the
new package implements *nothing*. It exists only to carry the native
dependency, so adding it to a pubspec adds the runtime to the build, and
omitting it leaves the runtime out.

That requires one real change to make possible: the C++ must bind the
TFLite C API at RUNTIME (`dlsym`) rather than at link time, so
`libduet_media_native.so` has no `DT_NEEDED` on the runtime and loads
fine when it is absent. There is precedent in this codebase - XNNPACK's
delegate symbols are already resolved with `dlsym` on Android because
the vendored headers lacked `xnnpack_delegate.h` - and `bridge.cpp`'s
existing `GUARD_NEST_TFLITE` degradation is exactly the "absent"
behaviour, already shipping on macOS.

Package roster after the split:

| Package | Role | Contains | Native it ships |
|---|---|---|---|
| `duet_media` | public API | The three libraries, controller, recovery, preview widget, tracker, zones, overlays | none |
| `duet_media_platform_interface` | contract | Pigeon API + models (detection types included - they are just data) | none |
| `duet_media_android` | Android implementation | Camera2 session, recording engines, GL compositor, foreground service, C++ core (motion, human, resample, bridge, object detector) | `libduet_media_native.so` only, ~470 KB/ABI |
| `duet_media_ios` | iOS implementation | AVFoundation sessions, writer, same C++ core | none |
| `duet_media_macos` | macOS implementation | Unchanged - already TFLite-free | none |
| **`duet_media_detection`** | **NEW - runtime provider** | No Dart API, no native source of its own. Declares `com.google.ai.edge.litert` (Android) and `TensorFlowLiteC` (iOS). A no-op plugin class only because Flutter wants one | **the ~4.5 MB TFLite runtime** |

Behaviour without `duet_media_detection` in the app's pubspec:

- Motion detection, human heuristics, low-light, zones, tracking, the
  overlays: all work. None of them touch TFLite.
- `startFrameAnalysis(modelPath: ...)` fails with `model_load_failed`
  carrying "TFLite is not linked", the message macOS already returns.
- `queryDeviceCapabilities().supportsObjectDetection` reports false (D6),
  so an app distinguishes "this build has no detection" from "this
  device cannot" without probing.
- Nothing else changes: same imports, same API, same behaviour.

What this costs: the `dlsym` binding layer (~20 C API symbols, one
translation unit, shared by all three platforms), a second CI
configuration (D7), and one more package in a publish chain that is
already five deep. What it avoids: forking the Kotlin/Swift camera code
into parallel packages, and any federated double-registration question.

Still gated on D1 - if the delivered-size win is small once app bundles
pick one ABI, none of this is worth building.

**`duet_media_detection` (done) built and device-verified** (SM-X356B). The
runtime follows the dependency in both directions, and the app without
it degrades exactly as designed:

```
with    duet_media_detection -> libtensorflowlite_jni.so present, 4.27 MB
without duet_media_detection -> absent (0 entries), APK builds fine
without, at runtime          -> "TFLite runtime not present: dlopen failed:
                                 library libtensorflowlite_jni.so not found"
                                 process alive, State: previewing
```

So a camera-only app now ships **4.27 MB lighter** (the runtime exactly -
see the correction in baselines/pixel-7-pro.md; D1's 4.41 was a spike
that also dropped our own detector, which the shipped runtime-bound
mechanism keeps) with motion, human and low-light analysis intact; only model-backed detection reports itself
unavailable.

### D6: the capability is read, not inferred

`queryDeviceCapabilities().supportsObjectDetection` now answers the
question apps were previously answering by attempting a model load and
reading the error string.

The value Android reports is the *runtime* one - `duet_tfl::available()`,
i.e. did `dlopen("libtensorflowlite_jni.so")` succeed - not the
compile-time `GUARD_NEST_TFLITE`. That distinction is the whole point
here: `GUARD_NEST_TFLITE` is defined identically in both configurations
now (the source compiles the same either way; only the packaging
differs), so reporting it would have returned `true` for every build and
told apps nothing. Reaching the runtime answer from Kotlin needed a new
JNI entry point, `nObjectDetectionAvailable` - `@JvmStatic`, registered
in `gMethods`, and deliberately handle-free, since runtime presence is a
property of the process rather than of any one stream.

The flag is a property of the BUILD, not the hardware, which makes it the
odd one out in `DuetDeviceCapabilities` - documented as such, since a UI
should hide model-backed features on `false` while leaving motion/human
analysis alone.

**Verified in both directions**, which is the only test that means
anything for a flag like this - one that reads `true` in both builds
would look perfectly healthy while being useless.
`tools/detection_capability_check.sh` runs the same integration test
twice against one device, with and without `duet_media_detection` in the
example's pubspec, and requires the answers to disagree:

```
with    duet_media_detection -> supportsObjectDetection=true
without duet_media_detection -> supportsObjectDetection=false
```

**Verified on a Pixel 7 Pro (Android 16)**, after an arm64 emulator run
first. `tools/hardware_smoke.sh` passed on the same build - the JNI
registration failure mode this repo has hit before (`nDelegateName`
without `@JvmStatic`) kills the app at library load, so a clean
init -> preview -> photo -> record -> switch -> dispose is what rules it out.
The hardware gate is met.

### D7: the detection-free build is documented and defended

The README's "Detection runtime" section now leads with the opt-in and
carries the measured table rather than "roughly 4.3 MB". One sentence in
"Three imports, pick one" had to be **corrected, not extended**: it said
the split "changes what you import, not what you ship", which was true
when 0.5.0 shipped and stopped being true the moment the provider
package existed. The two are now cross-referenced, since the app that
imports only `camera.dart` is exactly the app that should drop
`duet_media_detection`.

CI gains a `detection_free_build` job running
`tools/detection_free_build.sh`: it removes the dependency from the
example's pubspec, builds a release APK, and asserts

```
unzip -l app-release.apk | grep -c tensorflowlite   -> 0
unzip -l app-release.apk | grep -c libduet_media_native.so -> >= 1
```

The second line is a positive control. Without it the job would pass on
an empty or broken APK, or on a typo in the pattern - a green
"found nothing" that proves nothing. Verified locally: 0 and 3.

### D5: iOS keeps the gesture, not the mechanism

**The open question is answered: no.** A provider pod cannot supply the
framework *and* flip `GUARD_NEST_TFLITE` for `duet_media_ios`.
CocoaPods scopes `pod_target_xcconfig` to the pod that declares it, and
only `user_target_xcconfig` reaches the *app* target - there is no route
to a sibling pod. The same rule means a target must declare a pod itself
to get its header search paths and link flags, so `duet_media_ios`
cannot borrow `TensorFlowLiteC` from the provider either.

That would normally push iOS to candidate (a) - an env var - and leave
the platforms visibly divergent: "add a package" on Android, "set a
variable" on iOS. They are not divergent, because there is a third
option the earlier sketch missed: **the podspec can look for the
provider package itself.** During `pod install`, `__FILE__` is the path
CocoaPods was given, which under Flutter is

```
<app>/ios/.symlinks/plugins/duet_media_ios/ios/duet_media_ios.podspec
```

so two directories up is the app's plugin symlink tree, and the question
"did this app depend on `duet_media_detection`" is a `File.exist?`.
(`Dir.pwd` is NOT the app - it is the pod's own directory, fully
symlink-resolved - so the path has to come from `__FILE__`. Verified
against CocoaPods 1.16.2.) `duet_media_detection` gained an iOS side for
this: a no-op registrar and a podspec whose only real content is the
`TensorFlowLiteC` dependency.

So the app-facing gesture is identical on both platforms - one pubspec
line. What differs is *when* it takes effect, and that difference is
real rather than cosmetic:

| | Android | iOS |
|---|---|---|
| Bound at | model load (`dlopen`) | compile time |
| Decided by | which `.so` is packaged | `pod install` |
| Changing your mind | rebuild | rebuild **and** `pod install` |
| `supportsObjectDetection` reads | whether `dlopen` succeeded | how the pod was compiled |

Three deliberate choices in the probe:

- **It verifies the layout before trusting it.** Only a path ending in
  `.symlinks/plugins/<pkg>/ios` is treated as an answer.
- **Where it cannot tell, it defaults to ON.** A wrongly detection-free
  build surfaces only as a runtime "TFLite is not linked" - the worst
  place to discover a packaging decision. A wrongly detection-full build
  just costs 4.5 MB.
- **`DUET_MEDIA_DETECTION=0|1` overrides it**, which is candidate (a)
  kept as the escape hatch for layouts the probe cannot read, and it
  prints the choice it made at every `pod install`.

Measured, release build of the example (arm64):

```
detection ON  -> Runner 5,721,280 B, 216 TFLite symbols, Runner.app 21.5 MB
detection OFF -> Runner 1,018,608 B,   0 TFLite symbols, Runner.app 16.8 MB
                 saved 4,702,672 B = 4.49 MiB
```

**Slightly ABOVE Android's 4.27 MB**, and the ~220 KB gap is explained
rather than noise: iOS excludes `object_detector.cpp` outright, while
Android compiles it in both configurations and only withholds the
runtime. It
lands in the app binary rather than a separate library because the pod
is statically linked, which is the same fact that forced the mechanism.
`tools/detection_free_ios.sh` (new CI job) asserts the symbol count is
0, with the plugin's own `detector_create` as a positive control.

**Getting here required fixing three pre-existing breaks** that stopped
iOS compiling at all, none of them packaging-related: a call passing an
argument the callee does not take, two renamed analyzer fields, and
`object_detector.cpp`'s include of `tflite_runtime.h` - a header D4 only
ever added to the Android tree. That last one is also why
`check_native_sync.sh` was failing on main: D4 edited the Android copy
without propagating it. The header is now vendored to iOS (inert there)
and in the sync list; `tflite_runtime.cpp` stays Android-only.

Still gated: on-iPhone runtime verification, per the standing rule. The
builds are proven, the behaviour is not.

**Work order for the rest**: `doc/packaging-d5-d7.md` carries the exact
files, line numbers, snippets and traps for D5-D7 and the
`duet_media_detection` package, so finishing does not require
rediscovering the tree.

### D3 verdict: candidate (d), with headers and symbols separated

Chosen. The detail that makes it work - and that none of the earlier
sketches accounted for - is that **headers and symbols are separable**:

- **Headers are a build-time concern.** `object_detector.cpp` needs
  `tflite/c/c_api.h` for opaque struct and enum declarations. The
  `unpackLiteRt` Gradle task keeps supplying them in BOTH
  configurations, so nothing is re-vendored (P2.1 stays undone) and the
  source compiles identically either way.
- **Symbols are a runtime concern.** Today CMake links the imported
  `tensorflowlite` target, which puts a `DT_NEEDED` on
  `libtensorflowlite_jni.so` - the reason the runtime must ship. Binding
  the ~18 C API functions through `dlopen` + `dlsym` at model-load time
  removes that dependency, so `libduet_media_native.so` loads with or
  without the runtime present.
- **Packaging is the app's choice.** `duet_media_detection` carries the
  `implementation` dependency that puts the `.so` in the APK. Present ->
  `dlopen` succeeds and detection runs. Absent -> the existing
  `GUARD_NEST_TFLITE` degradation reports "TFLite is not linked", which
  D2 proved is a working state on Android, not just macOS.

Precedent for the mechanism is already in this repo: XNNPACK's delegate
symbols are resolved with `dlsym` today (P2.1 left them that way because
the vendored headers lacked `xnnpack_delegate.h`), and they work - the
Pixel run reports `dg=xnnpack` with 253/267 nodes delegated.

Rejected, with reasons, so they are not revisited on intuition:
**(a) build flags** - works, but puts the opt-in in `gradle.properties`
and a Podfile rather than a pubspec, where a Flutter developer looks.
**(b) parallel implementation packages** - would fork the Kotlin and
Swift camera sessions, the most intricate code in the repo, into two
packages that must stay in step. **(c) separate detection plugin** -
puts a channel boundary in a frame path where P5 measured inference at
41 ms; a per-frame Dart round-trip is not affordable.

**The one assumption still unproven**, and therefore the first task of
D4: that `dlopen("libtensorflowlite_jni.so")` resolves by soname from
the APK's native library directory under Android's linker namespaces.
Everything else in this design is either measured (D1, D2) or already
running in production (the XNNPACK `dlsym` path).

**Explicitly not in scope**: splitting the Dart facade into more pub
packages. The 0.5.0 library split already gives a focused import surface,
and more packages would multiply the publish chain (already five
packages in dependency order) without removing a single byte.

---

## Part 4 - Beyond two cameras

Opened 2026-08-11. The ask: *stream from every camera the device has.*
Everything in this plugin - the API, the textures, the sessions, the
compositor - assumes one or two. This part decides how far past two it
is worth going, and it opens with a fact that changes the shape of the
answer.

### The finding that reframes the request

A Pixel 7 Pro has four cameras you can name and seven sensors in the
HAL. It reports **two** to apps:

```
$ adb shell dumpsys media.camera
Number of camera devices: 2
    Device 0 maps to "0"          <- logical BACK
    Device 1 maps to "1"          <- logical FRONT

  android.logicalMultiCamera.physicalIds  [2 5 4 6 3]   <- behind logical 0
  android.logicalMultiCamera.physicalIds  [8 7]         <- behind logical 1
  android.request.availableCapabilities   [... LOGICAL_MULTI_CAMERA ...]
```

So "every camera" is two different questions, and they have different
answers on each platform:

| | "every camera" means | Reachable how |
|---|---|---|
| **Android** | 2 logical ids (`cameraIdList`) | already supported |
| | 7 physical sensors | only via `OutputConfiguration.setPhysicalCameraId()` on a logical multi-camera session |
| **iOS** | every physical lens IS an `AVCaptureDevice` (`.builtInUltraWideCamera`, `.builtInTelephotoCamera`, ...) | add more inputs to `AVCaptureMultiCamSession`, subject to `hardwareCost` |

**This asymmetry is the whole problem.** On iOS, N-camera is a budget
question the existing code already asks - `DualCameraSession.swift`
runs an `enforceCostBudgetOnSessionQueue()` downgrade loop against
`hardwareCost`/`systemPressureCost` today, and adding a third input is a
continuation of it. On Android, going past two means leaving
`cameraIdList` behind for physical-stream targeting, which is a
different capture topology, not a bigger version of the current one.

Two more constraints worth stating before any code:

- **Android's concurrency guarantee is 2, at 720p.** The CDD requires
  `getConcurrentCameraIds()` to work, not to return large sets. A set of
  three is not something to design a public API around without evidence
  it exists on shipping hardware.
- **Physical streams are also capped in practice.** A logical
  multi-camera session can target individual physical cameras, but the
  HAL's stream budget (`maxNumOutputStreams`) and the CDD's
  two-physical-stream expectation mean "all five back sensors at once"
  is very unlikely to configure. N=3 is the interesting case; N=7 is
  almost certainly not reachable.

**Therefore the honest framing of this part is: go from 2 to N where
N is 3-4 and hardware-dependent, and report the real limit rather than
promising "every camera".**

### Design constraint inherited from the current code

`ApiCameraMode` is `{type, cameraId, frontCameraId, backCameraId}` and
`ApiTextureIds` is `{primary, secondary, primaryOrientation, ...}` - the
pair is baked into the wire format, the Dart models, the preview widget
and both platform sessions. Going to N is not a native-only change; it
is an API change with a migration.

`DualCameraSession.kt` is already `primaryCameraId`/`secondaryCameraId`
(no front/back assumption), which helps. `DualCameraSession.swift` still
names `frontDevice`/`backDevice` in 37 places, which does not.

### N1 first results: the count says nothing about the concurrency

Measured 2026-08-11 on a Galaxy Tab Active5 Pro (SM-X356B, API 36) with
the new `camera_topology_test.dart` probe. Full data in
`baselines/camera-topology.md`.

```
cameraIdList          ["0" back, "1" front, "2" front]   <- THREE cameras
logicalMultiCamera    false, false, false                <- all independent
concurrentCameraIds   []                                 <- NONE
maxConcurrentCameras  0
```

**Three real, independent cameras and not one concurrent pair.** An
empty `getConcurrentCameraIds()` is the API saying the device advertises
no concurrent camera support at all - so on this device even the dual
mode that already ships cannot run, and `supportsDualCamera` correctly
reports `false`. "Stream from all three at once" is refused by the HAL,
not by this plugin.

Set against the Pixel 7 Pro - 2 app-visible cameras hiding 7 sensors,
dual measured working - the pattern is the one that matters here:

> **Camera count and camera concurrency are uncorrelated.** More cameras
> gave *fewer* simultaneous streams. Any API implying otherwise is wrong
> on both devices.

All three cameras DO work, one at a time: each initializes, produces a
texture and reaches `DuetPreviewing` at 1080p, including the second
front camera. `SingleCameraMode(cameraId:)` already accepts any id from
`capabilities.cameras`.

**The Pixel 7 Pro completed the Android half on 2026-08-19**, and it
settles the question rather than complicating it:

```
cameraIdList          ["0" back, "1" front]
logicalMultiCamera    true, true      <- 7 physical sensors behind 2 ids
concurrentCameraIds   [["0", "1"]]    <- exactly ONE set, size 2
maxConcurrentCameras  2
```

**No Android device measured reports a concurrent set larger than 2**,
and the capable one reports exactly one set - the front+back pair dual
mode already implements. So there is not even a *choice* of which two,
which retires scenario 2 ("choose which two") as well.

**Consequences for the items below**, with only physical-stream
configuration and iOS `hardwareCost` still open:

- **N5/N6/N7 have no motivating device, and Android can no longer
  supply one.** Part 4's stated early-exit condition - "no device
  reports a concurrent set larger than 2" - is now met on measured
  hardware, not assumed. The expensive items stay unstarted, and on
  Android the only remaining route to >2 streams is physical-stream
  targeting, which is a different capture topology rather than a bigger
  N. iOS could still differ; that is what the `hardwareCost` probe is
  for.
- **N4 is promoted and decoupled.** Reporting the limit is useful
  precisely *because* it is 0 here - an app currently cannot tell "three
  cameras, none concurrent" from "three cameras, dual works". It ships
  regardless of what the rest of Part 4 does.
- **A smaller win surfaced that was not in the original plan**: apps can
  reach every camera *sequentially* today, but `capabilities.frontCamera`
  returns only the first front-facing one, so camera `2` is invisible to
  anything not iterating the list itself. That is a convenience-layer
  gap, not a capture one - see N10.

| # | Item | Detail | Effort |
|---|------|--------|--------|
| **N1** (done) **Android answered**: SM-X356B 3 cameras / 0 concurrent sets, Pixel 7 Pro 2 cameras / exactly one set `{0,1}` - **no set larger than 2 on either**. Physical-stream configuration and iOS `hardwareCost` remain open | **Measure what the hardware actually allows** (gate for everything else) | An on-device probe, shipped in the example, that dumps: `cameraIdList`; every logical camera's `getPhysicalCameraIds()`; the full `getConcurrentCameraIds()` set list (not just "is there a front+back pair"); and on iOS, every `AVCaptureDevice.DiscoverySession` device plus the `hardwareCost` of each 2- and 3-input combination it can configure. Run on the Pixel 7 Pro, the Galaxy Tab Active5 Pro, and an iPhone. **No API change is designed before this file exists in `baselines/`.** If no device yields a concurrent set larger than 2 and no iPhone configures 3 inputs under cost 1.0, N2-N7 are cancelled and this part closes as "measured, not viable" - the same way P1.1/P1.2 closed. | S |
| **N2** | **Decide the topology, per platform** (design gate) | Three candidates, chosen with N1 in hand. **(a) N logical cameras** - extend the current session to open K devices from one `getConcurrentCameraIds()` set. Natural on Android, but bounded by what that call returns (likely 2, i.e. no gain). **(b) N physical streams from one logical camera** - Android `setPhysicalCameraId` on a single session; gets wide+ultrawide+tele from the back cluster, which is what "all the cameras" usually means to a user, and needs only ONE opened device. **(c) iOS multi-input** - additional `AVCaptureDeviceInput`s under the existing cost budget. Likely verdict: **(b) on Android + (c) on iOS**, giving the same user-visible feature through two unrelated mechanisms. Write the verdict and the rejected options down, as with D3. | M |
| **N3** | **Widen the wire format to N** | `ApiCameraMode` gains `cameraIds: List<String>` (with `type: multi`); `ApiTextureIds` gains `textures: List<ApiTextureInfo>` where each entry carries id/orientation/width/height. Keep `primary`/`secondary` populated for the first two entries so existing apps and the current `DuetCameraPreview` keep working unchanged - the same nullable-for-compatibility discipline `supportsObjectDetection` used. Dart: `MultiCameraMode(cameraIds: [...])` alongside `SingleCameraMode`/`DualCameraMode`, and `DuetTextureIds.all` as the N-safe accessor. **Pigeon regen + the macOS `DuetMediaApi.g.swift` re-copy.** | M |
| **N4** (done) `maxConcurrentCameras` + `concurrentCameraSets` + per-camera `physicalCameraIds`, device-verified on SM-X356B (`cameras=3 maxConcurrent=1 sets=[]`) | **Report the real limit** | `DuetDeviceCapabilities.maxConcurrentCameras` (an int, not a bool) plus `concurrentCameraSets: List<List<String>>` and, per camera, its `physicalCameraIds`. An app asks "how many can I open, and which ones" instead of discovering it from a failed configure. `supportsDualCamera` stays as the cheap common case, derived from the same data. This is D6's lesson applied before the fact: a capability that has to be inferred from a failure will be. | S |
| **N5** | **Android: N-stream session** | Per N2's verdict. If (b): one `CameraDevice`, one session, K `OutputConfiguration`s each with `setPhysicalCameraId`, K `SurfaceProducer` textures. Generalize `DualCameraSession.kt`'s `primary`/`secondary` pairs into indexed collections - its lifecycle, error routing and stale-start guards are the parts that took device time to get right, so this is a widening rather than a rewrite. Torch/zoom/focus need a target index; physical cameras do not all support the same controls, so per-camera capability data (N4) is a prerequisite, not a nicety. | L |
| **N6** | **iOS: N-input session** | Add inputs beyond two to `AVCaptureMultiCamSession`. The `enforceCostBudgetOnSessionQueue()` downgrade loop already implements the right policy (step the largest format down, then shave frame rate to a 15 fps floor); widen it from `[backDevice, frontDevice]` to an ordered list and let it run. First rename `frontDevice`/`backDevice` to indexed storage - the 37 name sites are the actual work. Cost budget is the acceptance test: the session must either configure under 1.0 or report which cameras it dropped and why. | L |
| **N7** | **Analysis, recording and compositing at N** | The frame path assumes <=2 in three places. **Analysis**: P5.3 moved dual to ONE shared worker because two XNNPACK pools cost 4.9x single; at N=3 that argument only gets stronger, so the shared worker generalizes, but N7 must re-measure - dual already costs 3x single CPU, and a third stream is not free. Expect the honest answer to be "analyse one or two of the N, not all of them", and expose which. **Recording**: N files or one composite; `GlComposer` currently renders a 2-quad PiP/side-by-side. **Compositing**: `DuetCompositeLayout` needs an N-aware layout (grid), which is a real design question - a 3-up layout has no obvious default. | L |
| **N8** | **Power and thermal reality check** | Dual analysis measured **1.44 cores** and dual recording contends badly; three streams plus encoders is a thermal question before it is a feature. Re-run the P0.3 benchmark at N=3: analysed fps, drops, `cpu_cores`, thermal status over 10 minutes. **This item has the authority to cap N below what the hardware allows** - shipping a configuration that thermally throttles into uselessness would repeat the NNAPI mistake, which the delegate ladder measured and rejected rather than shipped. | M |
| **N10** (done) `camerasFacing()` + `start(cameraId:)`, device-verified (`front count=2 ids=[1, 2]`, all three open by id) | **Reach every camera, without pretending they run at once** (the win N1 actually found) | `capabilities.cameras` already lists all three and `SingleCameraMode(cameraId:)` already opens any of them - but the convenience layer hides that: `frontCamera` returns the first front-facing camera, and `DuetCameraController.start(lens:)` cannot express "the other front one". Add `camerasFacing(direction)` (plural) and let `start()` take a `cameraId`, so an app can offer all three in a picker. No native change, no session change, no concurrency claim. **This is the item that serves "use every camera the device has" on hardware that refuses to run them together** - which, so far, is the hardware we have. | S |
| **N9** | **Docs + CI + device gate** | README section on choosing N and reading the limit; the example gains an N-camera screen; `tools/hardware_smoke.sh` grows an N-camera case. Standing rule applies: **nothing here merges to main until a device runs it** - Android on the Pixel 7 Pro and the Galaxy Tab, iOS still iPhone-gated. | S |

### Sequencing, and where it can stop early

```
N1 measure --> N2 decide --> N3 wire --> N4 capabilities
                              |              |
                              +--> N5 Android session --+
                              +--> N6 iOS session ------+
                                                        +--> N7 frame path
                                                        +--> N8 power --> N9 ship
```

**N1 is a real gate, not a formality.** The three ways this part ends
early, all of them acceptable outcomes:

1. **No device reports a concurrent set larger than 2, and iOS cannot
   configure a third input under cost 1.0.** Part closes as "measured,
   not viable"; `maxConcurrentCameras` (N4) still ships on its own,
   because reporting the real limit is useful even when the limit is 2.
   **This is now the outcome on Android** - one probed device reports a
   limit of 0 and the other exactly one pair, so N4 + N10 are what an app
   actually needs. Only iOS can still reopen it.
2. **Physical-stream targeting works but only for two at a time.** The
   feature becomes "choose *which* two" - wide+tele instead of
   back+front - which is genuinely new capability and much cheaper than
   N5-N7. N3/N4 deliver it; N5 shrinks to a lens-selection API.
3. **It works but N8 says it cooks the device.** Ship it capped, with
   the measurement in `baselines/` explaining the cap.

### N4/N10 shipped - the reachable half of Part 4

Both device-verified on the SM-X356B, which is the device that makes
them meaningful:

```
N4_LIMIT   cameras=3 maxConcurrent=1 supportsConcurrent=false sets=[]
N10_FACING front count=2 ids=[1, 2] first=1
N10_START  id=0 OK / id=1 OK / id=2 OK
```

Three decisions worth recording:

- **`maxConcurrentCameras` has a floor of 1, not 0.** The raw Android
  answer on this device is an empty set list, but "no concurrent
  combinations" is not "no cameras" - every device with a camera runs
  one. The N1 probe still reports the raw 0; the public API reports what
  an app can act on.
- **The wire field is nullable and falls back to `supportsDualCamera`.**
  A host predating the field maps to 2 when dual was supported, 1
  otherwise - what the old format could actually express, rather than a
  guess.
- **`concurrentCameraSets` is a list of combinations, not a pool.** A
  device may allow `{0,1}` and `{0,2}` without allowing `{1,2}`, so the
  sets are reported verbatim. Empty on Apple platforms, which have no
  equivalent enumeration - there the count is the whole answer, and iOS
  reports 2/1 from `isMultiCamSupported` rather than claiming a third
  input nobody has measured.

`cameraFacing`/`frontCamera` are kept and documented as the lossy
shortcut they are, since most apps genuinely want "a front camera".

**A pre-existing defect surfaced during verification and was fixed
separately**: `tools/hardware_smoke.sh` failed on this tablet, on
`main`, with `session_error: Session closed: CameraDevice was already
closed` when the smoke switches front->back back-to-back. The cause was
not the switch contract (both switches resolve correctly) but
`createCaptureSession`'s asynchrony: a session's `onConfigured` can land
after a switch has closed that camera, and it adopted the dead session
and reported the failure. Capture-session configurations now carry a
generation and a superseded one is discarded silently. 7/7 failures
before, 8/8 passes after; write-up in `baselines/camera-topology.md`.

### Open questions to resolve in N2, not before

- **Do zoom/torch/focus even mean anything per physical camera?** A
  logical camera's zoom crosses sensors by design; targeting a physical
  camera may disable the very control the app wants.
- **What is a "camera id" once physical ids exist?** `switchCamera`,
  `takePicture(cameraId:)` and every event's `cameraId` field currently
  carry a logical id. Physical ids are a second namespace, and mixing
  them silently would be a bug factory. Likely answer: a qualified id
  (`"0/2"`), decided once and enforced at the pigeon boundary.
- **Does the preview widget stay 1:1 with a texture?** `DuetCameraPreview`
  renders one; an N-camera UI wants a grid, and the detection overlay's
  coordinate space is per-camera. May be a new widget rather than a
  wider one.

### Not in scope

- **External/USB cameras** (`LENS_FACING_EXTERNAL`): a different
  lifecycle (hotplug, permissions, UVC) and orthogonal to this.
- **Cross-device camera sharing** (streaming another phone's camera in).
- **N-camera on macOS**: single-camera only today, and the AVFoundation
  multi-cam session is iOS-only.

## Part 5 - Sequencing & gates

1. **Sprint 1 - P0 (all) + iOS hardware batch** (S4/S6=P3.3/S15=P3.2-iOS/
   S20 + first iPhone run). Everything else queues behind honest numbers
   and a validated iOS floor.
2. **Sprint 2 - P1.1-P1.4 + P2.1-P2.2** (frame path + delegates), then
   re-baseline. Expected headline: analysis cost and battery, dual mode.
3. **Sprint 3 - F1 (controls parity) + F4.1 controller + P3.1/P3.2.**
   Mostly Dart/Kotlin/Swift surface work, low risk, high usability yield.
4. **Sprint 4 - F2 (detection UX) + P4.1/P4.2.** Pure-Dart tracker first
   (testable without hardware), zones/actions after.
5. **Sprint 5 - F3.3/F3.4/F3.5 quick capture wins; P3.4 spike; then
   F3.1 composited dual as its own project.**
6. **Continuous - F4.3/F4.4/F4.5.**
7. **Part 4 (N-camera) starts at N1 and may stop there.** It is
   sequenced after Part 3 rather than inside it, and its first item is a
   measurement whose result can cancel the rest - see "where it can stop
   early". Do not start N3's wire-format change before N1's numbers
   exist.

**Metrics that define "more optimized" (tracked via P0.3 baseline):**
cold init->first frame ms - switch tap->new-frame ms - analyzed fps &
dropped ratio at fixed model - main-thread jank count during dual
preview+analysis - mAh per 10-min dual session - recording fps stability
under thermal load - crash-free session rate.

**Explicit non-goals for now:** further SIMD micro-work on the resampler
without new device profiles (measured ~1.0x), background replacement /
beauty filters, WebRTC transport (P4.2 gives consumers the frames to do
it themselves).
