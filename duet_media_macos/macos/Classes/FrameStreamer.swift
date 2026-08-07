@preconcurrency import FlutterMacOS
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import QuartzCore

/// Streams JPEG-compressed camera frames to Dart via
/// `DuetMediaFlutterApi.onStreamFrame`.
///
/// Fed the same BGRA `CVPixelBuffer`s the `FrameAnalyzer` receives from the
/// video data output, so no extra capture output is needed. Emission is paced
/// to the configured fps; frames are downscaled so the longest side fits
/// `maxWidth` and JPEG-encoded with a single reused `CIContext` (creating one
/// per frame is prohibitively expensive).
///
/// Scale + JPEG encode run on a dedicated per-streamer serial queue, never on
/// the video capture queue: the capture side only checks the fps gate and
/// swaps the retained pixel buffer into a 1-deep "latest frame" slot
/// (dropping any unprocessed previous frame), so a slow encode can never back
/// up frame delivery. At most two buffers from the camera's finite pool are
/// held at once — one pending in the slot, one being encoded. Only the
/// FlutterApi call hops to the main queue — mirroring how analysis results
/// are delivered.
final class FrameStreamer {

    private let flutterApi: DuetMediaFlutterApi
    private let cameraId: String
    private let rotationDegrees: Int64?

    /// Created once and reused for every encoded frame.
    private let ciContext = CIContext()
    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    /// Dedicated serial queue for scale + JPEG encode, one per streamer so
    /// the two cameras of a dual session never serialize behind each other.
    private let encodeQueue: DispatchQueue

    /// Guards `pendingBuffer` / `drainScheduled`, which are touched from both
    /// the capture queue (producer) and the encode queue (consumer).
    private let stateLock = NSLock()
    /// Latest-frame slot: ARC retains the buffer while it sits here; swapping
    /// in a newer frame releases the dropped one immediately.
    private var pendingBuffer: CVPixelBuffer?
    /// Whether a drain block is already queued/running for the current slot
    /// content, so the capture side enqueues at most one block at a time.
    private var drainScheduled = false

    private var minFrameInterval: CFTimeInterval = 1.0 / 5.0
    private var jpegQuality: Double = 0.7
    private var maxWidth: CGFloat = 640
    private var lastEmitUptime: CFTimeInterval = 0

    private(set) var isStreaming = false

    init(
        flutterApi: DuetMediaFlutterApi,
        cameraId: String,
        rotationDegrees: Int64?
    ) {
        self.flutterApi = flutterApi
        self.cameraId = cameraId
        self.rotationDegrees = rotationDegrees
        self.encodeQueue = DispatchQueue(
            label: "com.duetMedia.frameStreamer.encode.\(cameraId)",
            qos: .utility
        )
    }

    /// Applies [config] (falling back to defaults for nil fields) and begins
    /// passing frames through. `durationMs` is handled by the owning session.
    func configure(config: ApiStreamConfig) {
        let fps = max(1, config.fps ?? 5)
        minFrameInterval = 1.0 / Double(fps)
        let quality = min(100, max(1, config.jpegQuality ?? 70))
        jpegQuality = Double(quality) / 100.0
        maxWidth = CGFloat(max(1, config.maxWidth ?? 640))
        lastEmitUptime = 0
        isStreaming = true
    }

    func stop() {
        isStreaming = false
        // Drop any frame still waiting in the slot so its pixel buffer goes
        // back to the camera's pool right away.
        stateLock.lock()
        pendingBuffer = nil
        stateLock.unlock()
    }

    /// Hands the frame off for encoding if streaming is active and the fps
    /// pacing window has elapsed. The capture queue never encodes: it swaps
    /// the buffer into the latest-frame slot (dropping any unprocessed
    /// predecessor) and lets the encode queue drain it.
    ///
    /// Call this from the video capture queue.
    func processBGRAPixelBuffer(_ pixelBuffer: CVPixelBuffer) {
        guard isStreaming else { return }

        // fps pacing stays on the capture side so dropped frames are free.
        let now = CACurrentMediaTime()
        guard now - lastEmitUptime >= minFrameInterval else { return }
        lastEmitUptime = now

        stateLock.lock()
        // Latest-frame policy: replacing the slot releases (via ARC) any
        // frame the encoder did not get to, so at most one buffer waits here.
        pendingBuffer = pixelBuffer
        let alreadyScheduled = drainScheduled
        drainScheduled = true
        stateLock.unlock()

        // One drain block per slot fill; if one is already queued it will
        // pick up this (newer) frame instead of the one it was queued for.
        if !alreadyScheduled {
            encodeQueue.async { [weak self] in
                self?.drainPendingFrame()
            }
        }
    }

    // MARK: - Private (encode queue)

    /// Takes the latest frame out of the slot and encodes it. Runs on
    /// `encodeQueue`; the local `pixelBuffer` reference is the only retain
    /// held during the encode, so slot (<= 1) + in-encode (<= 1) bounds the
    /// buffers borrowed from the camera's finite pool.
    private func drainPendingFrame() {
        stateLock.lock()
        let pixelBuffer = pendingBuffer
        pendingBuffer = nil
        drainScheduled = false
        stateLock.unlock()

        guard let pixelBuffer, isStreaming else { return }
        encodeAndEmit(pixelBuffer)
    }

    /// Scales, JPEG-encodes, and emits one frame. Runs on `encodeQueue`.
    private func encodeAndEmit(_ pixelBuffer: CVPixelBuffer) {
        var image = CIImage(cvPixelBuffer: pixelBuffer)
        let longestSide = max(image.extent.width, image.extent.height)
        if longestSide > maxWidth && longestSide > 0 {
            let scale = maxWidth / longestSide
            image = image.transformed(
                by: CGAffineTransform(scaleX: scale, y: scale)
            )
        }

        let options: [CIImageRepresentationOption: Any] = [
            kCGImageDestinationLossyCompressionQuality
                as CIImageRepresentationOption: jpegQuality,
        ]
        guard let jpegData = ciContext.jpegRepresentation(
            of: image,
            colorSpace: colorSpace,
            options: options
        ) else { return }

        let frame = ApiStreamFrame(
            jpegBytes: FlutterStandardTypedData(bytes: jpegData),
            width: Int64(image.extent.width.rounded()),
            height: Int64(image.extent.height.rounded()),
            rotationDegrees: rotationDegrees,
            cameraId: cameraId,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
        )

        DispatchQueue.main.async { [weak self] in
            self?.flutterApi.onStreamFrame(frame: frame) { _ in }
        }
    }
}
