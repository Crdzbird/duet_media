import CoreVideo
import Foundation
// Implementation-only: the `duet_media_native` Clang module lives in this
// pod's source tree (SWIFT_INCLUDE_PATHS is pod-target-only), so it must not
// leak into this module's swiftmodule — otherwise the app target fails with
// "unable to resolve module dependency: 'duet_media_native'" when it imports
// duet_media_macos from GeneratedPluginRegistrant.
@_implementationOnly import duet_media_native

/// Delegates frame analysis to the embedded duet_media_native C++ bridge.
///
/// macOS scope: motion detection (with average-luminance/low-light
/// reporting) and the heuristic human detector only. TFLite object detection
/// is unavailable on this platform — the bridge is compiled without
/// GUARD_NEST_TFLITE, so a configured `modelPath` fails to load and the
/// analyzer surfaces the bridge's "TFLite is not linked on this platform"
/// message as a `model_load_failed` error via [onAnalyzerError]. Because
/// detection actions are driven by object detection, [onDetectionEvent]
/// never fires here.
///
/// Each analyzer owns its own native detector context (one per camera
/// stream); results are stamped with the source lens and camera id so callers
/// can tell streams apart.
///
/// Threading: analysis runs on the analyzer's OWN serial queue, never the
/// capture queue — inline in `captureOutput` it makes
/// `alwaysDiscardsLateVideoFrames` drop the next frames (preview stutter AND
/// recording judder, since dropped frames never reach the writer).
/// `analyzeBGRAPixelBuffer` retains the CVPixelBuffer and hops queues
/// (zero-copy); while the worker is busy with the previous frame new frames
/// are dropped (latest-wins), so slow analysis self-paces instead of
/// starving the capture pool. All native detector calls (reset, load,
/// inference, destroy) are serialized on the worker queue.
final class FrameAnalyzer {

    private let flutterApi: DuetMediaFlutterApi
    private let onDetectionEvent: () -> Void

    /// Serial worker that owns every native detector call.
    private let analysisQueue: DispatchQueue

    /// Latest-wins gate. Guarded by `busyLock` (checked on the capture
    /// queue, cleared on the worker).
    private let busyLock = NSLock()
    private var workerBusy = false

    /// Invoked with (code, message) when the analyzer hits a load-time error —
    /// on macOS always the TFLite-not-linked failure when a model path is
    /// configured. Never fired per frame, so the owning session can forward
    /// it to Dart as a capture error event without spam. Set before calling
    /// [configure].
    var onAnalyzerError: ((String, String) -> Void)?

    /// Lens and platform id of the camera stream feeding this analyzer.
    private let lensDirection: ApiLensDirection
    private let cameraId: String

    /// Per-stream native detector context. Owned by this analyzer so the
    /// frame-differencing state is never shared with another camera stream.
    private let detectorContext: OpaquePointer?

    private var frameCounter: Int = 0
    private var skipFrames: Int = 3
    private var motionThreshold: Float = 0.05
    private var deadZone: Int = 15
    private var enableHumanDetection: Bool = false
    /// Average-luminance threshold (0.0–1.0) below which a frame is
    /// reported as low-light.
    private var lowLightThreshold: Double = 0.15

    private(set) var isAnalyzing: Bool = false

    /// Suspended analysis (roadmap P5.5): frames are dropped at the
    /// cheapest gate while analyzer state stays intact.
    var suspended = false

    init(
        flutterApi: DuetMediaFlutterApi,
        lensDirection: ApiLensDirection,
        cameraId: String,
        onDetectionEvent: @escaping () -> Void = {}
    ) {
        self.flutterApi = flutterApi
        self.lensDirection = lensDirection
        self.cameraId = cameraId
        self.onDetectionEvent = onDetectionEvent
        self.detectorContext = detector_create()
        self.analysisQueue = DispatchQueue(
            label: "ni.devotion.duet_media.analysis.\(cameraId)",
            qos: .userInitiated
        )
    }

    deinit {
        detector_destroy(detectorContext)
    }

    func configure(config: ApiFrameAnalysisConfig) {
        // Analyze 1 of every N frames (N >= 1). N = 1 analyzes every frame.
        skipFrames = max(1, config.skipFrames.map { Int($0) } ?? 3)
        motionThreshold = config.motionThreshold.map { Float($0) } ?? 0.05
        deadZone = config.motionDeadZone.map { Int($0) } ?? 15
        enableHumanDetection = config.enableHumanDetection ?? false
        lowLightThreshold = min(max(config.lowLightThreshold ?? 0.15, 0.0), 1.0)
        frameCounter = 0

        // All native work (reset, model load attempt) moves to the analysis
        // queue: it must never stall the calling camera queue, and the queue
        // hop also serializes it against any in-flight inference.
        let modelPath = config.modelPath
        let threads = Int32(clamping: config.analysisThreads ?? 0)
        analysisQueue.async { [weak self] in
            guard let self = self else { return }
            detector_reset(self.detectorContext)

            if let path = modelPath {
                // The bridge is compiled without TFLite on macOS, so this
                // always returns 0 with "TFLite is not linked on this
                // platform" — surfaced as model_load_failed, matching the
                // load-failure contract of the mobile implementations.
                let loaded = detector_load_model(
                    self.detectorContext, path, 0, threads) != 0
                if !loaded {
                    // Per-context message from the C library, read on this
                    // thread immediately after the failing call (the bridge
                    // contract).
                    let detail = detector_last_error(self.detectorContext)
                        .map { String(cString: $0) } ?? ""
                    self.onAnalyzerError?(
                        "model_load_failed",
                        detail.isEmpty
                            ? "Failed to load detection model at \(path)"
                            : detail
                    )
                }
            }
        }

        isAnalyzing = true
    }

