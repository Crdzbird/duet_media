# Publishing

## Before the first release

- [ ] Make the GitHub repository public. The README on pub.dev takes its pictures and
      its links from there, and pub.dev checks that the address works.
- [ ] Decide who owns the packages on pub.dev: an account, or a
      [verified publisher](https://dart.dev/tools/pub/verified-publishers).
- [ ] Run the example on an Android phone and on an iPhone. The emulator has no real
      lenses, and the iOS simulator has no camera at all.

A published version can be retracted for seven days, and never deleted.

## Every release

1. Set the version, and write an entry in each `CHANGELOG.md`:

   ```bash
   tools/set_version.sh 0.15.0
   ```

2. Check everything that needs no device:

   ```bash
   tools/check.sh
   ```

3. Check the packaging. CI does this too:

   ```bash
   tools/release_jni_check.sh
   ```

   ```bash
   tools/detection_free_build.sh
   ```

   ```bash
   tools/detection_free_ios.sh
   ```

   ```bash
   tools/cocoapods_build.sh
   ```

4. Check a device or an emulator, with the tests in `duet_media/example/integration_test`:

   ```bash
   tools/device_tests.sh -d emulator-5554 duet_camera session_features
   ```

5. Merge to `main`, and publish from a clean checkout of it.

## Order

pub.dev accepts a package only when the packages it depends on are there. Run
`flutter pub publish` in these folders, one after the other:

1. `duet_media_platform_interface`
2. `duet_media_android`
3. `duet_media_darwin`
4. `duet_media_detection`
5. `duet_media`

`flutter pub publish --dry-run` shows what would be published. It mentions the
`pubspec_overrides.yaml` files, which is expected: they make the packages use each
other inside this repository, and are not published.

`duet_media_detection` is not a dependency of `duet_media` and must not become one.
The app decides whether it ships the runtime. It also does not say
`implements: duet_media`, because Flutter would take it for another implementation of
the plugin.
