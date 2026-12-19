import 'package:duet_media_platform_interface/duet_media_platform_interface.dart';
import 'package:flutter/foundation.dart' show protected;

/// What every part of `DuetMedia` needs.
abstract class MediaCalls {
  /// The platform that does the work.
  @protected
  DuetMediaPlatform get platform;
}
