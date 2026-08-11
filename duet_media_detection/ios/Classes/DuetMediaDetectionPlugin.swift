import Flutter
import Foundation

/// Registers nothing.
///
/// Flutter requires a plugin class for a package that declares an iOS
/// platform, but this package has no behaviour. It exists so that:
///
///  1. its podspec's `TensorFlowLiteC` dependency links the runtime into
///     the app, and
///  2. Flutter symlinks it into the app's `ios/.symlinks/plugins/`, which
///     is how `duet_media_ios.podspec` discovers at `pod install` time
///     that this app wants detection compiled in.
///
/// (2) is load-bearing: unlike Android, iOS links TensorFlowLiteC
/// statically, so there is no `dlopen` to make the runtime a pure
/// packaging decision — the choice has to reach the compiler.
public class DuetMediaDetectionPlugin: NSObject, FlutterPlugin {
    public static func register(with registrar: FlutterPluginRegistrar) {}
}
