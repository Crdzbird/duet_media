# Publishing

The five packages must reach pub.dev in dependency order — each hosted
constraint has to resolve before its dependents can publish:

1. `duet_media_platform_interface`
2. `duet_media_android`, `duet_media_ios`, `duet_media_macos`
   (any order; each depends only on the interface)
3. `duet_media`

From each package directory:

```bash
flutter pub publish
```

## Local development vs. hosted constraints

The pubspecs declare hosted versions (pub.dev forbids path
dependencies). `pubspec_overrides.yaml` files — which pub excludes from
published archives — point those back at the sibling directories, so the
repo builds and tests against the working tree. `pub publish` warns
about the overrides; that is the expected federated-monorepo pattern.

## Known pana caveats

- *Homepage URL doesn't exist*: pana probes anonymously; resolves the
  moment the GitHub repository is public.
- *… doesn't match the Dart formatter*: pana's bundled SDK formats with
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
- [ ] Example app profile build + the flask benchmark on a device;
      compare against `baselines/`.
- [ ] `flutter pub publish --dry-run` in publish order.
