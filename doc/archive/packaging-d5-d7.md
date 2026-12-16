# Packaging split: work order for D5-D7

Context for finishing roadmap Part 3. D1-D4 are done and device-verified;
what remains is assembly. Every path and snippet below was read from the
tree at commit `cc9a34c`, so this should not need rediscovery.

## Where things stand

| | Status |
|---|---|
| D1 measure the prize | (done) **4.41 MB** delivered on arm64 (13.36 MB across 3 ABIs, but a bundle ships one) |
| D2 detection-free build works | (done) hardware smoke passed on it |
| D3 mechanism | (done) candidate (d): headers build-time, symbols runtime, packaging via a provider package |
| D4 Android runtime binding | (done) merged, verified on SM-X356B - `TFLite runtime bound: yes`, inference 45.8 ms |
| **D5 iOS** | (open) |
| **D6 capability reporting** | (open) |
| **`duet_media_detection` package** | (open) - this is what actually delivers the 4.41 MB |
| **D7 docs + CI** | (open) |

The key thing D4 established: `libduet_media_native.so` has **no
`DT_NEEDED`** on `libtensorflowlite_jni.so`. It `dlopen`s it at model-load
time (`tflite_runtime.{h,cpp}`). So on Android the runtime is now purely
a *packaging* decision - moving one Gradle line moves 4.3 MB.

---

## The remaining Android step (delivers the win)

`duet_media_android/android/build.gradle` still carries:

```gradle
implementation "com.google.ai.edge.litert:litert:${project.ext.litertVersion}"
```

That line is the only reason the runtime is in the APK. Move it to the
new `duet_media_detection` package and the saving lands.

**Do not remove `unpackLiteRt`.** It supplies the *headers* that
`object_detector.cpp` and `tflite_runtime.cpp` compile against, and
`CMakeLists.txt` still needs `-DLITERT_DIR`. Headers are build-time;
only the runtime `.so` is a shipping decision. Removing the unpack task
breaks the build in both configurations.

### `duet_media_detection` skeleton

A plugin package that **implements nothing** - it exists to carry native
dependencies, which is what sidesteps Flutter's one-implementation-per-
platform rule.

```yaml
# duet_media_detection/pubspec.yaml
name: duet_media_detection
version: 0.5.0
environment:
  sdk: ^3.11.0
  flutter: '>=3.35.0'
dependencies:
  flutter:
    sdk: flutter
flutter:
  plugin:
    platforms:
      android:
        package: ni.devotion.duet_media_detection
        pluginClass: DuetMediaDetectionPlugin   # no-op registrar
      ios:
        pluginClass: DuetMediaDetectionPlugin   # no-op registrar
```

- Android side: a `build.gradle` whose only dependency is the LiteRT
  artifact, plus a Kotlin class implementing `FlutterPlugin` with empty
  `onAttachedToEngine`/`onDetachedFromEngine`.
- iOS side: a podspec whose only dependency is `TensorFlowLiteC`, plus a
  Swift `NSObject: FlutterPlugin` with an empty `register(with:)`.
- **Note:** `implements:` is deliberately absent. It must NOT claim to
  implement `duet_media`, or Flutter will treat it as a competing
  implementation.
- Do NOT add it to `duet_media`'s dependencies - the whole point is that
  the app opts in. The example app should depend on it, so CI keeps
  exercising the detection path.

---

## D5 - iOS

`duet_media_ios/ios/duet_media_ios.podspec` currently has, verbatim:

```ruby
  s.dependency 'TensorFlowLiteC', '~> 2.17'
  s.static_framework = true
```

and the define that gates the code path:

```ruby
    'GCC_PREPROCESSOR_DEFINITIONS' => '$(inherited) GUARD_NEST_TFLITE=1',
```

**iOS is materially different from Android and must not be copied
blindly:**

- `TensorFlowLiteC` is a **static** framework (`s.static_framework =
  true`). Its symbols are linked into the pod binary, so there is no
  `dlopen` equivalent - `tflite_runtime.h` is deliberately inert on
  Apple (`#if defined(__ANDROID__) && defined(GUARD_NEST_TFLITE)`).
- Therefore the iOS opt-in is **compile-time**: the pod either depends on
  `TensorFlowLiteC` and defines `GUARD_NEST_TFLITE=1`, or it does
  neither and `bridge.cpp` degrades to "TFLite is not linked" - the
  configuration macOS already ships.
- Moving `s.dependency 'TensorFlowLiteC'` into the provider pod means
  `duet_media_ios` must then compile WITHOUT the define, and
  `object_detector.cpp` must be excluded from `s.source_files` (mirror
  `duet_media_macos.podspec`, which already excludes it).
