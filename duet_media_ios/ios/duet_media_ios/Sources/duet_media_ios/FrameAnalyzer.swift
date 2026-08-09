import CoreVideo
import Foundation
import duet_media_native

/// Delegates frame analysis to the embedded duet_media_native C++ bridge.
///
/// Runs motion detection on every analyzed frame and, when a TFLite model is
/// configured, object detection too — feeding the full-color BGRA frame
/// directly (`detect_objects_bgra`), which scores far better than grayscale.
/// When an object is detected above the threshold it emits the result to Dart
/// and (when the winning class's action set enables any detection action)
/// fires the debounced `onDetectionEvent` callback — carrying the winning
/// class id — once per event rather than every frame; the owning session
/// resolves that class's action set (per-class overrides first, F2.4) and
/// executes every enabled action.
///
/// Detections can be narrowed with a class allowlist and stabilized with a
/// consecutive-hit requirement (the same class must win N analyzed frames in
/// a row before it is reported or acted on).
///
/// Each analyzer owns its own native detector context (one per camera
/// stream); results are stamped with the source lens and camera id so callers
/// can tell streams apart.
///
/// Threading: analysis runs on the analyzer's OWN serial queue, never the
/// capture queue — model inference takes tens of milliseconds, and inline in
/// `captureOutput` it makes `alwaysDiscardsLateVideoFrames` drop the next
/// frames (preview stutter AND recording judder, since dropped frames never
/// reach the writer). `analyzeBGRAPixelBuffer` retains the CVPixelBuffer and
/// hops queues (zero-copy); while the worker is busy with the previous frame
/// new frames are dropped (latest-wins), so a slow model self-paces instead
/// of starving the capture pool. All native detector calls (reset, load,
/// inference, destroy) are serialized on the worker queue.
final class FrameAnalyzer {

    private let flutterApi: DuetMediaFlutterApi
    private let onDetectionEvent: (Int64) -> Void

    /// Serial worker that owns every native detector call.
    private let analysisQueue: DispatchQueue

    /// Latest-wins gate. Guarded by `busyLock` (checked on the capture
    /// queue, cleared on the worker).
    private let busyLock = NSLock()
    private var workerBusy = false

    // Perf counters (P0 roadmap): guarded by `busyLock` (already taken on
    // both the capture-queue gate and the worker), read via [perfStats].
    // iOS hands the CVPixelBuffer over zero-copy, so stagingCopyUs is 0.
    private var perfAnalyzedFrames: Int64 = 0
    private var perfDroppedFrames: Int64 = 0
    private var perfAnalyzedFpsEma = 0.0
    private var perfNativeUsEma = 0.0
    private var perfLastStart: UInt64 = 0

    /// Snapshot of this analyzer's rolling measurements. Any thread.
    func perfStats() -> ApiCameraPerfStats {
        busyLock.lock()
        defer { busyLock.unlock() }
        return ApiCameraPerfStats(
            cameraId: cameraId,
            analyzedFrames: perfAnalyzedFrames,
            droppedFrames: perfDroppedFrames,
            analyzedFps: perfAnalyzedFpsEma,
            stagingCopyUs: 0,
            nativeAnalysisUs: perfNativeUsEma,
            activeDelegate: detector_delegate_name(detectorContext)
                .map { String(cString: $0) },
            effectiveSkipFrames: Int64(effectiveSkip)
        )
    }

    private static func ema(_ current: Double, _ sample: Double) -> Double {
        current == 0 ? sample : current * 0.8 + sample * 0.2
    }

    /// Invoked with (code, message) when the analyzer hits a load-time error —
    /// currently only a failed TFLite model load during [configure]. Never
    /// fired per frame, so the owning session can forward it to Dart as a
    /// capture error event without spam. Set before calling [configure].
    var onAnalyzerError: ((String, String) -> Void)?

    /// Lens and platform id of the camera stream feeding this analyzer.
    private let lensDirection: ApiLensDirection
    private let cameraId: String

    /// Per-stream native detector context. Owned by this analyzer so the
    /// frame-differencing state is never shared with another camera stream.
    private let detectorContext: OpaquePointer?

    private var frameCounter: Int = 0
    private var skipFrames: Int = 3

