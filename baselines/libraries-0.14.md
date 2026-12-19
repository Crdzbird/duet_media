# duet_media against its old version and other libraries

Measured on 2026-12-17 on an Android 16 emulator (arm64) on an Apple M3 Max with
other work running on it. The libraries took turns, so all of them had the same
conditions. The numbers compare with each other. They do not predict a phone, and
nothing was measured on iOS, because its simulator has no camera.

The code is that of 0.13.0. Version 0.14.0 adds only this benchmark.

## Against 0.6.0

`integration_test/latency_test.dart`, two runs of five rounds per version. Median
in milliseconds.

| Operation | 0.6.0 | 0.13.0 |
|---|---|---|
| Photo while a 200 MB video is saved to the gallery | 485 | 189 |
| Camera switch while analysis runs | 353 | 219 |
| Picture stands still when a recording stops | 223 | 173 |
| Photo, nothing else running | 191 | 190 |
| Camera switch, no analysis | 200 | 201 |
| Picture stands still when a recording starts | 268 | 268 |
| Stop of a recording until its file is ready | 194 | 188 |
| First live frame | 50 | 46 |
| Dispose | 50 | 56 |

The first three rows are faster. The others did not change: differences of less
than about 20 ms are noise here.

## Against other libraries

`tools/library_bench/run_android.sh -r 3 -o <checkout of 0.6.0>`. One small release
app per library does the same eight times per run: open the back camera, take a
photo, record four seconds, change to the front camera, close. The first round
warms up and does not count, which leaves 21 values per cell, or 3 for the size.
Median, and the smallest and largest value. Times are in milliseconds.

| | duet_media 0.13.0 | duet_media 0.6.0 | camera 0.12.2 | camerawesome 2.5.0 | multicamera 1.13.1 |
|---|---|---|---|---|---|
| Open until the first picture | 88 (64 to 267) | 103 (54 to 562) | 224 (176 to 397) | 588 (581 to 743) | 75 (58 to 127) |
| Photo, until its bytes are read | 197 (178 to 217) | 192 (175 to 421) | 199 (180 to 236) | 203 (173 to 280) | 212 (184 to 246) |
| Video shorter than asked for | 307 (292 to 356) | 308 (288 to 1581) | 152 (127 to 558) | 163 (102 to 263) | no video |
| Stop until the file is ready | 180 (143 to 203) | 181 (154 to 1761) | 215 (153 to 526) | 281 (217 to 1209) | no video |
| Switch until the other picture | 194 (137 to 240) | 199 (130 to 271) | 227 (160 to 392) | 157 (127 to 445) | 81 (62 to 539) |
| Close | 156 (120 to 173) | 157 (123 to 204) | 5 (3 to 99) | 11 (5 to 18) | 0 (0 to 4) |
| CPU in preview, % of one core | 6 | 6 | 6 | 6 | 9 |
| Memory in preview, MB | 171 | 172 | 188 | 194 | 198 |
| Release APK for arm64, MB | 14.9 | 15.2 | 14.7 | 15.8 | 91 |

Where duet_media is ahead: it opens faster than camera and camerawesome, has a
finished file sooner and uses the least memory. Where it is level: photos, CPU and
app size.

Where it is behind:

- **A video is about 150 ms shorter** than with camera and camerawesome for the same
  time between start and stop. The value does not tell how much is missing at the
  start and how much at the end. In the log of duet_media the encoder starts 210 to
  250 ms after the call: 70 ms prepare the recorder and 150 ms make a capture
  session with it. The start call of camera, which returns after its first recorded
  frame, takes 241 ms. camerawesome connects the encoder before, when the app
  changes to video mode. Doing the same costs a camera output all the time, which
  duet_media uses for analysis and streaming, and has to be tried on phones first.
- **The camera switch** of camerawesome and of multicamera is faster.
- **Close** waits until the camera is released, so it can be opened again at once.
  The other libraries return earlier, so this row does not compare the same thing.

What to know when reading the table:

- "Video shorter than asked for" is the time from the call to start until the call
  to stop, less the length of the finished file. The moment at which the start call
  returns is not in the table, because it means something else in each library.
- multicamera brings text, barcode and face recognition, which explains its size. Its
  app is built without code shrinking, because it crashes with it.
- duet_media and camera are set to 720p. camerawesome and multicamera run with their
  defaults. Photos of camerawesome are larger (195 KB, camera 147 KB, the others
  100 KB).
- Motion and object detection, two cameras at once and frame streaming are not in
  the table.
