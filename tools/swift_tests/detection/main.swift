import CoreGraphics
import CoreVideo
import FlutterMacOS
import Foundation
import ImageIO

/// Runs a photo through the real analyzer, runtime lookup, C++ core and model, and
/// reads the result from the message that Dart would get.
///
/// Arguments: model, photo, and "absent" when this binary was linked without
/// duet_media_detection.

final class Messenger: NSObject, FlutterBinaryMessenger {
    private(set) var results: [ApiAnalysisResult] = []

    func send(onChannel channel: String, message: Data?) {}

    func send(
        onChannel channel: String, message: Data?,
        binaryReply callback: FlutterBinaryReply? = nil
    ) {
        let decoded = DuetMediaApiPigeonCodec.shared.decode(message)
        results += (decoded as? [Any?])?.compactMap { $0 as? ApiAnalysisResult } ?? []
    }

    func setMessageHandlerOnChannel(
        _ channel: String, binaryMessageHandler handler: FlutterBinaryMessageHandler? = nil
    ) -> FlutterBinaryMessengerConnection { 0 }

    func cleanUpConnection(_ connection: FlutterBinaryMessengerConnection) {}
}

var checks = 0
func check(_ condition: Bool, _ message: String) {
    checks += 1
    guard !condition else { return }
    print("FAIL: \(message)")
    exit(1)
}

/// The photo as a camera delivers it: turn it clockwise by `turn` degrees to see
/// it upright.
func pixelBuffer(_ path: String, side: Int, turn: Int = 0) -> CVPixelBuffer {
    let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)!
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA, nil, &buffer)
    CVPixelBufferLockBaseAddress(buffer!, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer!, []) }
    let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer!), width: side, height: side,
        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!),
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
    )!
    let half = CGFloat(side) / 2
    context.translateBy(x: half, y: half)
    context.rotate(by: CGFloat(turn) * .pi / 180)
    context.translateBy(x: -half, y: -half)
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    return buffer!
}

let arguments = CommandLine.arguments
let model = arguments[1]
let photo = pixelBuffer(arguments[2], side: 640)
let linked = arguments.count < 4
DetectionRuntime.connect()

/// Feeds the photo until `count` results arrived.
func analyze(
    _ config: ApiFrameAnalysisConfig, count: Int, frame: CVPixelBuffer = photo,
    turn: Int = 0
) -> (results: [ApiAnalysisResult], events: [ApiDetectionActionConfig], errors: [String], stats: ApiCameraPerfStats) {
    let messenger = Messenger()
    let lock = NSLock()
    var events: [ApiDetectionActionConfig] = []
    var errors: [String] = []
    let analyzer = FrameAnalyzer(
        flutterApi: DuetMediaFlutterApi(binaryMessenger: messenger),
        lensDirection: .back, cameraId: "test",
        uprightRotation: { Int64(turn) }
    ) { actions in
        lock.withLock { events.append(actions) }
    }
    analyzer.onAnalyzerError = { code, message in
        lock.withLock { errors.append("\(code): \(message)") }
    }
    analyzer.configure(config: config)
    let deadline = Date(timeIntervalSinceNow: 30)
    while messenger.results.count < count, Date() < deadline {
        analyzer.analyzeBGRAPixelBuffer(frame)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }
    return lock.withLock { (messenger.results, events, errors, analyzer.perfStats()) }
}

var config = ApiFrameAnalysisConfig()
config.skipFrames = 1
config.modelPath = model
config.actions = ApiDetectionActionConfig(takePhoto: true)
let run = analyze(config, count: 3)
check(run.results.count >= 3, "got \(run.results.count) results")
check((run.results[0].luminance ?? 0) > 0.1, "the photo is not black")

if linked {
    check(run.errors.isEmpty, "model errors: \(run.errors)")
    check(run.stats.activeDelegate == "xnnpack", "delegate \(run.stats.activeDelegate ?? "none")")
    for result in run.results {
        check(result.objectDetected, "a person is in the photo")
        check(result.objectClassId == 0, "class \(String(describing: result.objectClassId))")
        check(result.objectScore > 0.8, "score \(result.objectScore)")
        let box = result.detections!.first!
        check(box.ymax - box.ymin > 0.9 && box.xmax < 0.8, "box \(box)")
    }
    check(run.events.count == 1, "one event inside the debounce time, got \(run.events)")
    check(run.events[0].takePhoto == true, "the default action")

    let upright = run.results[0].detections!.first!
    for turn in [90, 180, 270] {
        let frame = pixelBuffer(arguments[2], side: 640, turn: turn)
        let blind = analyze(config, count: 1, frame: frame)
        let turned = analyze(config, count: 1, frame: frame, turn: turn)
        let before = blind.results[0].objectClassId == 0 ? blind.results[0].objectScore : 0
        let result = turned.results[0]
        print("photo turned by \(turn): person \(before) as it is, \(result.objectScore) upright")
        check(abs(result.objectScore - run.results[0].objectScore) < 0.05, "as sure as upright")
        let box = result.detections!.first!
        let height = turn == 180 ? box.ymax - box.ymin : box.xmax - box.xmin
        check(abs(height - (upright.ymax - upright.ymin)) < 0.05, "the box lies as the frame")
        let start = [90: box.ymin, 180: 1 - box.xmax, 270: box.ymin][turn]!
        let expected = turn == 90 ? 1 - upright.xmax : upright.xmin
        check(abs(start - expected) < 0.05, "box \(box), upright \(upright)")
    }

    var override = config
    let record = ApiDetectionActionConfig(startRecording: true)
    override.classActions = [
        ApiClassActionOverride(classId: 0, actions: config.actions!),
        ApiClassActionOverride(classId: 0, actions: record),
    ]
    check(analyze(override, count: 1).events == [record], "a class has its own action")
    override.classActions = [ApiClassActionOverride(classId: 0, actions: .init())]
    check(analyze(override, count: 1).events.isEmpty, "a class can do nothing")

    config.preferredDelegate = "cpu"
    let cpu = analyze(config, count: 1)
    check(cpu.stats.activeDelegate == "cpu", "asked for the plain CPU")
    check(cpu.results[0].objectClassId == 0, "the plain CPU finds the person too")

    config.modelPath = model + ".missing"
    let missing = analyze(config, count: 1)
    check(missing.errors.count == 1, "a missing model is reported once")
    check(!missing.results[0].objectDetected, "nothing is found without a model")
} else {
    check(run.errors.count == 1, "the missing runtime is reported once")
    check(run.errors[0].contains("not linked"), run.errors[0])
    check(run.results.allSatisfy { !$0.objectDetected }, "nothing is found")
    check(run.stats.activeDelegate == "none", "no delegate")
}
print("OK: \(checks) detection checks passed, runtime \(linked ? "linked" : "absent")")
