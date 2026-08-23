# Camera topology — roadmap N1

The measurement Part 4 ("beyond two cameras") is gated on. Captured with
`duet_media/example`'s `integration_test/camera_topology_test.dart`
(in-process `CameraManager`, via the example-only probe in
`CameraTopologyProbe.kt`) and `every_camera_test.dart`.

**Headline: camera count and camera concurrency are unrelated.** The
3-camera device here supports *zero* concurrent combinations; the
2-camera device supports dual. Any API that implies "more cameras means
more streams" would be wrong on both.

| Device | App-visible | Physical sensors | Logical multi-cam | `getConcurrentCameraIds()` | Max concurrent |
|---|---|---|---|---|---|
| Galaxy Tab Active5 Pro (SM-X356B), API 36 | **3** (1 back, 2 front) | 3 (+1 secure, hidden) | none | **`[]`** | **0** |
| Pixel 7 Pro, API 37 | 2 (1 back, 1 front) | **7** (5 back, 2 front) | both | **`[["0","1"]]`** — one set, size 2 | **2** |

**Android N1 is answered: no device reports a concurrent set larger than
2, and the Pixel reports exactly one set — the front+back pair this
plugin already implements.** See "What this means for Part 4" below.

## Galaxy Tab Active5 Pro (SM-X356B) — 2026-08-11

```json
{
  "device": "samsung SM-X356B",
  "apiLevel": 36,
  "cameraIdList": ["0", "1", "2"],
  "cameras": [
    {"id": "0", "facing": "back",  "logicalMultiCamera": false,
     "physicalCameraIds": [], "maxOutputSize": "4000x3000", "sensorOrientation": 90},
    {"id": "1", "facing": "front", "logicalMultiCamera": false,
     "physicalCameraIds": [], "maxOutputSize": "3264x2448", "sensorOrientation": 270},
    {"id": "2", "facing": "front", "logicalMultiCamera": false,
     "physicalCameraIds": [], "maxOutputSize": "3264x2448", "sensorOrientation": 270}
  ],
  "concurrentCameraIds": [],
  "maxConcurrentCameras": 0
}
```

**Three real, independent cameras — and not one concurrent pair.**
`getConcurrentCameraIds()` returns an empty set list, which is the
API's way of saying the device advertises no concurrent camera support
at all. So on this device "stream from every camera at once" is not a
plugin limitation to lift; it is refused by the HAL. Even the dual mode
that already ships cannot run here, and `supportsDualCamera` correctly
reports `false`.

Two front cameras with identical maximum output sizes, no logical
multi-camera anywhere — the exact opposite topology to the Pixel, which
hides five sensors behind one logical id.

`dumpsys media.camera` additionally shows a 4th HAL device
(`internal/3`, FRONT) whose only capability is `SECURE_IMAGE_DATA` — a
face-auth/IR sensor, not in `cameraIdList` and not app-reachable. Worth
knowing so "4 cameras in dumpsys, 3 in the API" is not read as a bug.

### All three ARE usable, one at a time

```
N1_CAMERAS count=3 supportsDual=false
N1_CAMERA id=0 OK texture=0 1920x1080 facing=back  rot=90  state=DuetPreviewing
N1_CAMERA id=1 OK texture=1 1920x1080 facing=front rot=270 state=DuetPreviewing
N1_CAMERA id=2 OK texture=2 1920x1080 facing=front rot=270 state=DuetPreviewing
```

Each camera initializes, produces a texture and reaches `DuetPreviewing`
at 1080p. **Sequential access to every camera already works today** —
`SingleCameraMode(cameraId:)` takes any id from
`capabilities.cameras`, including the second front camera that no
front/back convenience helper would ever return.

That is the real gap this device exposes, and it is an API gap rather
than a capture one: `capabilities.frontCamera` returns the *first*
front-facing camera, so camera `2` is reachable only by an app that
iterates `capabilities.cameras` itself.

### N4/N10 verified here — and a pre-existing switch race found

`camera_enumeration_test.dart`, on device:

```
N4_LIMIT cameras=3 maxConcurrent=1 supportsConcurrent=false supportsDual=false sets=[]
N4_CAMERA id=0 facing=back  physical=[]
N4_CAMERA id=1 facing=front physical=[]
N4_CAMERA id=2 facing=front physical=[]
N10_FACING front count=2 ids=[1, 2] first=1
N10_FACING back  count=1 ids=[0]    first=0
N10_START id=0 OK texture=0
N10_START id=1 OK texture=1
N10_START id=2 OK texture=2
```

`maxConcurrent=1` against `cameras=3` is the number N4 exists to report,
and `front count=2 ids=[1, 2] first=1` is the camera N10 exists to
reach: `frontCamera` returns `1`, and `2` was previously invisible to
any app not iterating the list.

**Unrelated defect found while verifying: `tools/hardware_smoke.sh`
fails on this device, on `main`.** The switch step

```dart
await media.switchCamera(front.id);
await media.switchCamera(back.id);
```

produces `session_error: Session closed: CameraDevice was already
closed` for camera `1`. Native, in `SingleCameraSession.onConfigured`:
the front camera's capture session finishes configuring *after* the
second switch has already closed its `CameraDevice`, so
`setRepeatingRequest` throws `IllegalStateException` on a dead device.

