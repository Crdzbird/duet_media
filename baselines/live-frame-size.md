# Live frame size (0.6.0)

Measured with `duet_media/example/integration_test/live_frame_size_test.dart`
on an Android 16 emulator (API 36, arm64, `hw.camera.back=emulated`, host
GPU) on an Apple silicon Mac, created for the run and deleted after it.
The emulator numbers show relative cost and behaviour, not phone
performance; the "Phones" section below has the same test on two
phones.

Each case runs one single-camera session at `hd720`, with motion analysis
(the default `DuetFrameAnalysisConfig`, every third frame), a recording,
and a stream at 15 fps, for an 8 second window after a 2 second warm-up.
The first case runs analysis and the recording without a stream, as the
reference.

## Results (run 4; run 5 agrees within the emulator's noise)

| Case | Delivered | Source (YUV reader) | Stream fps | Stream drops | Mean JPEG | Analysis fps | Recording fps |
|---|---|---|---|---|---|---|---|
| analysis only | - | 320x240 | - | - | - | 9.6 | 29.0 |
| `live` unset (original) | 320x240 | 320x240 | 14.8 | 0 | 4.6 KB | 9.9 | 29.7 |
| box 320x240 | 320x240 | 320x240 | 14.8 | 0 | 4.6 KB | 9.9 | 29.7 |
| box 640x480 | 640x480 | 640x480 | 14.6 | 0 | 9.4 KB | 9.9 | 29.6 |
| box 1280x720 (sensor ratio) | 960x720 | 1024x768 | 14.9 | 0 | 19.9 KB | 9.9 | 29.6 |
| 16:9, long edge 1280 | 1280x720 | 1280x720 | 14.5 | 0 | 23.2 KB | 9.9 | 29.7 |
| 1:1, long edge 720 | 720x720 | 1024x768 | 14.3 | 0 | 16.3 KB | 9.8 | 29.1 |

Recording fps is `avg_frame_rate` from `ffprobe` on the finished file
(the test copies each recording to the `duet_live_frame_test` gallery
album so it outlives the test app). Run 5 gave analysis 9.1 to 9.9 fps
and recordings 27.9 to 29.7 fps, with the same delivered sizes.

The emulated camera offers no 4:3 YUV size between 1024x768 and the
session limit, so a 1280x720 box at the sensor ratio delivers 960x720,
and the 16:9 request uses the camera's own 1280x720 output (it delivers
a bigger frame than a crop of 1024x768 would). Phones with 1280x960 or
1440x1080 outputs serve both from a 4:3 source.

Changing a running stream from a 320x240 box to 16:9 at 1280 delivered
40 frames at 320x240 and then 40 at 1280x720 in the next 3 seconds.

## Thread cost (run 4, `DuetLiveFrame` log, mean/max per frame)

| Reader | Camera thread: analysis prep | Camera thread: stream handoff | Encode thread: sample | Encode thread: JPEG |
|---|---|---|---|---|
| 320x240 (direct copy, as before) | 160-270 us / 3.5 ms | 30-70 us | 230-480 us | 210-260 us |
| 640x480 | 390-460 us / 2.2 ms | 34 us | 570 us | 1.1 ms |
| 1024x768 (960x720 out) | 560-580 us / 2.7 ms | 17-76 us | 840 us | 1.1 ms |
| 1280x720 (1280x720 out) | 470-560 us / 2.3 ms | 38-49 us | 1.1 ms | 1.3 ms |

Analysis prep is what the camera thread spends before the analyzer's own
copy: the bulk plane copy for a 320x240 reader, a row-wise sample down to
320 pixels on the long edge for a bigger one. It rises from about 0.2 ms
to about 0.5 ms per analyzed frame, at 10 analyzed frames a second, and
analysis fps and drops did not change. A first version that read the
plane buffers byte by byte cost 2 ms per analyzed frame and 12 ms per
960x720 live frame; reading whole rows brought that to the numbers above.

## Pacing

The stream holds at most one waiting image (latest wins): a newer image
replaces and closes an older one that the encode thread has not taken,
and `DuetStreamFrame.droppedFrames` counts it. At 15 fps the encode
thread needs about 2.4 ms for a 1280x720 frame, so it never backed up on
an idle host (0 drops in every case). With the host loaded by parallel
builds (run 2), the 1:1 case logged one drop and its stream fell to 1.6
fps together with analysis and recording, which is the emulator being
starved rather than the stream queueing.

## Phones

