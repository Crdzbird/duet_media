# Baseline - Pixel 7 Pro (roadmap P0.4)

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
run-to-run noise - switch 2918/439 ms, model 40.6 ms) added the dual
scenario:

```
init_dual_ms=13
dual_model_both_skip1 cam=0 fps=7.5 drop=51.5% copy=62us analyze=102751us n=66
dual_model_both_skip1 cam=1 fps=8.2 drop=66.2% copy=58us analyze=100182us n=74
```

## Delegate A/B + adaptive cadence (2026-08-08, roadmap P2.2/P2.4)

Same device/build type, commit with the delegate ladder + adaptive
skip; USB adb; device warmer than the 08-07 run (charging, in use), so
absolute times sit above the 08-07 numbers in later scenarios - the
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

### Delegate verdict: NNAPI loses - auto is XNNPACK -> CPU

An earlier run of the same benchmark with the original auto order
(NNAPI first) showed why: NNAPI delegate compilation blocks the model
load for **>10 s** (every auto scenario sampled `n=0 dg=none` - the
load hadn't finished when the 10 s window closed), and when it did
finish (dual scenario), inference ran at **~905 ms/frame** - ~10x
slower than XNNPACK in the same session. Pinned NNAPI above reproduces
the >10 s load stall. XNNPACK beats CPU ~2.5x (74 vs 189 ms hot,
41.8 vs ~190 ms at parity with the 08-07 baseline). The auto ladder is
therefore XNNPACK -> CPU; NNAPI remains available only via
`preferredDelegate: 'nnapi'`. (That first run also caught a JNI
registration crash - `nDelegateName` missing `@JvmStatic` - fixed in
the same commit.)

### Adaptive skip (P2.4) verdict: works as designed

`analysisLoadTarget: 0.3` with floor `skipFrames: 1` settled at
`skip=5`: drops collapsed 30-52% -> **9.1%** (the gate stops staging
frames the worker would discard), analyzed cadence ~4.7 fps at 55 ms
inference - busy fraction ~ 0.55 x 4.7 ~ 26%, right at target given
EMA lag on a warming device.

## Recording-engine A/B (2026-08-08, roadmap P3.4 spike)

5 s clip per engine, same session, 1080p, requested 4 Mbps, video-only
(manual run, cooler device - early scenarios back at skip=1):

```
rec_engine=mediaRecorder bytes=11740758 stopLatencyMs=1 thumb=true   (~18.8 Mbit/s actual)
rec_engine=mediaCodec    bytes=1182924  stopLatencyMs=2 thumb=true   (~1.9 Mbit/s actual)
```

**Correction (2026-12):** do not use these two lines. The benchmark took the first
file event after it began to listen, and the recording before had been stopped
without waiting for its file. So each line most likely shows the file of the
recording before it, which explains a stop of 1 or 2 ms and the 18.8 Mbit/s. The
comparison of the two bit rates below rests on the same lines. `latency-0.9.md` measures
until the right file is ready.

**Verdict: the spike engine is viable as the F3.1 foundation.** The
MediaCodec+MediaMuxer engine records, finalizes and produces a valid,
decodable MP4 (the thumbnail generator extracted its poster frame, which
requires a proper moov + keyframe) with stop-latency parity and zero
crashes. Bitrate governance is the telling difference: at the same 4 Mbps
request the MediaRecorder hardware path overshot ~4.7x while MediaCodec's
default VBR undershot on a static scene - and only MediaCodec exposes the
knob to pin it (KEY_BITRATE_MODE CBR). Decision: MediaRecorder stays the
production default (audio, info callbacks, maturity); the MediaCodec
engine is the composition seam for F3.1, with audio (AudioRecord -> AAC
-> muxer leg) and a bitrate-mode knob as the parity work.

## Timelapse (2026-08-08, roadmap F3.2)

8 s wall at `timelapseSpeed: 8` per engine (severely throttled device -
thermal skip 4-20 - and still 0% drops everywhere):

```
rec_timelapse8x_mediaRecorder bytes=1938644 thumb=true   durationMs=877
rec_timelapse8x_mediaCodec    bytes=789257  thumb=true   durationMs=857
```

Both engines land within ~2% of the exact 8x compression (~7 s of
encoding after start latency -> 0.86-0.88 s clips), both files valid and
decodable. MediaRecorder uses its native capture-rate path (30/speed
fps in, 30 fps out); the MediaCodec engine scales pts around the first
written frame - the same mechanism as its gapless pause. iOS scales pts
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
back-camera canvas - luma-matched to the live previews, so both quads
carry real camera content. Found and fixed on device: the recording
session's stale-start guard closed freshly configured sessions during
composite starts (per-camera recorders are null in composite mode; the
pipeline is now the liveness marker). First frames encode ~2 s after
the record tap (session reconfiguration), matching the MediaCodec
engine's single-camera behavior.

## Switch latency (2026-08-09, roadmap P3.5)

Native tap->first-frame metric (`switch to <id> first-frame
latency=...ms`, stamped at `switchCamera` entry, resolved on the first
`onCaptureCompleted` of the NEW camera's session - the same event that
resolves the Dart future). Profile build, 1080p preview, adb-driven
flips, n=5 per direction:

| Condition | ->front | ->back |
|---|---|---|
| Plain preview (sequential, baseline) | 266-291 ms (~282) | 344-374 ms (~364) |
| Plain preview (warm-open prototype) | 293-313 ms (~307) | 352-390 ms (~367) |
| Detection running on old camera (sequential) | 596 ms | - |
| Detection running on old camera (warm-open) | 571-591 ms | - |

- **Steady-state switching is inside the 400 ms budget** in both
  directions. ->back is consistently ~80 ms slower: the rear bring-up
  spins the whole multi-lens stack (Lyric multicam nodes visible in
  logcat).
- **The first switch after a fresh app launch is NOT cold-expensive
  anymore**: 283-305 ms, vs the 2.9 s recorded in the P0.3 baseline.
  The P0.3 figure predates the delegate ladder and analyzer-lifecycle
  work and was measured mid-benchmark with analysis active; treat it
  as superseded.
- **Switching away from a camera running detection costs ~+290 ms**
  (~590 ms total). A warm-open variant (new device's `openCamera`
  issued before the old teardown, per the roadmap hypothesis) was
  prototyped and measured: no win - 596->~580 ms with detection,
  neutral-to-slightly-worse on plain preview. The camera thread is not
  the bottleneck (the analyzer's native close runs on its own worker;
  the thread-busy window is single-digit ms): the cost is HAL-side
  teardown of the old session's extra YUV analysis stream serializing
  against the new camera's bring-up inside the camera HAL, which
  app-side reordering cannot overlap. Warm-open reverted; the
  diagnostic log stays.

## High-fps capture (2026-08-09, roadmap F3.2)

Reported capabilities (back camera): `maxFps=60`,
`maxHighSpeedFps=240` - the AE target ranges advertise
[15,15] [15,30] [30,30] [15,60] [60,60] for a NORMAL session, and the
high-speed table adds 1080p/720p at 120 and 240 (batch size 8) behind a
constrained high-speed session.

1080p single-camera recordings, `ffprobe` on the pulled files:

| Requested fps | Declared (r_frame_rate) | Actual (frames/duration) |
|---|---|---|
| 60 | 59.94 | 985 / 16.56 s = **59.5** |
| 30 (control) | 29.83 | 280 / 9.37 s = **29.9** |

- **60 fps needs no special session on this device** - the existing AE
  target-range pinning selects [60,60], and the only thing that was
  missing is that the encoders hardcoded 30, which would have muxed a
  60 fps feed as a half-speed 30 fps track. Both Android engines and
  the iOS writer now take the session's fps.
- **120/240 remain out of scope**: they require
  `CameraConstrainedHighSpeedCaptureSession` (Android) or explicit
  `activeFormat` selection above 60 (iOS), and the Android high-speed
  session accepts at most two surfaces with no ImageReader - i.e. it
  cannot coexist with this plugin's YUV analysis stream. Reported to
  Dart as `maxHighSpeedFps` so apps can tell the device's limit from
  the plugin's.

## Power / thermal + inference threads (2026-08-09, roadmap P3.6)

> Correction, 2026-12-16: until 0.10.0 the thread count did not reach XNNPACK
> on Android, which always ran one thread. The differences between thread counts
> below are noise and heat, not an effect of the setting. See
> `detection-0.10.md`.

Run started on an ALREADY-HOT device: 68  degC on the big cores before the
first scenario, 89  degC peak during it, `Thermal Status: 3` (severe).
`cpu_cores` is process CPU-seconds per wall second from
`/proc/self/stat` - cores busy, the best available power proxy.

The thermal ladder is visible marching through the run: `skip=` goes
2 -> 4 -> 8 as the device heats, and stays pinned at 8 for everything
after the delegate A/B. **The whole thread sweep therefore ran under
maximum throttling at ~1.9 analyzed fps**, which is a realistic
"device is already hot" measurement but NOT a clean read of the knob.

```
model_threads_auto  cpu_cores=0.40  analyze=115890us  fps=1.9  skip=8
model_threads_4     cpu_cores=0.39  analyze=115460us  fps=1.9  skip=8
model_threads_3     cpu_cores=0.40  analyze= 96393us  fps=1.9  skip=8
model_threads_2     cpu_cores=0.36  analyze= 87808us  fps=1.9  skip=8
model_threads_1     cpu_cores=0.38  analyze= 88402us  fps=1.9  skip=8
```

- **`auto` == 4 threads**, confirming the knob reaches the interpreter
  and that the auto policy picks 4 on this device.
- **CPU is flat across 1-4 threads (0.36-0.40 cores).** At skip=8 the
  worker is idle most of the time, so thread count barely moves total
  CPU - the duty cycle dominates, not the width.
- **Fewer threads ran FASTER when hot**: 88 ms at 1-2 threads vs 115 ms
  at 4 (-24%). Backwards from the usual expectation, and consistent with
  throttling - lighting up four big cores drives the governor to drop
  clocks, so wide-but-slow loses to narrow-but-fast. Cool-device numbers
  (42 ms at 4 threads, 2026-08-08) are much faster than either, so this
  says nothing about the un-throttled case.
- **No downside to fewer threads was observed at any point.** That is
  not the same as a proven win: this run cannot separate the knob's
  effect from the throttling it was measured under.

The clearer power levers in the same run:

| Scenario | cpu_cores | vs single XNNPACK |
|---|---|---|
| Motion+human only (no model) | 0.20 | 0.5x |
| Model, XNNPACK | 0.40 | 1x |
| Model, recording | 0.69 | 1.7x |
| **Model, dual (both cameras)** | **1.20** | **3x** |
| **Model, CPU delegate (no XNNPACK)** | **1.78** | **4.5x** |

- **Dual analysis costs ~3x the CPU of single** - the single biggest
  structural power decision an app makes here.
- **Losing XNNPACK costs 4.5x** (277 ms/frame at 1.78 cores). The auto
  ladder already avoids this; do not pin `preferredDelegate: 'cpu'`.
- Motion/human-only analysis is half the CPU of a model - worth it when
  a cheap trigger can gate the expensive detector.

**Not changed on this evidence:** the default thread policy stays
`auto`. Changing a default on a throttled-device measurement would
violate the roadmap's own gate; a cool-device sweep is the follow-up.

## Motion-gated inference + cool-device sweep (2026-08-09, P5.1)

Re-run on a COOLED device (`Thermal Status: 1`, light) over USB, which
is what the earlier P3.6 run lacked. `model_skip1` reproduces the
2026-08-07 baseline almost exactly (41.2 ms vs 41.8 ms), confirming the
device was genuinely un-throttled at that point - `skip=1`, 0% drops.

### P5.1 verdict: motion gating removes ~2/3 of the analysis CPU

Same static scene, back to back, both at `skipFrames: 1`:

```
model_skip1        cpu_cores=0.76  analyze=41189us  fps=15.1  n=147  skip=1
model_gated_static cpu_cores=0.24  analyze=  329us  fps=15.1  n=146  skip=1
motion_human_skip1 cpu_cores=0.25  analyze=  954us  fps=14.9  n=144  (no model)
```

- **CPU 0.76 -> 0.24 cores, a 68% cut**, and 0.24 IS the motion-only
  floor (0.25): on a still scene, gated analysis costs what running no
  model at all costs.
- **Analysis cadence is unchanged** - 15.1 fps and n~147 in both, 0-0.7%
  drops. The saving is pure removed work, not fewer analyzed frames.
- The `analyze` EMA collapses to 0.33 ms because inference genuinely
  almost never ran; the keep-alive still forced periodic runs.

This is the single largest power result measured on this device, and it
costs nothing on a scene that IS moving - the gate simply passes.

### Thread count, cool: still second-order (P3.6 confirmed)

> Correction, 2026-12-16: until 0.10.0 the thread count did not reach XNNPACK
> on Android, which always ran one thread. The differences between thread counts
> below are noise and heat, not an effect of the setting. See
> `detection-0.10.md`.

```
model_threads_auto cpu_cores=0.86  analyze=63145us  skip=2  drop=14.8%
model_threads_4    cpu_cores=0.59  analyze=64628us  skip=2
model_threads_3    cpu_cores=0.59  analyze=52163us  skip=2
model_threads_2    cpu_cores=0.54  analyze=52814us  skip=2
model_threads_1    cpu_cores=0.54  analyze=52301us  skip=2
```

- **CPU moves only 0.59 -> 0.54 across 4 -> 1 threads (~8%)** - and
  `auto` is *the same configuration as* `4`, yet measured 0.86 vs 0.59.
  That 0.27 discrepancy for identical settings is larger than the whole
  thread-count effect, so the CPU difference is **within run-to-run
  noise**. Thread count is not a heat lever; the earlier prediction that
  cooling the device would not change this is confirmed.
- The one consistent signal is latency: fewer threads ran ~19% faster
  (64.6 -> 52.3 ms), reproducing the hot run's 115 -> 88 ms. Wide-but-slow
  loses to narrow-but-fast even at `Thermal Status: 1`.
- The default stays `auto`. Two runs now agree there is no power win to
  buy with it.

### Cool-device power table (all `skip=1` unless noted)

| Scenario | cpu_cores |
|---|---|
| Motion+human only | 0.25 |
| **Model, motion-gated, static scene** | **0.24** |
| Model, adaptive `loadTarget 0.3` | 0.32 |
| Model + streaming | 0.55 |
| Model (ungated) | 0.76 |
| Model + recording | 0.91 |
| Model, dual camera | 1.44 |
| Model, CPU delegate | 1.92 |

## Shared dual-analysis worker (2026-08-09, roadmap P5.3)

Before: each dual analyzer owned a worker thread, so two XNNPACK pools
of 4 threads ran concurrently on 8 cores. After: both analyzers post to
ONE worker, so exactly one pool is hot at a time.

The two runs sat at different thermal rungs (dual runs last, when the
device is warm: `skip=4` before, `skip=8` after), so raw CPU is not
directly comparable. **The dual:single latency ratio within each run
is**, because single-camera analysis was measured minutes earlier in
both at effectively identical cost (41.2 ms vs 42.4 ms):

| | single | dual (per camera) | ratio |
|---|---|---|---|
| Independent workers | 41.2 ms | 202.5 ms | **4.9x** |
| Shared worker | 42.4 ms | 98.1 ms | **2.3x** |

- **Contention overhead is essentially gone.** Two cameras taking turns
  on one pool *must* cost ~2x; 2.3x is that floor. The previous 4.9x
  means roughly 3x of the cost was threads waiting on each other, not
  computing - an 8-thread pool set against 8 cores also running the
  camera, encoder and UI.
- **Dropped frames collapsed**: 19.1%/18.8% -> 3.0%/9.1%. Faster
  inference returns the worker to the queue sooner, so fewer staged
  frames go stale.
- Total CPU fell 1.44 -> 1.11 cores (-23%), but the run-3 dual scenario
  was at `skip=8` vs `skip=4`, so this number carries the thermal
  difference with it and should not be quoted as the isolated effect.
  CPU per inference did NOT measurably improve - the win here is
  latency and freshness, not fewer joules per detection.
- Latency halved *despite* run 3's dual being in a hotter state, which
  is the strongest single indication the effect is real rather than a
  thermal artifact.

Kept. Single-camera targets are unchanged (nothing to contend with) and
each analyzer keeps its own detector context - motion detection compares
consecutive frames of the SAME camera, so a shared context would report
motion on every frame.

## Frame-path copies: measured and rejected (2026-08-09, P5.7)

P1.1/P1.2 proposed removing the double plane copy and adding
direct-ByteBuffer JNI entry points, predicting "0.5-1.5 ms/frame" and
"~1-2 MB/frame saved". Both estimates assumed full-resolution frames.
**The analysis stream is a fixed 320x240 YUV_420_888 reader - 112 KB per
frame**, deliberately small, so the premise does not hold on this
pipeline.

Measured staging-copy time (`copy=` in every scenario of the cool run):

```
median 82 us/frame (range 49-231 across 8 scenarios)
  -> at 15.1 analyzed fps: 1.2 milli-cores = 0.16% of the 0.76-core
     analysis budget
  -> inference is 41190 us/frame, i.e. 505x one copy
  -> removing BOTH copies, best case: ~163 us of 41190 = 0.40%
```

**Verdict: not worth doing.** The prediction was ~10x high, and the
whole optimization is worth under half a percent of per-frame analysis
cost - against the risk of rewriting buffer ownership in the frame path,
where the current arrangement (reusable arrays confined to the camera
thread, released before the listener returns) is what makes the reuse
safe in the first place.

The JNI array copy (P1.2) is not separately visible, but it is inside
the 41.2 ms `analyze=` figure, and XNNPACK inference alone accounts for
~40 ms of it - so there is no room there for a copy large enough to
change this conclusion.

**When to revisit**: the copies scale linearly with analysis pixels. If
the analysis resolution ever becomes configurable - a larger model
wanting 640x480 or more - this measurement should be repeated, because
4x the pixels moves it to ~1.6% and a bigger model would shift the
ratio again.

## Power profiles confirmed (2026-08-09, roadmap P5.2)

Same scene, one run, device at `Thermal Status: 2` (moderate) - so the
ladder is already multiplying skip and absolute figures sit above the
cool run. `model_skip1` is effectively the *performance* profile (every
frame, no cap), which makes these rows a within-run comparison of the
whole trade:

| Scenario | cpu_cores | analysed fps | skip | vs performance |
|---|---|---|---|---|
| `model_skip1` (= performance) | 0.53 | 7.5 | 2 | - |
| `model_profile_balanced` | 0.37 | 3.7 | 4 | **-30%** |
| `model_profile_eco` | 0.20 | 1.8 | 8 | **-62%** |
| `model_gated_static` (gating only) | 0.23 | 7.5 | 2 | -57% |
| `motion_human_skip1` (no model) | 0.23 | 7.5 | 2 | -57% |

- **eco cuts analysis CPU 62%** and lands at 0.20 cores - below the
  no-model floor, because it both gates the model AND analyses fewer
  frames.
- **balanced sits between, as designed** (-30%), its `loadTarget: 0.5`
  visible as `skip=4` against the baseline's 2.
- **The cost is cadence**: eco analysed 1.8 fps against performance's
  7.5. On a still scene that costs nothing real - there is nothing to
  detect - but it is the honest trade on a scene that moves.

**Nuance worth knowing: on a STATIC scene, motion gating alone (0.23)
is within noise of full eco (0.20), at 4x the analysed cadence.**
Gating has already removed the inference, so eco's extra cadence
reduction buys little more power while costing responsiveness. Eco earns
its keep on scenes that MOVE, where the gate passes and the load target
is what caps the work. For a tripod pointed at a quiet room, prefer
`modelOnMotionOnly` alone.

Not isolated by this run: eco's proactive thermal bias. Its `skip=8` vs
balanced's `skip=4` at the same thermal status is consistent with the
one-rung shift (x4 vs x2), but the two profiles also carry different
load targets (0.2 vs 0.5), which alone moves the adaptive multiplier -
so this measures the profiles as shipped, not the bias in isolation.

## D1: what a detection-free build saves (2026-08-09, Part 3)

Measured by building the example twice - once as shipped, once with
`object_detector.cpp`, the `GUARD_NEST_TFLITE` define and the LiteRT
Maven dependency removed (a throwaway spike branch, reverted).

| | detection ON | detection OFF | saved |
|---|---|---|---|
| APK, all 3 ABIs | 94.60 MB | 80.59 MB | 13.36 MB |
| **arm64-v8a native payload** | **24.58 MB** | **20.16 MB** | **4.41 MB** |
| armeabi-v7a native payload | 20.10 MB | 17.49 MB | 2.61 MB |
| `libtensorflowlite_jni.so` (arm64) | 4.27 MB | absent | 4.27 MB |
| `libduet_media_native.so` (arm64) | 470 KB | 319 KB | 148 KB |

**The decision number is 4.41 MB**, not 13.36: an app bundle delivers
one ABI, so a modern phone downloads the arm64 column. That is an 18%
reduction in the app's native payload, and TFLite is its second-largest
native artifact after `libflutter.so` (12.4 MB).

Only 148 KB of the saving is our own code - the rest is the runtime, as
predicted. Motion, human and resample stay in the library either way.

**The detection-free build works**: the hardware smoke passed on it
(init -> preview -> photo -> record + thumbnail + gallery save -> switch ->
dispose, no capture errors). `libduet_media_native.so` loads with no
TFLite present, which is the load-time risk this measurement had to
retire before the packaging work could be justified.

**Verdict: proceed.** 4.4 MB off a camera-only app is worth the
mechanism in Part 3 (D3-D7).

## Correction: the SHIPPED mechanism saves 4.27 MB, not 4.41 (2026-08-11)

D1's 4.41 MB came from a throwaway spike that removed three things at
once: the LiteRT dependency, `object_detector.cpp`, and the
`GUARD_NEST_TFLITE` define. **The mechanism that actually shipped
removes only the first.** Since D4 the detector is bound at runtime, so
Android compiles `object_detector.cpp` in every configuration and simply
finds nothing to `dlopen` - which is the whole point, but it means our
own 148 KB stays.

Measured by building the SAME app (the example) both ways, so the Dart
code is identical and only the packaging differs - release,
`--target-platform android-arm64`:

```
                                    detection ON   detection OFF
lib/arm64-v8a/libflutter.so            11,581,856     11,581,856
lib/arm64-v8a/libapp.so                 4,588,432      4,588,432
lib/arm64-v8a/libtensorflowlite_jni.so  4,475,248         absent
lib/arm64-v8a/libduet_media_native.so     430,008        430,008   <- identical
lib/arm64-v8a/libdartjni.so               131,432        131,432
                                       ----------     ----------
arm64-v8a native payload               21,206,976     16,731,728
                                              delta   4,475,248 B = 4.27 MB
```

**The delta is exactly `libtensorflowlite_jni.so`, to the byte**, and
`libduet_media_native.so` is byte-identical in both - which is the
positive proof that the runtime is the only thing the opt-in moves.

So the honest figures for the shipped mechanism are:

| | saved | why they differ |
|---|---|---|
| **Android arm64** | **4.27 MB** | runtime only; the detector still compiles (runtime-bound) |
| **iOS arm64** | **4.49 MB** | runtime **and** `object_detector.cpp`, which the podspec excludes |

iOS saves ~220 KB more because its opt-in is compile-time, so the
detector source is genuinely dropped. Android's is a packaging decision
made after compilation. Docs corrected from 4.41 to 4.27; the D1 table
below is left as it was measured, with this note as its correction - it
answered "is the prize worth chasing", and at 4.27 MB it still is.

## D5/D6: iOS opt-in size, and the capability on device (2026-08-11, Part 3)

Not this device - an iPhone build, measured on the build machine, kept
here because it is the counterpart to the D1 Android table above and the
same decision.

`flutter build ios --release --no-codesign`, example app, arm64:

| | detection ON | detection OFF | saved |
|---|---|---|---|
| `Runner.app` | 21.5 MB | 16.8 MB | 4.7 MB |
| **`Runner` binary** | **5,721,280 B** | **1,018,608 B** | **4,702,672 B (4.49 MiB)** |
| TFLite symbols in the binary (`nm`) | 216 | **0** | - |

**iOS saves 4.49 MiB, within 2% of Android's 4.41 MB** - expected, since
both are the same runtime. It lands in the app binary rather than a
separate `.so` because `TensorFlowLiteC` is a static framework linked
into `Runner` (`s.static_framework = true`), which is also why the iOS
opt-in had to be compile-time rather than a `dlopen` (see D5 in the
roadmap).

The `nm` count is the assertion that matters: 0 TFLite symbols in the
detection-free binary. A size delta alone could be anything.

### D6 on hardware (Pixel 7 Pro, Android 16)

`tools/detection_capability_check.sh`, the same integration test run
twice against the device:

```
with    duet_media_detection -> supportsObjectDetection=true
without duet_media_detection -> supportsObjectDetection=false
```

So the Android value follows the dlopen, not the compile-time define.
`tools/hardware_smoke.sh` passed on the same device and build (init ->
preview -> photo -> record + thumbnail + gallery save -> switch -> dispose),
confirming the new JNI entry point did not disturb the camera path - the
registration failure mode this repo has hit before would have killed the
app at library load.

## Camera topology (2026-08-11, roadmap N1 preliminary)

Not the N1 probe - that has to run in-process to reach
`getConcurrentCameraIds()` and `getPhysicalCameraIds()`. This is what
`adb shell dumpsys media.camera` reports, and it is enough to reframe
the question.

```
Number of camera devices: 2
    Device 0 maps to "0"        <- logical BACK
    Device 1 maps to "1"        <- logical FRONT

logical 0: android.logicalMultiCamera.physicalIds = [2 5 4 6 3]
logical 1: android.logicalMultiCamera.physicalIds = [8 7]
capabilities: BACKWARD_COMPATIBLE MANUAL_SENSOR READ_SENSOR_SETTINGS
              MANUAL_POST_PROCESSING BURST_CAPTURE STREAM_USE_CASE RAW
              CONSTRAINED_HIGH_SPEED_VIDEO LOGICAL_MULTI_CAMERA
              DYNAMIC_RANGE_TEN_BIT
```

**Seven physical sensors, two app-visible cameras.** The five behind
logical `0` are the back cluster (wide, ultrawide, tele and two more);
the two behind logical `1` are the front. `cameraIdList` - which is what
this plugin enumerates and what `DuetDeviceCapabilities.cameras`
reports - sees two.

So on Android "stream from every camera" cannot be answered by opening
more of `cameraIdList`; there is nothing more to open. It needs
`OutputConfiguration.setPhysicalCameraId()` against the logical camera,
which is a different capture topology. On iOS the same lenses are
individually addressable `AVCaptureDevice`s, so the platforms need
unrelated mechanisms for one user-visible feature. Roadmap Part 4 is
built on this.

Still to measure in N1 (needs in-process API access):
`getConcurrentCameraIds()`'s full set list, whether any set has size > 2,
whether two physical streams from one logical camera configure, and the
iOS `hardwareCost` of three inputs.

## Readings

- **Inference is the budget: ~42 ms/frame** (XNNPACK CPU). Motion+human
  costs 0.5 ms; the staging copy costs 0.06 ms. P2 (delegates) is where
  the win is; P1.1/P1.2 copy work is noise on this device at 320x240
  analysis resolution - measure again only if the analysis stream size
  grows.
- **The analysis stream delivers ~15 fps** (n~147/10 s at 0% drops even
  in the cheap scenario), so analyzed fps is arrival-limited, not
  compute-limited, until recording starts.
- **Recording contends with inference**: analyze rises 42->61 ms and the
  drop ratio jumps to 54% (the recording session also feeds more frames).
  Thermal/priority tuning (P3.2) and delegate offload (P2) both attack
  this.
- **First camera switch costs 2.9 s** (cold front-camera open + first
  frame); the warm direction is 379 ms. P3.5's warm-open idea is
  justified for the first switch only.

## Gaps

- ~~Dual-mode scenario missing~~ - the benchmark-found bug
  (`SurfaceProducer.release()` on the plugin executor from
  `disposeCamera`; @UiThread enforced on Android 16) is fixed by routing
  producer release to the main thread, and the dual row is captured
  above.
- **Dual analysis saturates the CPU**: two concurrent XNNPACK inferences
  cost ~100 ms each (2.4x the single-camera 42 ms - each analyzer spins
  its own 4-thread pool, so 8 threads contend), yielding 7.5-8.2
  analyzed fps at 50-66% drops. Strengthens P2 (delegates) and suggests
  a shared/serialized inference scheduler for dual mode.
- `start_preview_ms=0` shows the call is async-dispatched; a real
  first-frame-latency metric needs a texture-frame probe.
- iPhone baseline pending hardware.
