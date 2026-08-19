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
| Pixel 7 Pro, Android 16 | 2 (1 back, 1 front) | **7** (5 back, 2 front) | both | not yet probed — dual is measured working | ≥2 |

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

Not fixed here: it is a camera-lifecycle race in the switch path, which
is its own device-verified piece of work, and the Pixel 7 Pro passes the
same smoke. Recorded so the next person to see a red smoke on this
tablet does not re-bisect it. `switchCamera`'s contract says the future
resolves on the new camera's first frame; either it resolves early here,
or teardown of the outgoing session is not sequenced behind the incoming
one's configuration.

## Pixel 7 Pro — 2026-08-11 (partial, `dumpsys` only)

```
Number of camera devices: 2
    Device 0 maps to "0"        <- logical BACK
    Device 1 maps to "1"        <- logical FRONT

logical 0: android.logicalMultiCamera.physicalIds = [2 5 4 6 3]
logical 1: android.logicalMultiCamera.physicalIds = [8 7]
capabilities: ... LOGICAL_MULTI_CAMERA ...
```

Seven physical sensors behind two app-visible ids. Dual (0 + 1) is
measured working — see the dual scenarios in `pixel-7-pro.md` — so its
concurrent set list is non-empty, but the **full set list and whether
any set has size > 2 are still unprobed**: the device was swapped out
before `camera_topology_test.dart` existed. Re-run it there.

## What this means for Part 4

1. **"Every camera" is not a count you can act on.** Three cameras, zero
   concurrency. The plugin must report the concurrency limit separately
   from the camera list (roadmap N4), because no app can derive one from
   the other.
2. **Neither measured device motivates an N>2 session.** One allows 0,
   the other allows 2. Nothing so far justifies N3/N5/N6/N7 — the
   expensive items.
3. **The reachable win is smaller and already half-built**: letting apps
   *choose* among all reported cameras rather than front/back. It works
   at the session layer today and is missing only at the convenience
   layer.

## Still to measure

- The Pixel 7 Pro's full `getConcurrentCameraIds()` set list (needs the
  device back).
- Whether the Pixel's logical cameras will configure two *physical*
  streams via `OutputConfiguration.setPhysicalCameraId()` — the only
  path to >2 streams on Android, and the one the Pixel's topology
  suggests.
- iOS: every `AVCaptureDevice` from a discovery session, and the
  `hardwareCost` of each 2- and 3-input `AVCaptureMultiCamSession`.
  Still iPhone-gated.