The same test on a Pixel 7 Pro and a Pixel 11 Pro XL, both on Android
17, single camera at `hd720`, 15 fps stream, analysis and a recording
running. One run each, on the commit before the output-retire change
described under "Dual camera mode".

| Case | Delivered | Source (YUV reader) | Pixel 7 Pro: stream fps, mean JPEG | Pixel 11 Pro XL: stream fps, mean JPEG |
|---|---|---|---|---|
| `live` unset (original) | 320x240 | 320x240 | 12.4, 1.9 KB | 12.1, 1.8 KB |
| box 320x240 | 320x240 | 320x240 | 11.9, 1.9 KB | 12.0, 1.8 KB |
| box 640x480 | 640x480 | 640x480 | 12.3, 5.6 KB | 11.9, 5.4 KB |
| box 1280x720 (sensor ratio) | 960x720 | 1024x768 | 11.9, 11.9 KB | 11.8, 11.4 KB |
| 16:9, long edge 1280 | 1280x720 | 1280x960 | 12.5, 15.8 KB | 12.0, 15.1 KB |
| 1:1, long edge 720 | 720x720 | 1024x768 | 12.4, 9.1 KB | 12.0, 8.7 KB |

Stream drops and analysis drops were 0 in every case on both phones.
Analysis held 5.0 fps on the Pixel 7 Pro and 10.0 fps on the Pixel 11
Pro XL in every case, the same as with no stream. Both phones offer
1280x960, so the 16:9 request is cut from a 4:3 output and analysis
keeps its field of view. The stream reached about 12 of the 15 fps
asked for, with `live` unset as well, so that is the pacing gate on a
30 fps camera and not a cost of the bigger frames. Changing a running
stream from a 320x240 box to 16:9 at 1280 worked on both.

Thread cost on the phones, mean per frame (`DuetLiveFrame` log). The
analysis column is the whole camera-thread analysis step, the sample
down plus the analyzer call:

| Reader | Pixel 7 Pro: analysis step | Pixel 7 Pro: encode (sample + JPEG) | Pixel 11 Pro XL: analysis step | Pixel 11 Pro XL: encode (sample + JPEG) |
|---|---|---|---|---|
| 320x240 | 0.7 to 1.0 ms | 2.7 + 1.3 ms | 0.5 to 0.8 ms | 1.2 + 0.8 ms |
| 640x480 | 3.2 to 4.8 ms | 5.8 + 4.6 ms | 1.4 to 1.6 ms | 2.8 + 2.1 ms |
| 1024x768 (960x720 out) | 2.8 to 3.7 ms | 8.3 + 6.7 ms | 1.2 to 1.4 ms | 4.9 + 4.1 ms |
| 1280x960 (1280x720 out) | 2.8 to 3.5 ms | 10.8 + 10.6 ms | 1.3 to 1.6 ms | 5.7 + 5.3 ms |

So on a phone a bigger reader adds about 1 to 3 ms to each analyzed
frame on the camera thread, more than the emulator suggested, and a
1280x720 live frame costs the encode thread 11 to 21 ms, which fits a
15 fps stream.

## Dual camera mode

`duet_media/example/integration_test/live_frame_dual_test.dart` runs
both cameras with analysis, a recording and a live stream on each. In
dual mode the reader is limited to the camera's session area, so at
720p a 16:9 request reads the 1280x720 output and analysis receives
320x180 from it: a narrower field of view than the 4:3 frame it gets
without `live`.

On the Pixel 11 Pro XL the first version of this change crashed the
camera HAL (a watchdog abort in `camera.provider`) when analysis was
running, a live stream started and a recording started straight after:
5 of 5 runs with a 640x480 box and 4 of 7 with 16:9 at 1280, against 1
of 10 with `live` unset and 0 of 4 on the release before. A 3 second
pause before the recording avoided it (0 of 4), and so did starting
the stream with no reader to replace (0 of 4). The cause was closing
the replaced reader while the live session still targeted it and then
asking for the recording session at once. A replaced reader now stays
open and drained until the next session has configured, and the same
sequences ran 16 times with no crash, including a stream that grows
while the recording is live. The Pixel 7 Pro passed the dual test once
before that change and was not run after it.

## iOS

The iOS simulator has no camera. On a simulator created for the run the
test built, launched and reported itself skipped. The crop and scale are
checked on the host by `tools/swift_tests/run_tests.sh` (geometry plus a
Core Image render of synthetic frames). Not yet run on an iPhone.
