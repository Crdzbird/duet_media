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

- **Dual-mode scenario missing**: re-`initialize` after `dispose()` from
  the benchmark flow throws
  `operation_error: Methods marked with @UiThread must be executed on
  the main thread. Current thread: pool-3-thread-1` — the Android
  re-init path calls a TextureRegistry (main-thread-only) API on the
  plugin executor. Found BY this benchmark; tracked as a follow-up.
  Re-run the dual scenario after the fix.
- `start_preview_ms=0` shows the call is async-dispatched; a real
  first-frame-latency metric needs a texture-frame probe.
- iPhone baseline pending hardware.
