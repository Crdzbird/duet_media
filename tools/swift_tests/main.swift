import CoreImage
import Foundation

/// Stand-in for the Pigeon class, which lives in a file that imports Flutter.
struct ApiLiveFrameConfig {
    var longEdge: Int64? = nil
    var maxWidth: Int64? = nil
    var maxHeight: Int64? = nil
    var aspectRatio: Double? = nil
    var jpegQuality: Int64? = nil
}

var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    guard actual != expected else {
        print("ok   \(name)")
        return
    }
    failures += 1
    print("FAIL \(name): expected \(expected), got \(actual)")
}

func plan(_ w: Int, _ h: Int, long: Int? = nil, bw: Int? = nil, bh: Int? = nil, ratio: Double? = nil) -> LiveFramePlan {
    LiveFrameGeometry.plan(
        sourceWidth: w,
        sourceHeight: h,
        request: LiveFrameRequest(longEdge: long, maxWidth: bw, maxHeight: bh, aspectRatio: ratio)
    )
}

let box = plan(1280, 960, bw: 640, bh: 480)
expect([box.cropX, box.cropY, box.cropWidth, box.cropHeight], [0, 0, 1280, 960], "sensor ratio keeps the whole frame")
expect([box.outputWidth, box.outputHeight], [640, 480], "bounds scale to 640x480")

let wide = plan(1280, 960, long: 1280, ratio: 16.0 / 9.0)
expect([wide.cropX, wide.cropY, wide.cropWidth, wide.cropHeight], [0, 120, 1280, 720], "16:9 crops the middle rows")
expect([wide.outputWidth, wide.outputHeight], [1280, 720], "16:9 delivers 1280x720")

let square = plan(1280, 960, long: 720, ratio: 1)
expect([square.cropX, square.cropWidth, square.cropHeight], [160, 960, 960], "1:1 crops the middle columns")
expect([square.outputWidth, square.outputHeight], [720, 720], "1:1 delivers 720x720")

let fit = plan(1280, 960, bw: 1280, bh: 720)
expect([fit.outputWidth, fit.outputHeight], [960, 720], "box keeps the ratio")

let hd = plan(1920, 1080, bw: 1280, bh: 720)
expect([hd.outputWidth, hd.outputHeight], [1280, 720], "1080p session scales to 720p")

let small = plan(640, 480, bw: 1920, bh: 1080)
expect([small.outputWidth, small.outputHeight], [640, 480], "never scales up")

let odd = plan(1280, 960, long: 333, ratio: 1.37)
expect([odd.outputWidth % 2, odd.outputHeight % 2, odd.cropX % 2, odd.cropY % 2], [0, 0, 0, 0], "everything even")

let decoded = LiveFrameRequest(config: ApiLiveFrameConfig(longEdge: 1, maxWidth: 0, maxHeight: 480, aspectRatio: .nan))
expect(decoded, LiveFrameRequest(longEdge: nil, maxWidth: nil, maxHeight: 480, aspectRatio: nil), "drops invalid values")

/// A width x height RGBA image whose pixel at (x, y), y down from the top,
/// is `color(x, y)`.
func makeImage(_ width: Int, _ height: Int, _ color: (Int, Int) -> [UInt8]) -> CIImage {
    var bytes = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
        for x in 0..<width {
            let c = color(x, y)
            let i = (y * width + x) * 4
            bytes[i] = c[0]
            bytes[i + 1] = c[1]
            bytes[i + 2] = c[2]
        }
    }
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    let cg = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    )!
    return CIImage(cgImage: cg)
}

/// Renders `image` and returns its size and the set of distinct colours,
/// each channel rounded to the nearest 64 to absorb filtering.
func rendered(_ image: CIImage) -> (Int, Int, Set<[Int]>) {
    let width = Int(image.extent.width)
    let height = Int(image.extent.height)
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let context = CIContext(options: [.workingColorSpace: NSNull()])
    context.render(
        image, toBitmap: &bytes, rowBytes: width * 4,
        bounds: CGRect(x: 0, y: 0, width: width, height: height),
        format: .RGBA8, colorSpace: nil
    )
    var colours = Set<[Int]>()
    for i in stride(from: 0, to: bytes.count, by: 4) {
        colours.insert([Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2])].map { ($0 + 32) / 64 * 64 })
    }
    return (width, height, colours)
}

let red: [UInt8] = [255, 0, 0]
let green: [UInt8] = [0, 255, 0]
let blue: [UInt8] = [0, 0, 255]
let greenKey = [0, 256, 0]

let rows = makeImage(1280, 960) { _, y in y < 120 ? red : (y >= 840 ? blue : green) }
let wideImage = rendered(LiveFrameImage.render(rows, plan: wide))
expect([wideImage.0, wideImage.1], [1280, 720], "16:9 render is 1280x720")
expect(wideImage.2, [greenKey], "16:9 render keeps only the middle rows")

let columns = makeImage(1280, 960) { x, _ in x < 160 ? red : (x >= 1120 ? blue : green) }
let squareImage = rendered(LiveFrameImage.render(columns, plan: square))
expect([squareImage.0, squareImage.1], [720, 720], "1:1 render is 720x720")
expect(squareImage.2, [greenKey], "1:1 render keeps only the middle columns")

let halves = makeImage(1280, 960) { x, y in y < 480 ? red : blue }
let boxImage = rendered(LiveFrameImage.render(halves, plan: box))
expect([boxImage.0, boxImage.1], [640, 480], "box render is 640x480")
expect(boxImage.2.count, 2, "box render keeps both halves")

if failures > 0 {
    print("\(failures) failure(s)")
    exit(1)
}
print("all live frame geometry checks passed")
