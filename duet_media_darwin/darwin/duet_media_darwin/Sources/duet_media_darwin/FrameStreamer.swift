#if os(iOS)
@preconcurrency import Flutter
#else
@preconcurrency import FlutterMacOS
#endif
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
/// to the configured fps. Without live settings frames are downscaled so the
/// longest side fits `maxWidth`; with them, `LiveFrameGeometry.plan` crops the
/// buffer to the requested ratio and scales it down to the bound. Either way
/// they are JPEG-encoded with a single reused `CIContext` (creating one per
/// frame is prohibitively expensive). The analyzer reads the same buffer at
/// its own size, so the live settings never change what it analyzes.
///
/// Scale + JPEG encode run on a dedicated per-streamer serial queue, never on
/// the video capture queue: the capture side only checks the fps gate and
/// swaps the retained pixel buffer into a 1-deep "latest frame" slot
/// (dropping any unprocessed previous frame), so a slow encode can never back
/// up frame delivery. At most two buffers from the camera's finite pool are
/// held at once - one pending in the slot, one being encoded. Only the
/// FlutterApi call hops to the main queue - mirroring how analysis results
/// are delivered.
final class FrameStreamer {

    private let flutterApi: DuetMediaFlutterApi
    private let cameraId: String
    /// The clockwise turn that makes the current frame upright.
    private let uprightRotation: () -> Int64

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
    /// Frames replaced in the slot before the encoder took them (latest
    /// wins). Guarded by `stateLock`.
    private var droppedFrames: Int64 = 0
    /// Frames sent to Dart that its listeners have not handled yet. Guarded
    /// by `stateLock`.
    private var unanswered = 0
    /// With this many unanswered frames new ones are dropped, so a slow app
    /// does not collect frames in memory.
    private static let maxUnanswered = 2
    /// Stream parameters, replaced whole by `configure`. Guarded by
    /// `stateLock`.
    private var settings = Settings(
        minFrameInterval: 1.0 / 5.0,
        jpegQuality: 0.7,
        maxWidth: 640,
        live: nil
    )

    private var lastEmitUptime: CFTimeInterval = 0

    private(set) var isStreaming = false

    init(
        flutterApi: DuetMediaFlutterApi,
        cameraId: String,
        uprightRotation: @escaping () -> Int64
    ) {
        self.flutterApi = flutterApi
        self.cameraId = cameraId
        self.uprightRotation = uprightRotation
        self.encodeQueue = DispatchQueue(
            label: "com.duetMedia.frameStreamer.encode.\(cameraId)",
            qos: .utility
        )
    }

    /// Applies [config] (falling back to defaults for nil fields) and begins
    /// passing frames through. `durationMs` is handled by the owning session.
    func configure(config: ApiStreamConfig) {
        let fps = max(1, config.fps ?? 5)
        let quality = min(100, max(1, config.live?.jpegQuality ?? config.jpegQuality ?? 70))
        let next = Settings(
            minFrameInterval: 1.0 / Double(fps),
            jpegQuality: Double(quality) / 100.0,
            maxWidth: CGFloat(max(1, config.maxWidth ?? 640)),
            live: config.live.map { LiveFrameRequest(config: $0) }
        )
        stateLock.lock()
        settings = next
        stateLock.unlock()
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
        stateLock.lock()
        let interval = settings.minFrameInterval
        stateLock.unlock()
        guard now - lastEmitUptime >= interval else { return }
        lastEmitUptime = now

        stateLock.lock()
        if unanswered >= Self.maxUnanswered {
            droppedFrames += 1
            stateLock.unlock()
            return
        }
        // Latest-frame policy: replacing the slot releases (via ARC) any
        // frame the encoder did not get to, so at most one buffer waits here.
        if pendingBuffer != nil {
            droppedFrames += 1
        }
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
        let current = settings
        let dropped = droppedFrames
        stateLock.unlock()

        guard let pixelBuffer, isStreaming else { return }
        encodeAndEmit(pixelBuffer, settings: current, dropped: dropped)
    }

    /// The legacy path: scale so the longest side fits `maxWidth`.
    private func legacyImage(_ source: CIImage, maxWidth: CGFloat) -> CIImage {
        let longestSide = max(source.extent.width, source.extent.height)
        guard longestSide > maxWidth && longestSide > 0 else { return source }
        let scale = maxWidth / longestSide
        return source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    }

    /// Crops, scales, JPEG-encodes, and emits one frame. Runs on
    /// `encodeQueue`.
    private func encodeAndEmit(_ pixelBuffer: CVPixelBuffer, settings: Settings, dropped: Int64) {
        let source = CIImage(cvPixelBuffer: pixelBuffer)
        let sourceWidth = CVPixelBufferGetWidth(pixelBuffer)
        let sourceHeight = CVPixelBufferGetHeight(pixelBuffer)
        let plan = settings.live.map {
            LiveFrameGeometry.plan(sourceWidth: sourceWidth, sourceHeight: sourceHeight, request: $0)
        }
        let image = plan.map { LiveFrameImage.render(source, plan: $0) }
            ?? legacyImage(source, maxWidth: settings.maxWidth)

        let options: [CIImageRepresentationOption: Any] = [
            kCGImageDestinationLossyCompressionQuality
                as CIImageRepresentationOption: settings.jpegQuality,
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
            rotationDegrees: uprightRotation(),
            cameraId: cameraId,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
            sourceWidth: Int64(sourceWidth),
            sourceHeight: Int64(sourceHeight),
            droppedFrames: dropped
        )

        addUnanswered(1)
        DispatchQueue.main.async { [weak self] in
            self?.flutterApi.onStreamFrame(frame: frame) { _ in
                self?.addUnanswered(-1)
            }
        }
    }

    private func addUnanswered(_ count: Int) {
        stateLock.lock()
        unanswered += count
        stateLock.unlock()
    }

    /// One snapshot of the stream parameters.
    private struct Settings {
        let minFrameInterval: CFTimeInterval
        let jpegQuality: Double
        let maxWidth: CGFloat
        let live: LiveFrameRequest?
    }
}
