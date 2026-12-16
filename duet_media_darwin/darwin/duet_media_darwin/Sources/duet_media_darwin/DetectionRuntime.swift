import Foundation
#if COCOAPODS
@_implementationOnly import duet_media_native
#else
import duet_media_native
#endif

/// Connects the detector to the TensorFlow Lite runtime of the app.
///
/// The runtime is linked into the app by the `duet_media_detection` package, which
/// also knows where its functions are. An app without that package has no such
/// class, and object detection then reports that it is not available.
enum DetectionRuntime {
    private static let provider: AnyObject? =
        NSClassFromString("DuetMediaDetectionPlugin")
    private static let lookup = NSSelectorFromString("runtimeFunctionNamed:")

    /// Call before the first use of the detector. Repeated calls do no harm.
    static func connect() {
        detector_set_runtime_resolver { name in
            guard let name else { return nil }
            return DetectionRuntime.function(named: String(cString: name))
        }
    }

    private static func function(named name: String) -> UnsafeRawPointer? {
        guard let provider, provider.responds(to: lookup) else { return nil }
        let value = provider.perform(lookup, with: name)?.takeUnretainedValue()
        return (value as? NSValue)?.pointerValue.map { UnsafeRawPointer($0) }
    }
}
