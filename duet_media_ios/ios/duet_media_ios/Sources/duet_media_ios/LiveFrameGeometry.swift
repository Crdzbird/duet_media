import Foundation

/// A live frame request decoded from `ApiLiveFrameConfig`. A nil
/// `aspectRatio` keeps the source's own ratio; nil bounds take the whole
/// crop.
struct LiveFrameRequest: Equatable {
    let longEdge: Int?
    let maxWidth: Int?
    let maxHeight: Int?
    let aspectRatio: Double?

    /// Decodes [config], dropping values that cannot describe a frame.
    init(config: ApiLiveFrameConfig) {
        longEdge = config.longEdge.map { Int($0) }.flatMap { $0 >= 2 ? $0 : nil }
        maxWidth = config.maxWidth.map { Int($0) }.flatMap { $0 >= 2 ? $0 : nil }
        maxHeight = config.maxHeight.map { Int($0) }.flatMap { $0 >= 2 ? $0 : nil }
        aspectRatio = config.aspectRatio.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }

    init(longEdge: Int?, maxWidth: Int?, maxHeight: Int?, aspectRatio: Double?) {
        self.longEdge = longEdge
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
        self.aspectRatio = aspectRatio
    }
}

/// How one live frame is cut from a capture buffer: the centred crop, in
/// top-left pixel coordinates, and the output size it is scaled to.
struct LiveFramePlan: Equatable {
    let sourceWidth: Int
    let sourceHeight: Int
    let cropX: Int
    let cropY: Int
    let cropWidth: Int
    let cropHeight: Int
    let outputWidth: Int
    let outputHeight: Int
}

/// Pure size arithmetic for the live frame stream, the same rules as the
/// Android `LiveFrameGeometry.plan`: the crop is the largest centred
/// rectangle with the requested ratio, the output is that crop scaled down
/// to the bound and never up, and every dimension is even.
enum LiveFrameGeometry {
    static func plan(
        sourceWidth: Int,
        sourceHeight: Int,
        request: LiveFrameRequest
    ) -> LiveFramePlan {
        let sourceAspect = Double(sourceWidth) / Double(max(1, sourceHeight))
        let ratio = request.aspectRatio ?? sourceAspect
        let wide = sourceAspect > ratio
        let cropWidth = min(
            even(sourceWidth),
            wide ? even(Int((Double(sourceHeight) * ratio).rounded())) : even(sourceWidth)
        )
        let cropHeight = min(
            even(sourceHeight),
            wide ? even(sourceHeight) : even(Int((Double(sourceWidth) / ratio).rounded()))
        )
        let scale = min(1.0, boundScale(cropWidth, cropHeight, request))
        return LiveFramePlan(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            cropX: ((sourceWidth - cropWidth) / 2) & ~1,
            cropY: ((sourceHeight - cropHeight) / 2) & ~1,
            cropWidth: cropWidth,
            cropHeight: cropHeight,
            outputWidth: even(Int((Double(cropWidth) * scale).rounded())),
            outputHeight: even(Int((Double(cropHeight) * scale).rounded()))
        )
    }

    private static func boundScale(_ width: Int, _ height: Int, _ request: LiveFrameRequest) -> Double {
        var scale = Double.greatestFiniteMagnitude
        if let longEdge = request.longEdge {
            scale = min(scale, Double(longEdge) / Double(max(width, height)))
        }
        if let boxWidth = request.maxWidth, let boxHeight = request.maxHeight {
            scale = min(scale, Double(boxWidth) / Double(width), Double(boxHeight) / Double(height))
        }
        return scale
    }

    private static func even(_ value: Int) -> Int {
        max(2, value & ~1)
    }
}
