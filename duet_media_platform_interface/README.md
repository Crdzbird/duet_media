# duet_media_platform_interface

What an implementation of [`duet_media`](https://pub.dev/packages/duet_media) has to
offer, and the classes that it shares with the plugin. Apps use `duet_media` and do
not need this package.

To support another platform, extend `DuetMediaPlatform` and set
`DuetMediaPlatform.instance` when the plugin registers. `MethodChannelDuetMedia` is
the one that Android, iOS and macOS use. It talks to native code through the Pigeon
file `pigeons/duet_media_api.dart`.

A new method gets a default that throws `UnimplementedError`, so an implementation
that does not know it goes on working.
