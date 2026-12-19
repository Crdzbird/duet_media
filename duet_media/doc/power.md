# Heat and power

[Back to the README](../README.md)

## Reducing heat and power

Sustained camera + inference work heats phones, and a hot phone gets
slower: Android throttles, and the plugin's own thermal ladder starts
dropping analysis cadence. If your device runs hot, these are the levers
in rough order of effect.

**Start with a profile.** The knobs below all exist individually, but
the good combinations are not obvious, `DuetPowerProfile` picks them:

```dart
await controller.startFrameAnalysis(
  DuetFrameAnalysisConfig.forProfile(
    DuetPowerProfile.eco,
    modelPath: model,
  ),
);
```

`eco` gates the model on motion, holds analysis to ~20% of the frame
budget, caps inference threads, and sheds cadence one thermal rung
earlier than the others: it degrades while the device is warming rather
than after it is hot. `balanced` caps analysis at about half the frame
budget; `performance` caps nothing and is roughly the configuration that
gets devices hot, which is fine for short interactive sessions. Any
derived knob can be overridden by naming it explicitly.

### Which to pick: it depends on whether your scene moves

Measured on a Pixel 7 Pro, one run, one scene, one thermal state
(`cpu_cores` is process CPU divided by wall time, cores busy):

| Setting | CPU | Analysed fps | vs `performance` |
|---|---|---|---|
| `performance` | 0.53 | 7.5 | - |
| `balanced` | 0.37 | 3.7 | -30% |
| `eco` | 0.20 | 1.8 | **-62%** |
| `modelOnMotionOnly` alone | 0.23 | **7.5** | -57% |

Note the last two rows. **On a scene that is mostly still, motion gating
alone costs the same as full `eco` while analysing four times as many
frames.** Gating has already removed the inference; `eco`'s extra
cadence reduction then buys almost no further power and only costs
responsiveness. So:

- **Mostly-still scene** (tripod, doorbell, a phone watching a room): use `modelOnMotionOnly: true` on its own. Same power as `eco`, far
  quicker to react when something finally happens.
- **Scene that moves** (handheld, a busy street, anything where the
  gate passes often): use `eco`. Here the gate stops helping and the
  load target is what caps the work, which is exactly what `eco` adds.
- **Short interactive session**: `performance` is fine. Heat is a
  sustained-use problem.

The individual levers, in measured order of effect:

**1. Run the model only when something moves.** Motion detection costs
well under a millisecond; inference costs tens of milliseconds. A camera
watching a still scene otherwise pays full inference to find nothing.
This is the single biggest lever, and on a still scene it is the ONLY
one you need (see the table above).

```dart
await controller.startFrameAnalysis(
  DuetFrameAnalysisConfig(
    modelPath: model,
    modelOnMotionOnly: true,
    modelKeepAlive: const Duration(seconds: 5), // forced periodic run
  ),
);
```

Measured on a Pixel 7 Pro, static scene: analysis CPU drops from 0.76 to
**0.24 cores (-68%)** with the analyzed frame rate unchanged, the same
cost as running no model at all. On a scene that IS moving the gate
simply passes, so there is nothing to lose. While the scene is still the
last detections are replayed (nothing moved, so they still hold) and
detection actions only fire on frames that actually ran inference.

**2. Keep inference on one thread.** That is the default on Android. More
threads make an inference shorter but use more CPU time, so raise
`analysisThreads` only when latency matters more than heat:

```dart
await controller.startFrameAnalysis(
  DuetFrameAnalysisConfig(
    modelPath: model,
    analysisThreads: 4,        // null = 1 on Android, up to 4 on iOS
    analysisLoadTarget: 0.3,   // let cadence adapt to the inference time
  ),
);
```

**3. Analyze in bursts.** When a periodic check is genuinely enough,
`analysisDutyCycle` trades whole spans of blindness for idle time, and
power scales with the ratio:

```dart
DuetFrameAnalysisConfig(
  modelPath: model,
  analysisDutyCycle: const DuetAnalysisDutyCycle(
    on: Duration(seconds: 2),
    off: Duration(seconds: 8),   // ~1/5 the analysis work
  ),
)
```

The camera keeps streaming, so a burst starts immediately when the
window opens, but understand what you are buying: events inside the
idle span are missed outright, unlike a cadence target which thins
coverage evenly.

**4. Analyze fewer frames.** `analysisLoadTarget` (0.05-0.9) auto-tunes
the skip so analysis stays within that fraction of the frame budget,
better than a fixed `skipFrames`, because it holds the budget as
conditions change. A target of 0.3 with `skipFrames: 1` as the floor
suits most monitoring apps.

**5. Analyze one camera.** In dual mode `camera:
DuetDetectionCamera.both` doubles the most expensive work in the
pipeline. Prefer a single lens unless you genuinely need both.

**6. Don't capture faster than you need.** 60 fps doubles ISP and
encoder work versus 30. Leave `fps` at 30 unless the output calls for
more, and prefer 720p analysis-heavy sessions over 1080p.

**7. Skip the preview stream entirely.** A detection-only session, a
background monitor with no camera UI, still drives a full preview
stream into a texture nobody looks at. `previewEnabled: false` stops the
camera producing those frames at all, leaving only the analysis stream:

```dart
await controller.initialize(
  mode: SingleCameraMode(cameraId: back.id),
  previewEnabled: false,
);
```

Android single-camera only. iOS feeds preview and analysis from one
`AVCaptureVideoDataOutput`, so there is no separate stream to switch off
and the flag does nothing there. The texture id is still returned but
stays black, so do not render it.

**8. Stop what you are not using.** `stopFrameAnalysis()` and
`stopStreaming()` when the UI is not showing results; JPEG frame
streaming encodes every delivered frame.

The plugin already degrades itself under thermal pressure (analysis
cadence, then stream fps, then recording), reporting each step as a
`CaptureInfo`. Reaching that ladder means the device is already hot,
and the settings above are how you avoid getting there.
