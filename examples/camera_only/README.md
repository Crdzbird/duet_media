# camera_only

A small camera app with `duet_media`: photo, video, flip, both cameras and motion.

```bash
flutter run
```

`lib/camera_page_state.dart` is the whole screen: a `DuetCamera` with buttons.

It does not depend on `duet_media_detection`, so it has no model runtime and is about
6 MB smaller. Motion works without one.
