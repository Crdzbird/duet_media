# Publishing

The five packages must reach pub.dev in dependency order: each hosted
constraint has to resolve before its dependents can publish:

1. `duet_media_detection` (or any time - see below)
2. `duet_media_platform_interface`
3. `duet_media_android`, `duet_media_darwin`
   (any order; each depends only on the interface)
4. `duet_media`

`duet_media_detection` depends on nothing of ours - it carries the
detection runtime and no Dart API - so it has no position forced on it.
It is listed first because an app adds it *alongside* `duet_media`, and
a missing provider package would make the documented opt-in fail at the
moment the release lands.

Note it is **not** a dependency of `duet_media`, and must never become
one: the whole point is that an app chooses whether to ship the runtime.
It also declares no `implements:` - claiming to implement `duet_media`
would make Flutter treat it as a competing platform implementation.

From each package directory:

```bash
flutter pub publish
```

## Local development vs. hosted constraints

The pubspecs declare hosted versions (pub.dev forbids path
dependencies). `pubspec_overrides.yaml` files - which pub excludes from
published archives - point those back at the sibling directories, so the
repo builds and tests against the working tree. `pub publish` warns
about the overrides; that is the expected federated-monorepo pattern.

## Known pana caveats

- *Homepage URL doesn't exist*: pana probes anonymously; resolves the
  moment the GitHub repository is public.
- *... doesn't match the Dart formatter*: pana's bundled SDK formats with
  a different style generation than this repo's (`dart format .` is
  clean locally with the pinned SDK).

Current local score (`pana duet_media_platform_interface`): 150/160.

## Checklist per release

- [ ] Bump `version:` in every changed package + its dependents'
      constraints (semver: breaking Dart-API changes bump the minor
      pre-1.0).
- [ ] Update each changed package's `CHANGELOG.md`.
- [ ] `dart format .`, `flutter analyze`, `flutter test` in
      `duet_media_platform_interface/` and `duet_media/`.
- [ ] `tools/check_native_sync.sh` and `tools/native_tests/run_tests.sh`.
- [ ] Both packaging configurations still hold:
      `tools/detection_free_build.sh` (Android APK, 0 LiteRT
      entries) and `tools/detection_free_ios.sh` (iOS app, no runtime). CI runs both, but a release should not be the first
      place a regression is noticed.
- [ ] `tools/cocoapods_build.sh` with a simulator id: a new app builds and finds the
      runtime with CocoaPods. The examples use Swift Package Manager.
- [ ] `tools/detection_capability_check.sh` on a device -
      `supportsObjectDetection` must disagree between the two builds.
- [ ] Example app profile build + the flask benchmark on a device;
      compare against `baselines/`.
- [ ] `flutter pub publish --dry-run` in publish order.