- Open question to resolve first: whether the provider pod can supply
  both the framework *and* flip the define for `duet_media_ios`'s
  compilation. Pods do not normally reach into another pod's xcconfig.
  If that proves impossible, iOS may need the build-flag approach
  (candidate (a)) via an env var read in the podspec - Ruby, so
  `ENV['DUET_MEDIA_DETECTION']` works - while Android uses the package.
  **Document whichever is chosen; do not leave the platforms silently
  divergent.**

Verification is iPhone-gated, per the roadmap's standing rule.

---

## D6 - `supportsObjectDetection`

Lets an app distinguish "this build has no detection" from "this device
cannot", instead of inferring it from a failed model load.

Plumbing points, in order:

1. **Pigeon** - `duet_media_platform_interface/pigeons/duet_media_api.dart:271`

   ```dart
   class ApiDeviceCapabilities {
     ApiDeviceCapabilities({
       required this.supportsDualCamera,
       required this.maxSingleResolution,
       required this.cameras,
       this.maxDualResolution,
     });
   ```
   Add `this.supportsObjectDetection` (nullable bool for wire
   compatibility). Then regenerate:
   ```bash
   cd duet_media_platform_interface && dart run pigeon --input pigeons/duet_media_api.dart
   cp ../duet_media_ios/ios/duet_media_ios/Sources/duet_media_ios/DuetMediaApi.g.swift \
      ../duet_media_macos/macos/Classes/DuetMediaApi.g.swift
   ```
   **The macOS copy is a verbatim copy and MUST be re-copied after every
   regen** - it is not generated separately.

2. **Dart model** - `lib/src/models/duet_device_capabilities.dart:17`
   (next to `supportsDualCamera`), and the mapping at
   `lib/src/method_channel_duet_media.dart:45`.

3. **Android** - `DeviceCapabilityChecker.kt:163` builds the object;
   `queryCapabilities(context)` is at line 38. The honest value is
   whether the runtime can be resolved. `duet_tfl::available()` is C++
   with no JNI entry point yet, so either add one (mirror
   `nDelegateName` in `NativeDetector.kt` - remember `@JvmStatic`, whose
   absence once caused an app-killing `NoSuchMethodError`) or report the
   compile-time `GUARD_NEST_TFLITE` and refine later.

4. **iOS** - `DeviceCapabilityInspector.swift:74`;
   **macOS** - `DeviceCapabilityInspector.swift:66` (always `false`).

5. Tests: `duet_media/test/convenience_test.dart` already covers
   capability helpers and is the natural home.

---

## D7 - docs + CI

**CI** - `.github/workflows/ci.yaml` jobs today: `platform_interface`,
`facade`, `native_core`, `android_build`, `ios_build`, `hardware_smoke`
(the last is `if: false` until a self-hosted runner exists).

Add a job that builds the example **without** `duet_media_detection`, so
the detection-free configuration cannot rot - it is exactly the kind of
second configuration that silently breaks. Assert the absence of the
runtime rather than just a successful build:

```bash
unzip -l build/app/outputs/flutter-apk/app-release.apk | grep -c tensorflowlite  # expect 0
```

**Docs** - the README already has a "Detection runtime (LiteRT /
TensorFlow Lite)" section (`duet_media/README.md`); extend it with how to
opt in, and state the measured 4.41 MB rather than a vague "smaller".
The three-library split section should cross-reference it, since
`camera.dart` currently says the split changes imports and not bytes -
**that sentence becomes wrong once the provider package exists** and
must be updated.

---

## Traps this repo has already hit

- **`check_native_sync.sh`** compares byte-identical copies. Any edit to
  the shared C++ must be applied to all three copies. `tflite_runtime.*`
  is currently **Android-only and not in the sync list** - if it is ever
  copied to the Apple trees, add it to the script.
- **Changelog/version**: work landing after a `Release X` commit belongs
  in a NEW changelog section, not the cut one. This has caught every
  release so far (0.3.0, 0.4.0, 0.5.0).
- **Publish order** (`PUBLISHING.md`): interface -> implementations ->
  `duet_media`. A new package extends this chain; decide where
  `duet_media_detection` sits (it depends on nothing of ours, so it can
  go first).
- **Device installs**: ~87 MB streamed installs repeatedly killed the USB
  link on both the Pixel and the tablet. Build
  `--target-platform android-arm64` and retry across `adb kill-server`.
- **Verifying `DT_NEEDED`**: `strings` false-positives, because
  `tflite_runtime.cpp` contains the literal `"libtensorflowlite_jni.so"`
  for its `dlopen` call. Parse the ELF dynamic section instead.
