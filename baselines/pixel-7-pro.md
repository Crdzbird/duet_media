# Baseline — Pixel 7 Pro (roadmap P0.4)

Captured 2026-08-07, profile build (`flutter build apk --profile`,
arm64), Android 16, commit `d9acd82`, scripted benchmark (example app
flask button), default 1080p single preset, EfficientDet-Lite0 int8,
`skipFrames: 1`, 10 s per scenario. All costs are worker-side EMAs from
`getPerfStats`.

```
init_single_ms=10
start_preview_ms=0            # async dispatch; first-frame latency not yet measured
motion_human_skip1  cam=0 fps=15.0 drop=0.0%  copy=57us analyze=533us   n=147
model_skip1         cam=0 fps=16.4 drop=0.7%  copy=66us analyze=41819us n=147
model_stream_skip1  cam=0 fps=15.2 drop=0.6%  copy=66us analyze=41461us n=159
model_record_skip1  cam=0 fps=13.2 drop=53.8% copy=43us analyze=61063us n=126
switch_to_front_ms=2863
switch_to_back_ms=379
```

Re-run after the re-init fix (same setup; single-cam numbers within
run-to-run noise — switch 2918/439 ms, model 40.6 ms) added the dual
scenario:

```
init_dual_ms=13
dual_model_both_skip1 cam=0 fps=7.5 drop=51.5% copy=62us analyze=102751us n=66
dual_model_both_skip1 cam=1 fps=8.2 drop=66.2% copy=58us analyze=100182us n=74
```

## Delegate A/B + adaptive cadence (2026-08-08, roadmap P2.2/P2.4)

Same device/build type, commit with the delegate ladder + adaptive
skip; USB adb; device warmer than the 08-07 run (charging, in use), so
absolute times sit above the 08-07 numbers in later scenarios — the
within-run ordering is what this run decides. `dg=` is the delegate the
detector actually ran on, `skip=` the effective analysis skip.

```
init_single_ms=9
start_preview_ms=0
motion_human_skip1  cam=0 fps=28.6 drop=0.0%  copy=120us analyze=313us    n=229 dg=none    skip=1
model_skip1         cam=0 fps=15.7 drop=30.6% copy=51us  analyze=41833us  n=161 dg=xnnpack skip=1
model_skip1_nnapi   cam=0 fps=0.0  drop=100%  copy=89us  analyze=0us      n=0   dg=none    skip=1
model_skip1_xnnpack cam=0 fps=11.3 drop=52.2% copy=48us  analyze=73852us  n=111 dg=xnnpack skip=1
model_skip1_cpu     cam=0 fps=4.8  drop=80.6% copy=56us  analyze=188644us n=45  dg=cpu     skip=1
model_adaptive_t30  cam=0 fps=4.7  drop=9.1%  copy=55us  analyze=55141us  n=40  dg=xnnpack skip=5
model_stream_skip1  cam=0 fps=11.6 drop=51.7% copy=26us  analyze=77284us  n=113 dg=xnnpack skip=1
model_record_skip1  cam=0 fps=11.2 drop=66.7% copy=67us  analyze=69171us  n=94  dg=xnnpack skip=1
switch_to_front_ms=2905
switch_to_back_ms=353
init_dual_ms=16
dual_model_both_skip1 cam=0 fps=8.6  drop=58.9% copy=50us analyze=92996us n=90 dg=xnnpack skip=1
dual_model_both_skip1 cam=1 fps=10.2 drop=59.4% copy=54us analyze=85818us n=89 dg=xnnpack skip=1
```

### Delegate verdict: NNAPI loses — auto is XNNPACK → CPU

