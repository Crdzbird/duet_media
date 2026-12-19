#if os(iOS)
@preconcurrency import Flutter
#else
@preconcurrency import FlutterMacOS
#endif
import CoreVideo
import Foundation

/// A bridge between AVFoundation camera frames and Flutter's texture rendering.
///
/// Conforms to `FlutterTexture` so Flutter can pull the latest camera pixel buffer
/// for rendering in a `Texture` widget.
final class FlutterCameraTexture: NSObject, FlutterTexture {
    private var latestPixelBuffer: CVPixelBuffer?
    private let lock = NSLock()

    /// Updates the stored pixel buffer with the latest camera frame.
    ///
    /// Called from the camera capture delegate queue.
    func updatePixelBuffer(_ buffer: CVPixelBuffer) {
        lock.lock()
        latestPixelBuffer = buffer
        lock.unlock()
    }

    // MARK: - FlutterTexture

    func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
        lock.lock()
        let buffer = latestPixelBuffer
        lock.unlock()

        guard let buffer = buffer else { return nil }
        return Unmanaged.passRetained(buffer)
    }
}
