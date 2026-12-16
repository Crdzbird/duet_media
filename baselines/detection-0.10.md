# Detection threads, 0.10.0

Measured on 2026-12-16 with `tools/native_bench/run_android.sh` on one fixed
photo: EfficientDet-Lite0, LiteRT 2.4.2, XNNPACK, Android 16 emulator (arm64, 6
cores) on an Apple M3 Max. The detections are identical in every row. The
numbers compare settings with each other and do not predict a phone.

## The setting had no effect before

| Threads | 0.9.0, ms | 0.10.0, ms |
|---|---|---|
| 1 | 14.8 | 14.1 |
| 2 | 14.7 | 9.7 |
| 4 | 14.8 | 7.6 to 8.8 |

XNNPACK has its own thread count. On Android it was created without options, so
it always used one thread, whatever `analysisThreads` said. 0.9.0 was measured
at camera pace and 0.10.0 back to back, which does not matter for one thread.

## At camera pace

One frame every 100 ms, 100 frames, five runs (`-n 100 -p 100`). Range of the
medians, and CPU time per frame of all threads together.

| Threads | Inference, ms | CPU per frame, ms |
|---|---|---|
| 1 | 15.9 to 17.3 | 17.3 to 18.8 |
| 2 | 11.2 to 22.2 | 22.0 to 32.7 |
| 4 | 9.8 to 23.4 | 23.3 to 42.4 |

With pauses between frames the extra threads have to be woken for each one. They
cost more CPU time in every run and were not faster in every run. The default on
Android therefore stays at one thread, which is what every earlier version used
in practice. `DuetPowerProfile.performance` asks for four.

This should be repeated on a phone before the default changes.

## Fast math

The compiler option for inexact floating point is gone from the native builds. Detections and times did not change, and checks
for NaN and infinity mean again what they say.
