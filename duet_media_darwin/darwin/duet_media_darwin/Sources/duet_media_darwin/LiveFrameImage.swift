import CoreImage
import Foundation

/// Applies a `LiveFramePlan` to a capture buffer's `CIImage`. Kept free of
/// Flutter so the host tests in tools/swift_tests can render it.
enum LiveFrameImage {
    /// The centred crop of `plan`, scaled to the planned output size and
    /// moved to the origin. The plan is in top-left pixel coordinates;
    /// Core Image's origin is bottom-left, so the crop's y is flipped.
    static func render(_ source: CIImage, plan: LiveFramePlan) -> CIImage {
        let flippedY = plan.sourceHeight - plan.cropY - plan.cropHeight
        let crop = CGRect(
            x: plan.cropX,
            y: flippedY,
            width: plan.cropWidth,
            height: plan.cropHeight
        )
        let scaleX = CGFloat(plan.outputWidth) / CGFloat(plan.cropWidth)
        let scaleY = CGFloat(plan.outputHeight) / CGFloat(plan.cropHeight)
        return source
            .cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            .cropped(to: CGRect(x: 0, y: 0, width: plan.outputWidth, height: plan.outputHeight))
    }
}