    // Adaptive cadence (P2.4). When `loadTarget` is set, the effective skip
    // is re-solved on every delivered frame so the worker's busy fraction
    // (nativeAnalysisUs / (skip * frameIntervalUs)) tracks the target;
    // `skipFrames` becomes the floor. The cadence EMA lives on the capture
    // queue; `effectiveSkip` is guarded by `busyLock` so `perfStats` can
    // read it from any thread.
    private var loadTarget: Double = 0  // 0 = fixed cadence
    private var frameIntervalUsEma: Double = 0  // capture queue only
    private var lastArrivalNs: UInt64 = 0  // capture queue only
    private var effectiveSkip: Int = 3  // guarded by busyLock

    /// Accepted `analysisLoadTarget` band and the hard ceiling on the
    /// auto-tuned skip (~1 analysis/s at 30 fps).
    private static let minLoadTarget = 0.05
    private static let maxLoadTarget = 0.9
    private static let maxAdaptiveSkip = 30
    /// Frame-arrival gaps above this (0.5 s) are treated as stalls (app
    /// pause) and excluded from the cadence EMA.
    private static let maxPlausibleGapUs = 500_000.0
    private var motionThreshold: Float = 0.05
    private var deadZone: Int = 15
    private var enableHumanDetection: Bool = false
    /// Average-luminance threshold (0.0–1.0) below which a frame is
    /// reported as low-light.
    private var lowLightThreshold: Double = 0.15

    // Object detection (TFLite)
    private var modelLoaded = false
    private var detectionThreshold: Float = 0.5
    /// Whether the config's DEFAULT action set enables at least one action,
    /// plus the per-class enablement overrides (F2.4); together they gate
    /// the `onDetectionEvent` callback (a winning class whose resolved set
    /// is all-false fires nothing).
    private var actionsEnabled: Bool = false
    private var classActionsEnabled: [Int64: Bool] = [:]
    private var lastActionUptime: TimeInterval = 0
    private var actionDebounceSeconds: TimeInterval = 3.0
    /// Max detections reported per analyzed frame (P2.3 knob; 1...64).
    private var maxDetections = 16

    /// Classes eligible to win a frame. Empty accepts every class.
    private var allowedClassIds: Set<Int32> = []
    /// Consecutive analyzed frames the same class must win before it is
    /// reported / acted on (>= 1; 1 keeps single-frame behavior).
    private var requiredConsecutiveHits: Int = 1
    /// Class id of the current winning run, -1 when no run is active.
    private var runClassId: Int32 = -1
    /// Length of the current winning run in analyzed frames.
    private var runLength: Int = 0

    private(set) var isAnalyzing: Bool = false

