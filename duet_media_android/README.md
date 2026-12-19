# duet_media_android

The Android implementation of [`duet_media`](https://pub.dev/packages/duet_media). An
app gets it with `duet_media` and does not need to name it in its `pubspec.yaml`.

It uses Camera2, and C++ for the analysis. It needs Android 7 (API 24), and two
cameras at once need Android 11 and a phone that can do it.

## Permissions

The plugin declares the camera and the microphone, and asks for both when the camera
opens for the first time. There is nothing to add to your manifest.

An app that never records sound can take the microphone out again. The question then
does not mention it:

```xml
<uses-permission
    android:name="android.permission.RECORD_AUDIO"
    tools:node="remove" />
```

Such an app has to record with `startRecording(audioEnabled: false)`.
[Recording in the background][background] needs four more permissions, which your app
declares itself.

[background]: https://github.com/Crdzbird/duet_media/blob/main/duet_media/doc/recording.md#recording-in-the-background
