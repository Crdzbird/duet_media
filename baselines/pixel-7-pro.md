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