    func stop() {
        isAnalyzing = false
    }

    /// Hands a BGRA `CVPixelBuffer` off to the analysis worker (motion and
    /// optional heuristic human presence).
    ///
    /// Call this from the video capture queue. Returns immediately: the
    /// buffer is retained across the queue hop (zero-copy) and analyzed on
    /// the worker; when the worker is still busy with the previous frame,
    /// this frame is dropped (latest-wins) so at most one pool buffer is
    /// ever held beyond the capture callback.
    func analyzeBGRAPixelBuffer(_ pixelBuffer: CVPixelBuffer) {
        guard isAnalyzing, !suspended else { return }

        // Process every Nth frame, including the first.
        let process = frameCounter % skipFrames == 0
        frameCounter = (frameCounter + 1) % skipFrames
        guard process else { return }

        busyLock.lock()
        if workerBusy {
            busyLock.unlock()
            return
        }
        workerBusy = true
        busyLock.unlock()

        analysisQueue.async { [weak self] in
            // A running worker holds `self` strongly, so deinit's
            // detector_destroy is ordered after any in-flight analysis.
            guard let self = self else { return }
            defer {
                self.busyLock.lock()
                self.workerBusy = false
                self.busyLock.unlock()
            }
            self.runAnalysis(on: pixelBuffer)
        }
    }

    /// Full analysis of one frame. Worker queue only.
    private func runAnalysis(on pixelBuffer: CVPixelBuffer) {
        guard isAnalyzing else { return }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        // One lock scope covers every native read of this frame (motion and
        // the optional human grayscale). CVPixelBuffer lock counts nest, but
        // a single scope keeps the discipline obvious and avoids re-resolving
        // the base address per call.
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return
        }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bgra = baseAddress.assumingMemoryBound(to: UInt8.self)

        // Motion + average luminance in a single native pass over the BGRA
        // frame (detect_motion_bgra samples its fixed 160x120 grid directly).
        // out = [change_pct, motion_flag, avg_luma]; the lowLight comparison
        // stays here in Swift.
        var motionOut: [Float] = [0, 0, 0]
        motionOut.withUnsafeMutableBufferPointer { buf in
            detect_motion_bgra(
                detectorContext,
                bgra,
                Int32(width),
                Int32(height),
                Int32(bytesPerRow),
                motionThreshold,
                Int32(deadZone),
                buf.baseAddress
            )
        }

        let changePercentage = motionOut[0]
        let motionDetected = motionOut[1] != 0
        let luminance = Double(motionOut[2])

        // Human detection (heuristic; depends on the motion diff buffer that
        // detect_motion_bgra just filled). detect_human consumes a
        // caller-extracted full-resolution grayscale frame, so that walk is
        // kept — but ONLY behind this gate: when human detection is disabled
        // (the common path) no grayscale is ever extracted.
        var humanDetected = false
        var humanConfidence: Double = 0.0

        if enableHumanDetection && motionDetected {
            let grayscale = extractGrayscale(
                from: bgra, width: width, height: height,
                bytesPerRow: bytesPerRow
            )
            let humanResult = grayscale.withUnsafeBufferPointer { ptr -> HumanResult in
                guard let grayBase = ptr.baseAddress else {
                    return HumanResult(human_detected: 0, detection_count: 0, confidence: 0)
                }
                return detect_human(
                    detectorContext,
                    grayBase,
                    Int32(width),
                    Int32(height),
                    Int32(width)
                )
            }
            humanDetected = humanResult.human_detected != 0
            humanConfidence = Double(humanResult.confidence)
        }

        // Object detection is unavailable on macOS: the object fields stay
        // at their "nothing detected" values and no detection event fires.
        let result = ApiAnalysisResult(
            motionDetected: motionDetected,
            changePercentage: Double(changePercentage),
            humanDetected: humanDetected,
            humanConfidence: humanConfidence,
            objectDetected: false,
            objectClassId: nil,
            objectScore: 0.0,
            lensDirection: lensDirection,
            cameraId: cameraId,
            luminance: luminance,
            lowLight: luminance < lowLightThreshold,
            detections: nil
        )

        DispatchQueue.main.async { [weak self] in
            self?.flutterApi.onAnalysisResult(result: result) { _ in }
        }
    }

    // MARK: - Private

    /// Extracts tightly packed grayscale bytes from a locked BGRA base
    /// address using a fast luminance approximation: (R + G + G + B) >> 2.
    ///
    /// This full-frame walk exists ONLY for the heuristic human detector,
    /// whose native entry point (detect_human) consumes a caller-provided
    /// full-resolution grayscale frame. It runs solely when
    /// enableHumanDetection is true AND motion was detected; the common path
    /// gets motion + luminance from detect_motion_bgra without ever
    /// extracting grayscale. The caller must hold the pixel-buffer lock.
    private func extractGrayscale(
        from ptr: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) -> [UInt8] {
        var grayscale = [UInt8](repeating: 0, count: width * height)

        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * 4
                // BGRA: B=0, G=1, R=2, A=3
                let b = Int(ptr[offset])
                let g = Int(ptr[offset + 1])
                let r = Int(ptr[offset + 2])
                grayscale[y * width + x] = UInt8((r + g + g + b) >> 2)
            }
        }

        return grayscale
    }
}