Bisected carefully, because the first `main` run passed and made this
look like a regression: **it is not.** `main` failed the next 4 runs
with the identical error, and the N4/N10 branch failed at the same rate.
The one passing run was the outlier. Reverting the branch's Kotlin, then
its hand-written Dart, changed nothing — which is how the pigeon regen
briefly became a suspect before the `main` re-runs settled it.

**Fixed 2026-08-19.** The cause was neither of the two guesses above —
`switchCamera`'s future resolves correctly, and everything is already
serialized on the camera thread. Logcat shows both switches completing
cleanly:

```
36.341  DuetMedia: switch to 1 first-frame latency=456ms    <- switch #1 resolved
36.460  CameraService: disconnect: Disconnected client for camera 1
37.426  DuetMedia: switch to 0 first-frame latency=1083ms   <- switch #2 resolved
```

`createCaptureSession` is asynchronous, so a session's `onConfigured`
lands on the camera handler *whenever the HAL finishes* — which can be
after a switch has already closed that camera. Being camera-thread
confined does not help: the callback cannot interleave with the
teardown, it simply runs after it, holding a session on a device that no
longer exists. `onConfigured` then assigned it to `captureSession`
unconditionally and reported the resulting `IllegalStateException` to
the app.

Fixed with a `sessionGeneration` counter (the idiom `zoomRampGeneration`
already uses in the same file): each configuration captures the
generation, every teardown and every new session bumps it, and a
callback whose generation is stale — or whose device is no longer the
open one — closes its session and returns silently. That is a normal
teardown, not an error.

Worth noting the two secondary bugs the guard also removes: a stale
callback used to overwrite `captureSession` with a session belonging to
a closed camera, and a stale `onConfigureFailed` used to fail the
*pending switch to the new camera* and report the failure against the
*current* camera id.

Before/after on this tablet, same device state (unlocked, `stayon usb`):

```
main            7 runs, 7 failures, always session_error on camera 1
fix branch      8 runs, 8 passes
```

## Pixel 7 Pro — 2026-08-19 (full probe)

```json
{
  "device": "Google Pixel 7 Pro",
  "apiLevel": 37,
  "cameraIdList": ["0", "1"],
  "cameras": [
    {"id": "0", "facing": "back",  "logicalMultiCamera": true,
     "physicalCameraIds": ["2","3","4","5","6"],
     "maxOutputSize": "4080x3072", "sensorOrientation": 90},
    {"id": "1", "facing": "front", "logicalMultiCamera": true,
     "physicalCameraIds": ["7","8"],
     "maxOutputSize": "3440x2448", "sensorOrientation": 270}
  ],
  "concurrentCameraIds": [["0", "1"]],
  "maxConcurrentCameras": 2
}
```

**Exactly one concurrent set, and it is `{0, 1}`.** Seven physical
sensors behind two app-visible ids, both logical multi-cameras — and the
platform advertises precisely one combination that can run together: the
front+back pair the plugin's dual mode already uses.

So on the most capable Android device available, "stream from every
camera" tops out at two, and there is not even a *choice* of which two.

### N4/N10 here — the mirror image of the tablet

```
N4_LIMIT   cameras=2 maxConcurrent=2 supportsConcurrent=true supportsDual=true sets=[[0, 1]]
N4_CAMERA  id=0 facing=back  physical=[2, 3, 4, 5, 6]
N4_CAMERA  id=1 facing=front physical=[7, 8]
N10_FACING front count=1 ids=[1] first=1
N10_FACING back  count=1 ids=[0] first=0
N10_START  id=0 OK / id=1 OK
```

Fewer cameras than the tablet, more concurrency — and this is the run
that exercises `physicalCameraIds`, which is empty on every camera the
tablet has. The two devices disagree on every field N4 added, which is
the point of adding them.

### `both` streaming, verified

A dual session with `DuetStreamConfig(camera: both)` delivers two live
JPEG streams, each tagged with its camera:

```
LIVE 34 · front      (the room)
LIVE 34 · back       (dark — phone face-up)
```

Worth recording because the same control does something different and
weaker on the tablet, where a single-camera session accepts `both` and
streams one camera. The feature is correct; it is the hardware that
differs, which is why the example now gates the choice on
`maxConcurrentCameras`.

The switch-race fix was also re-checked here: `tools/hardware_smoke.sh`
passes 3/3 on the Pixel, which never reproduced the race — so the fix
costs the working device nothing.

## What this means for Part 4

1. **"Every camera" is not a count you can act on.** Three cameras, zero
   concurrency. The plugin must report the concurrency limit separately
   from the camera list (roadmap N4), because no app can derive one from
   the other.
2. **Neither measured device motivates an N>2 session, and the capable
   one now says so explicitly.** The tablet allows 0 combinations; the
   Pixel allows exactly one, of size 2. That is Part 4's stated
   early-exit condition met on Android: N5/N6/N7 have no hardware to
   justify them.
3. **The reachable win is smaller and already half-built**: letting apps
   *choose* among all reported cameras rather than front/back. It works
   at the session layer today and is missing only at the convenience
   layer.

## Still to measure

- Whether the Pixel's logical cameras will configure two *physical*
  streams via `OutputConfiguration.setPhysicalCameraId()` — the only
  remaining path to >2 streams on Android, and the one its topology
  suggests. Note this would not raise `maxConcurrentCameras`: it is a
  different capture topology, not a bigger concurrent set.
- iOS: every `AVCaptureDevice` from a discovery session, and the
  `hardwareCost` of each 2- and 3-input `AVCaptureMultiCamSession`.
  Still iPhone-gated.
