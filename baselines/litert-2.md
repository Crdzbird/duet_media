# LiteRT 1.4.2 against 2.4.2

Measured on 2026-12-16 with `tools/native_bench/run_android.sh`: the plugin's
own detector, EfficientDet-Lite0 int8, one fixed 640x640 photo, 200 runs after
10 warm-up runs, two alternating rounds per runtime.

Device: Android 16 emulator (arm64) on an Apple M3 Max. These numbers compare
the two runtimes with each other. They do not predict a phone.

| Configuration | 1.4.2 median ms | 2.4.2 median ms |
|---|---|---|
| XNNPACK, 2 threads | 14.36 and 14.31 | 13.91 and 14.01 |
| XNNPACK, 4 threads | 15.82 and 14.60 | 13.84 and 14.03 |
| CPU, 1 thread | 32.02 and 32.44 | 17.01 and 17.09 |
| CPU, 4 threads | 14.54 and 14.31 | 10.04 and 10.12 |

What this shows:

- On XNNPACK, the default, both runtimes return the same detections to four
  decimals, and the time is the same within a few percent.
- The plain CPU fallback is faster on 2.4.2. Its scores differ slightly from
  1.4.2 (person 0.8711 instead of 0.8906).
- On XNNPACK, two and four threads take the same time with either runtime. The
  thread count does not reach the delegate on Android.

The packaged runtime grows from 4,475,248 to 6,156,504 bytes per ABI.

Camera runs are too noisy for this comparison. In
`integration_test/detection_runtime_test.dart`, the same 0.6.0 build reported
between 14.7 and 70.0 ms per frame in repeated runs on the same emulator.
