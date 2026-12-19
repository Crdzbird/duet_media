import AVFoundation
import Foundation

/// Delegate for one in-flight `AVCapturePhotoOutput` capture.
///
/// `AVCapturePhotoOutput` does not retain its capture delegate, and a shared
/// single-slot delegate (one completion/cameraId/directory set of vars on the
/// session) gets overwritten when captures overlap - manual takePicture,
/// detection photos and timer auto-captures are triggered from different
/// queues and can all be in flight at once, which crossed directories and
/// camera ids and hung Dart futures whose completion was overwritten. Each
/// capture therefore gets its own delegate carrying its own target camera,
/// directory and result handler, kept alive by the owning session in a map
/// keyed by `AVCapturePhotoSettings.uniqueID` until `didFinishCaptureFor`
/// (always the final callback of a capture) releases it - the same pattern
/// the official camera plugin uses.
final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {

    /// The settings uniqueID this delegate was registered under.
    private let uniqueID: Int64
    /// Platform id of the camera this capture targets; stamps the file name.
    private let cameraId: String
    /// Directory the photo is written to; nil uses the platform temp dir.
    private let directory: String?
    /// Delivers the capture result exactly once, from the photo output's
    /// delegate queue.
    private let completion: (Result<String, Error>) -> Void
    private var isDelivered = false
    /// Removes this delegate from the owner's in-flight map once the capture
    /// has fully finished.
    private let onFinished: (Int64) -> Void

    init(
        uniqueID: Int64,
        cameraId: String,
        directory: String?,
        completion: @escaping (Result<String, Error>) -> Void,
        onFinished: @escaping (Int64) -> Void
    ) {
        self.uniqueID = uniqueID
        self.cameraId = cameraId
        self.directory = directory
        self.completion = completion
        self.onFinished = onFinished
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        if let error = error {
            deliver(.failure(error))
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            deliver(.failure(NSError(
                domain: "DuetMedia", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "No photo data"]
            )))
            return
        }
        let dir = directory ?? NSTemporaryDirectory()
        // The uniqueID suffix keeps concurrent same-camera captures from
        // colliding on a same-millisecond timestamp.
        let fileName = "duet_photo_\(cameraId)_"
            + "\(Int(Date().timeIntervalSince1970 * 1000))_\(uniqueID).jpg"
        let filePath = (dir as NSString).appendingPathComponent(fileName)
        do {
            try data.write(to: URL(fileURLWithPath: filePath))
            deliver(.success(filePath))
        } catch {
            deliver(.failure(error))
        }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        deliver(.failure(error ?? NSError(
            domain: "DuetMedia", code: -1,
            userInfo: [NSLocalizedDescriptionKey: "The capture ended without a photo"]
        )))
        onFinished(uniqueID)
    }

    /// Reports the first result. A capture that fails before its photo is
    /// processed only reaches `didFinishCaptureFor`, which then delivers the
    /// failure; after a photo the same call is a no-op.
    private func deliver(_ result: Result<String, Error>) {
        guard !isDelivered else { return }
        isDelivered = true
        completion(result)
    }
}
