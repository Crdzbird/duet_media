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

func pixelBuffer(_ path: String, side: Int) -> CVPixelBuffer {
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
    _ config: ApiFrameAnalysisConfig, count: Int
) -> (results: [ApiAnalysisResult], events: [ApiDetectionActionConfig], errors: [String], stats: ApiCameraPerfStats) {
    let messenger = Messenger()
    let lock = NSLock()
    var events: [ApiDetectionActionConfig] = []
    var errors: [String] = []
    let analyzer = FrameAnalyzer(
        flutterApi: DuetMediaFlutterApi(binaryMessenger: messenger),
        lensDirection: .back, cameraId: "test"
    ) { actions in
        lock.withLock { events.append(actions) }
    }
    analyzer.onAnalyzerError = { code, message in
        lock.withLock { errors.append("\(code): \(message)") }
    }
    analyzer.configure(config: config)
    let deadline = Date(timeIntervalSinceNow: 30)
    while messenger.results.count < count, Date() < deadline {
        analyzer.analyzeBGRAPixelBuffer(photo)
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