    init(
        flutterApi: DuetMediaFlutterApi,
        lensDirection: ApiLensDirection,
        cameraId: String,
        onDetectionEvent: @escaping (Int64) -> Void = { _ in }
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

    /// Inference thread cap from the last `configure`; replayed on model
    /// hot-swap so a swap never reverts to the auto policy.
    private var analysisThreads: Int32 = 0

    // Motion-gated inference (roadmap P5.1). The model runs only on
    // frames that saw motion, plus a forced run every
    // `modelKeepAliveSeconds`, so a still scene stops paying tens of
    // milliseconds per frame to find nothing. While inference is skipped
    // the last detection set is replayed — nothing moved, so it is still
    // the best estimate and overlays/trackers stay steady.
    /// Suspended analysis (roadmap P5.5): frames are dropped at the
    /// cheapest gate while the model stays loaded, so resuming is free.
    var suspended = false

    // Duty-cycled analysis (roadmap P5.4): analyse for dutyOn seconds,
    // rest for dutyOff. dutyOff <= 0 analyses continuously.
    private var dutyOnSeconds: Double = 0
    private var dutyOffSeconds: Double = 0
    private var dutyStartUptime: Double = 0

    private var modelOnMotionOnly = false
    private var modelKeepAliveSeconds: Double = 5.0
    private var lastInferenceUptime: Double = 0
    private var cachedBoxes: [ApiDetectionBox]?
    private var cachedObjectDetected = false
    private var cachedObjectClassId: Int64?
    private var cachedObjectScore: Double = 0.0

    func configure(config: ApiFrameAnalysisConfig) {
        // Analyze 1 of every N frames (N >= 1). N = 1 analyzes every frame.
        skipFrames = max(1, config.skipFrames.map { Int($0) } ?? 3)
        // Adaptive cadence (P2.4): outside the valid band means fixed.
        let target = config.analysisLoadTarget ?? 0
        loadTarget =
            (Self.minLoadTarget...Self.maxLoadTarget).contains(target) ? target : 0
        frameIntervalUsEma = 0
        lastArrivalNs = 0
        busyLock.lock()
        effectiveSkip = skipFrames
        busyLock.unlock()
        motionThreshold = config.motionThreshold.map { Float($0) } ?? 0.05
        deadZone = config.motionDeadZone.map { Int($0) } ?? 15
        enableHumanDetection = config.enableHumanDetection ?? false
        lowLightThreshold = min(max(config.lowLightThreshold ?? 0.15, 0.0), 1.0)
        detectionThreshold = config.detectionThreshold.map { Float($0) } ?? 0.5
        maxDetections = min(64, max(1, config.maxDetections.map { Int($0) } ?? 16))
        let actions = config.actions
        actionsEnabled = Self.enablesAnything(actions)
        classActionsEnabled = Dictionary(
            uniqueKeysWithValues: (config.classActions ?? []).map {
                ($0.classId, Self.enablesAnything($0.actions))
            }
        )
        actionDebounceSeconds = Double(config.debounceMs ?? 3000) / 1000.0
        let newAllowed = Set((config.allowedClassIds ?? []).map { Int32($0) })
        let newHits = max(1, config.consecutiveHits.map { Int($0) } ?? 1)
        frameCounter = 0

        // All native work (reset, model load) and the worker-owned filter
        // state move to the analysis queue: a model load takes hundreds of
        // milliseconds and must never stall the calling camera queue, and
        // the queue hop also serializes it against any in-flight inference.
        // Inference thread cap (roadmap P3.6): 0 = the native auto
        // policy. Stored so a model hot-swap keeps the same cap.
        analysisThreads = Int32(config.analysisThreads ?? 0)
        dutyOnSeconds = max(0, Double(config.analysisDutyOnMs ?? 0) / 1000.0)
        dutyOffSeconds = max(0, Double(config.analysisDutyOffMs ?? 0) / 1000.0)
        // A configure starts the cycle analysing, so the first burst is
        // immediate rather than landing mid-rest.
        dutyStartUptime = ProcessInfo.processInfo.systemUptime
        modelOnMotionOnly = config.modelOnMotionOnly ?? false
        modelKeepAliveSeconds = Double(config.modelKeepAliveMs ?? 5000) / 1000.0
        // A new configuration invalidates the replay cache: its boxes
        // describe the old model/threshold/allowlist.
        lastInferenceUptime = 0
        cachedBoxes = nil
        cachedObjectDetected = false
        cachedObjectClassId = nil
        cachedObjectScore = 0
        let threads = analysisThreads
        let modelPath = config.modelPath
        analysisQueue.async { [weak self] in
            guard let self = self else { return }
            self.allowedClassIds = newAllowed
            self.requiredConsecutiveHits = newHits
            self.runClassId = -1
            self.runLength = 0
            self.lastActionUptime = 0

            detector_reset(self.detectorContext)

            if let path = modelPath {
                self.modelLoaded =
                    detector_load_model(self.detectorContext, path, 0, threads) != 0
                if !self.modelLoaded {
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
            } else {
                self.modelLoaded = false
            }
        }

        isAnalyzing = true
    }

    func stop() {
        isAnalyzing = false
    }

    /// Hot-swaps the detection model (F2.5) without restarting analysis:
    /// the load runs on the worker queue (strictly ordered after any
    /// in-flight inference), motion analysis and the current model keep
    /// running until it lands, and a failed load keeps the previous model
    /// (the native swap is atomic). The consecutive-hit run resets — class
    /// ids change meaning with the model. `onDone` fires on the worker
    /// queue with success and, on failure, the native error message.
    func setModel(
        path: String, onDone: @escaping (Bool, String) -> Void
    ) {
        analysisQueue.async { [weak self] in
            guard let self = self else {
                onDone(false, "analyzer released")
                return
            }
            self.runClassId = -1
            self.runLength = 0
            let loaded = detector_load_model(
                self.detectorContext, path, 0, self.analysisThreads) != 0
            if loaded {
                self.modelLoaded = true
                onDone(true, "")
            } else {
                // The previous model (if any) is still loaded and running;
                // modelLoaded keeps its value.
                let detail = detector_last_error(self.detectorContext)
                    .map { String(cString: $0) } ?? ""
                onDone(
                    false,
                    detail.isEmpty
                        ? "Failed to load detection model at \(path)"
                        : detail
                )
            }
        }
    }

    /// Hands a BGRA `CVPixelBuffer` off to the analysis worker (motion,
    /// optional human presence, optional TFLite object detection).
    ///
    /// Call this from the video capture queue. Returns immediately: the
    /// buffer is retained across the queue hop (zero-copy) and analyzed on
    /// the worker; when the worker is still busy with the previous frame,
    /// this frame is dropped (latest-wins) so at most one pool buffer is
    /// ever held beyond the capture callback.
    func analyzeBGRAPixelBuffer(_ pixelBuffer: CVPixelBuffer) {
        guard isAnalyzing, !suspended else { return }

        // Duty cycle (P5.4): checked before any per-frame work, so an
        // idle span costs a subtraction. The camera keeps streaming;
        // only analysis rests.
        if dutyOffSeconds > 0 {
            let period = dutyOnSeconds + dutyOffSeconds
            let elapsed = ProcessInfo.processInfo.systemUptime - dutyStartUptime
            if elapsed.truncatingRemainder(dividingBy: period) >= dutyOnSeconds {
                return
            }
        }

        // Arrival cadence is measured on every DELIVERED frame (before skip
        // gating) — it is the camera's rate, not the analysis rate.
        let nowNs = DispatchTime.now().uptimeNanoseconds
        if lastArrivalNs != 0 {
            let gapUs = Double(nowNs - lastArrivalNs) / 1_000.0
            // Guard against stalls (app pause) polluting the cadence EMA.
            if gapUs < Self.maxPlausibleGapUs {
                frameIntervalUsEma = Self.ema(frameIntervalUsEma, gapUs)
            }
        }
        lastArrivalNs = nowNs

        // Adaptive skip (P2.4): busy fraction = analysisUs/(skip*intervalUs);
        // solve for the skip that puts it at the target. Configured
        // skipFrames is the floor, maxAdaptiveSkip the ceiling.
        busyLock.lock()
        let analysisUs = perfNativeUsEma
        let skip: Int
        if loadTarget > 0, frameIntervalUsEma > 0, analysisUs > 0 {
            let solved = (analysisUs / (loadTarget * frameIntervalUsEma))
                .rounded(.up)
            skip = min(Self.maxAdaptiveSkip, max(skipFrames, Int(solved)))
        } else {
            skip = skipFrames
        }
        effectiveSkip = skip
        busyLock.unlock()

        // Process every Nth frame, including the first.
        if frameCounter >= skip { frameCounter = 0 }
        let process = frameCounter == 0
        frameCounter += 1
        guard process else { return }

        busyLock.lock()
        if workerBusy {
            perfDroppedFrames += 1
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

        // Perf: frame cadence + section timing (P0 roadmap).
        let startNs = DispatchTime.now().uptimeNanoseconds
        busyLock.lock()
        if perfLastStart != 0 {
            let gapS = Double(startNs - perfLastStart) / 1e9
            if gapS > 0 {
                perfAnalyzedFpsEma = Self.ema(perfAnalyzedFpsEma, 1.0 / gapS)
            }
        }
        perfLastStart = startNs
        perfAnalyzedFrames += 1
        busyLock.unlock()
        defer {
            let elapsedUs =
                Double(DispatchTime.now().uptimeNanoseconds - startNs) / 1_000.0
            busyLock.lock()
            perfNativeUsEma = Self.ema(perfNativeUsEma, elapsedUs)
            busyLock.unlock()
        }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        // One lock scope covers every native read of this frame (motion,
        // optional human grayscale, optional TFLite). CVPixelBuffer lock
        // counts nest, but a single scope keeps the discipline obvious and
        // avoids re-resolving the base address per call.
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
            return
        }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bgra = baseAddress.assumingMemoryBound(to: UInt8.self)

        // Motion + average luminance in a single native pass over the BGRA
        // frame (detect_motion_bgra samples its fixed 160x120 grid directly),
        // replacing the old full-resolution Swift grayscale walk and the
        // separate luminance subsample. out = [change_pct, motion_flag,
        // avg_luma]; the lowLight comparison stays here in Swift.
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
        // detect_motion_bgra just filled). detect_human still consumes a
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

        // Object detection (TFLite, full-color from the BGRA frame).
        var objectDetected = false
        var objectClassId: Int64?
        var objectScore: Double = 0.0
        var detectionBoxes: [ApiDetectionBox]?

        // Motion gate (P5.1): inference costs 50-150x what motion
        // detection does, so a still scene must not pay for it. The
        // keep-alive still forces a periodic run, and the first frame
        // after configure always runs (lastInferenceUptime == 0).
        let nowUptime = ProcessInfo.processInfo.systemUptime
        let runModel = modelLoaded && (
            !modelOnMotionOnly
                || motionDetected
                || nowUptime - lastInferenceUptime >= modelKeepAliveSeconds
        )
        if modelLoaded && !runModel {
            // Static scene: replay the last detections unchanged. The
            // consecutive-hit run and detection actions are deliberately
            // NOT re-evaluated — there is no new evidence, and a frozen
            // scene must not re-trigger a photo or recording.
            detectionBoxes = cachedBoxes
            objectDetected = cachedObjectDetected
            objectClassId = cachedObjectClassId
            objectScore = cachedObjectScore
        }
        if runModel {
            lastInferenceUptime = nowUptime
            let (winner, boxes) = detectObjects(
                bgra: bgra, width: width, height: height,
                bytesPerRow: bytesPerRow
            )
            detectionBoxes = boxes
            if let winner = winner {
                // Consecutive-hit gate: the same class must win N analyzed
                // frames in a row before it is reported or acted on.
                if winner.class_id == runClassId {
                    runLength += 1
                } else {
                    runClassId = winner.class_id
                    runLength = 1
                }
                if runLength >= requiredConsecutiveHits {
                    objectDetected = true
                    objectClassId = Int64(winner.class_id)
                    objectScore = Double(winner.score)
                    maybeTriggerEvent(classId: Int64(winner.class_id))
                }
            } else {
                // A frame without an allowed winner breaks the run.
                runClassId = -1
                runLength = 0
            }
            cachedBoxes = detectionBoxes
            cachedObjectDetected = objectDetected
            cachedObjectClassId = objectClassId
            cachedObjectScore = objectScore
        }

        let result = ApiAnalysisResult(
            motionDetected: motionDetected,
            changePercentage: Double(changePercentage),
            humanDetected: humanDetected,
            humanConfidence: humanConfidence,
            objectDetected: objectDetected,
            objectClassId: objectClassId,
            objectScore: objectScore,
            lensDirection: lensDirection,
            cameraId: cameraId,
            luminance: luminance,
            lowLight: luminance < lowLightThreshold,
            detections: detectionBoxes
        )

        DispatchQueue.main.async { [weak self] in
            self?.flutterApi.onAnalysisResult(result: result) { _ in }
        }
    }

    // MARK: - Private

    /// Runs the TFLite detector on the BGRA base address; returns the winning
    /// detection (nil when nothing qualifies) and every above-threshold
    /// detection as Pigeon bounding boxes for the Dart overlay. The native
    /// side returns detections sorted by score descending and pre-filtered to
    /// >= threshold, so the first allowed entry is the top allowed detection
    /// (with an empty allowlist that is simply the top detection).
    ///
    /// `bgra` must point into a pixel buffer the caller has locked with
    /// CVPixelBufferLockBaseAddress — runAnalysis holds one lock scope
    /// around every native call on the frame.
    private func detectObjects(
        bgra: UnsafePointer<UInt8>, width: Int, height: Int, bytesPerRow: Int
    ) -> (winner: Detection?, boxes: [ApiDetectionBox]?) {
        var detections = [Detection](
            repeating: Detection(), count: maxDetections
        )
        let count = detections.withUnsafeMutableBufferPointer { buf -> Int32 in
            detect_objects_bgra(
                detectorContext,
                bgra,
                Int32(width),
                Int32(height),
                Int32(bytesPerRow),
                detectionThreshold,
                buf.baseAddress,
                Int32(buf.count)
            )
        }
        guard count > 0 else { return (nil, nil) }
        let hits = detections[0..<Int(count)]
        let boxes = hits.map {
            ApiDetectionBox(
                classId: Int64($0.class_id),
                score: Double($0.score),
                ymin: Double($0.ymin),
                xmin: Double($0.xmin),
                ymax: Double($0.ymax),
                xmax: Double($0.xmax)
            )
        }
        if allowedClassIds.isEmpty {
            return (detections[0], boxes)
        }
        return (hits.first { allowedClassIds.contains($0.class_id) }, boxes)
    }

    /// Fires the detection-event callback for `classId` at most once per
    /// debounce window. A class with a per-class override uses that
    /// override's enablement; others use the default action set's. The
    /// debounce window is global across classes — an event for one class
    /// holds the window for all.
    private func maybeTriggerEvent(classId: Int64) {
        guard classActionsEnabled[classId] ?? actionsEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastActionUptime >= actionDebounceSeconds else { return }
        lastActionUptime = now
        onDetectionEvent(classId)
    }

    /// True when this action set triggers at least one action.
    private static func enablesAnything(
        _ actions: ApiDetectionActionConfig?
    ) -> Bool {
        (actions?.takePhoto ?? false)
            || (actions?.startRecording ?? false)
            || (actions?.startStreaming ?? false)
    }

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
