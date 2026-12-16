# Latency, 0.6.0 against 0.9.0

Measured on 2026-12-16 with `integration_test/latency_test.dart`, two runs of
five rounds per version, so ten samples per value. Median, in milliseconds.

Device: Android 16 emulator (arm64) on an Apple M3 Max. The numbers compare the
two versions with each other. They do not predict a phone.

| Operation | 0.6.0 | 0.9.0 |
|---|---|---|
| Photo while a 200 MB video is saved to the gallery | 511 | 190 |
| Photo, nothing else running | 193 | 191 |
| Camera switch while analysis runs | 352 | 212 |
| Camera switch, no analysis | 205 | 211 |
| Picture stands still when a recording stops | 238 | 196 |
| Picture stands still when a recording starts | 272 | 268 |
| Stop of a recording until its file is announced | 202 | 212 |
| First live frame | 65 | 50 |
| Dispose | 56 | 52 |

What changed:

- Gallery copies run on their own thread. They shared one with the camera
  commands, so a photo waited for the copy.
- A switch takes the old camera down first and then drops its analysis reader.
  In the other order, dropping the reader configured a new session on the camera
  that was about to close.
- The thumbnail of a recording is made off the camera thread, so the preview
  comes back first.

Differences of less than about 20 ms are within the noise of this device. A
recording still rebuilds the capture session when it starts. Keeping one session
would need a recorder surface that is always attached, which costs a stream, and
it has to be tried on phones with their own camera drivers.
