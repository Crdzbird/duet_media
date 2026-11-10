import 'package:duet_media/duet_media.dart';
import 'package:duet_media_platform_interface/duet_media_platform_interface.dart'
    show MethodChannelDuetMedia;

import 'fake_host_api.dart';

/// A facade backed by the real platform implementation talking to [host],
/// so tests exercise the production stream and state handling.
DuetMedia realMedia(FakeHostApi host) =>
    DuetMedia(platform: MethodChannelDuetMedia(hostApi: host));