An earlier run of the same benchmark with the original auto order
(NNAPI first) showed why: NNAPI delegate compilation blocks the model
load for **>10 s** (every auto scenario sampled `n=0 dg=none` — the
load hadn't finished when the 10 s window closed), and when it did
finish (dual scenario), inference ran at **~905 ms/frame** — ~10x
slower than XNNPACK in the same session. Pinned NNAPI above reproduces
the >10 s load stall. XNNPACK beats CPU ~2.5x (74 vs 189 ms hot,
41.8 vs ~190 ms at parity with the 08-07 baseline). The auto ladder is
therefore XNNPACK → CPU; NNAPI remains available only via
`preferredDelegate: 'nnapi'`. (That first run also caught a JNI
registration crash — `nDelegateName` missing `@JvmStatic` — fixed in
the same commit.)

### Adaptive skip (P2.4) verdict: works as designed

`analysisLoadTarget: 0.3` with floor `skipFrames: 1` settled at
`skip=5`: drops collapsed 30-52% → **9.1%** (the gate stops staging
frames the worker would discard), analyzed cadence ~4.7 fps at 55 ms
inference — busy fraction ≈ 0.55 × 4.7 ≈ 26%, right at target given
EMA lag on a warming device.

## Recording-engine A/B (2026-08-08, roadmap P3.4 spike)

5 s clip per engine, same session, 1080p, requested 4 Mbps, video-only
(manual run, cooler device — early scenarios back at skip=1):

```
rec_engine=mediaRecorder bytes=11740758 stopLatencyMs=1 thumb=true   (~18.8 Mbit/s actual)
rec_engine=mediaCodec    bytes=1182924  stopLatencyMs=2 thumb=true   (~1.9 Mbit/s actual)
```

**Verdict: the spike engine is viable as the F3.1 foundation.** The
MediaCodec+MediaMuxer engine records, finalizes and produces a valid,
decodable MP4 (the thumbnail generator extracted its poster frame, which
requires a proper moov + keyframe) with stop-latency parity and zero
crashes. Bitrate governance is the telling difference: at the same 4 Mbps
request the MediaRecorder hardware path overshot ~4.7x while MediaCodec's
default VBR undershot on a static scene — and only MediaCodec exposes the
knob to pin it (KEY_BITRATE_MODE CBR). Decision: MediaRecorder stays the
production default (audio, info callbacks, maturity); the MediaCodec
engine is the composition seam for F3.1, with audio (AudioRecord -> AAC
-> muxer leg) and a bitrate-mode knob as the parity work.

## Timelapse (2026-08-08, roadmap F3.2)

8 s wall at `timelapseSpeed: 8` per engine (severely throttled device —
thermal skip 4-20 — and still 0% drops everywhere):

```
rec_timelapse8x_mediaRecorder bytes=1938644 thumb=true   durationMs=877
rec_timelapse8x_mediaCodec    bytes=789257  thumb=true   durationMs=857
```

Both engines land within ~2% of the exact 8x compression (~7 s of
encoding after start latency → 0.86-0.88 s clips), both files valid and
decodable. MediaRecorder uses its native capture-rate path (30/speed
fps in, 30 fps out); the MediaCodec engine scales pts around the first
written frame — the same mechanism as its gapless pause. iOS scales pts
in the shared writer (hardware-gated validation pending with the rest
of the iOS batch).

## Composited dual recording (2026-08-08, roadmap F3.1 stages 1-2)

Scripted adb-driven run (dual 720p, PiP default layout, ~6.5 s):

```
GlComposer frame 0 -> frame 100 in 3.35 s        (~30 fps composited render)
codec muxer started / first frame written        (encoder chain live)
finalized VID_..._composite.mp4 durationMs=6360  (one file, one videoFileReady)
poster 3x3 luma grid: inset cell 106 vs canvas ~6 (= front preview's 106.4)
```

The mid-clip poster shows the front-camera inset composited over the
back-camera canvas — luma-matched to the live previews, so both quads
carry real camera content. Found and fixed on device: the recording
session's stale-start guard closed freshly configured sessions during
composite starts (per-camera recorders are null in composite mode; the
pipeline is now the liveness marker). First frames encode ~2 s after
the record tap (session reconfiguration), matching the MediaCodec
engine's single-camera behavior.

## Switch latency (2026-08-09, roadmap P3.5)

Native tap→first-frame metric (`switch to <id> first-frame
latency=…ms`, stamped at `switchCamera` entry, resolved on the first
`onCaptureCompleted` of the NEW camera's session — the same event that
resolves the Dart future). Profile build, 1080p preview, adb-driven
flips, n=5 per direction:

| Condition | →front | →back |
|---|---|---|
| Plain preview (sequential, baseline) | 266–291 ms (≈282) | 344–374 ms (≈364) |
| Plain preview (warm-open prototype) | 293–313 ms (≈307) | 352–390 ms (≈367) |
| Detection running on old camera (sequential) | 596 ms | — |
| Detection running on old camera (warm-open) | 571–591 ms | — |

- **Steady-state switching is inside the 400 ms budget** in both
  directions. →back is consistently ~80 ms slower: the rear bring-up
  spins the whole multi-lens stack (Lyric multicam nodes visible in
  logcat).
- **The first switch after a fresh app launch is NOT cold-expensive
  anymore**: 283–305 ms, vs the 2.9 s recorded in the P0.3 baseline.
  The P0.3 figure predates the delegate ladder and analyzer-lifecycle
  work and was measured mid-benchmark with analysis active; treat it
  as superseded.
- **Switching away from a camera running detection costs ~+290 ms**
  (~590 ms total). A warm-open variant (new device's `openCamera`
  issued before the old teardown, per the roadmap hypothesis) was
  prototyped and measured: no win — 596→~580 ms with detection,
  neutral-to-slightly-worse on plain preview. The camera thread is not
  the bottleneck (the analyzer's native close runs on its own worker;
  the thread-busy window is single-digit ms): the cost is HAL-side
  teardown of the old session's extra YUV analysis stream serializing
  against the new camera's bring-up inside the camera HAL, which
  app-side reordering cannot overlap. Warm-open reverted; the
  diagnostic log stays.

## High-fps capture (2026-08-09, roadmap F3.2)

Reported capabilities (back camera): `maxFps=60`,
`maxHighSpeedFps=240` — the AE target ranges advertise
[15,15] [15,30] [30,30] [15,60] [60,60] for a NORMAL session, and the
high-speed table adds 1080p/720p at 120 and 240 (batch size 8) behind a
constrained high-speed session.

1080p single-camera recordings, `ffprobe` on the pulled files:

| Requested fps | Declared (r_frame_rate) | Actual (frames/duration) |
|---|---|---|
| 60 | 59.94 | 985 / 16.56 s = **59.5** |
| 30 (control) | 29.83 | 280 / 9.37 s = **29.9** |

- **60 fps needs no special session on this device** — the existing AE
  target-range pinning selects [60,60], and the only thing that was
  missing is that the encoders hardcoded 30, which would have muxed a
  60 fps feed as a half-speed 30 fps track. Both Android engines and
  the iOS writer now take the session's fps.
- **120/240 remain out of scope**: they require
  `CameraConstrainedHighSpeedCaptureSession` (Android) or explicit
  `activeFormat` selection above 60 (iOS), and the Android high-speed
  session accepts at most two surfaces with no ImageReader — i.e. it
  cannot coexist with this plugin's YUV analysis stream. Reported to
  Dart as `maxHighSpeedFps` so apps can tell the device's limit from
  the plugin's.

## Readings

- **Inference is the budget: ~42 ms/frame** (XNNPACK CPU). Motion+human
  costs 0.5 ms; the staging copy costs 0.06 ms. P2 (delegates) is where
  the win is; P1.1/P1.2 copy work is noise on this device at 320×240
  analysis resolution — measure again only if the analysis stream size
  grows.
- **The analysis stream delivers ~15 fps** (n≈147/10 s at 0% drops even
  in the cheap scenario), so analyzed fps is arrival-limited, not
  compute-limited, until recording starts.
- **Recording contends with inference**: analyze rises 42→61 ms and the
  drop ratio jumps to 54% (the recording session also feeds more frames).
  Thermal/priority tuning (P3.2) and delegate offload (P2) both attack
  this.
- **First camera switch costs 2.9 s** (cold front-camera open + first
  frame); the warm direction is 379 ms. P3.5's warm-open idea is
  justified for the first switch only.

## Gaps

- ~~Dual-mode scenario missing~~ — the benchmark-found bug
  (`SurfaceProducer.release()` on the plugin executor from
  `disposeCamera`; @UiThread enforced on Android 16) is fixed by routing
  producer release to the main thread, and the dual row is captured
  above.
- **Dual analysis saturates the CPU**: two concurrent XNNPACK inferences
  cost ~100 ms each (2.4x the single-camera 42 ms — each analyzer spins
  its own 4-thread pool, so 8 threads contend), yielding 7.5-8.2
  analyzed fps at 50-66% drops. Strengthens P2 (delegates) and suggests
  a shared/serialized inference scheduler for dual mode.
- `start_preview_ms=0` shows the call is async-dispatched; a real
  first-frame-latency metric needs a texture-frame probe.
- iPhone baseline pending hardware.
