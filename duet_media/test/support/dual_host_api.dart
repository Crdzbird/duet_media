import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';

import 'fake_host_api.dart';

/// A [FakeHostApi] whose sessions run two cameras.
final class DualHostApi extends FakeHostApi {
  @override
  Future<ApiTextureIds> initialize(
    ApiCameraMode mode,
    ApiResolutionConfig? primaryResolution,
    ApiResolutionConfig? secondaryResolution,
    bool? previewEnabled,
    bool? audioEnabled,
  ) async => ApiTextureIds(primary: 1, secondary: 2);
}
