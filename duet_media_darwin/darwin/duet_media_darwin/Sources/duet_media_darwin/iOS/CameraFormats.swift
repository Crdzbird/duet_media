#if os(iOS)

import AVFoundation

extension AVCaptureDevice {

    /// A format of the current size that can run at [fps]: the current one when
    /// it can, or nil when there is none.
    func format(withFps fps: Int) -> AVCaptureDevice.Format? {
        if activeFormat.supports(fps: fps) { return activeFormat }
        let size = activeFormat.size
        return formats
            .filter { $0.size == size && $0.supports(fps: fps) }
            .min { $0.maxFps < $1.maxFps }
    }
}

extension AVCaptureDevice.Format {

    fileprivate var size: CGSize {
        let size = CMVideoFormatDescriptionGetDimensions(formatDescription)
        return CGSize(width: Int(size.width), height: Int(size.height))
    }

    fileprivate var maxFps: Double {
        videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
    }

    fileprivate func supports(fps: Int) -> Bool {
        videoSupportedFrameRateRanges.contains {
            Int($0.minFrameRate.rounded(.down)) <= fps
                && fps <= Int($0.maxFrameRate.rounded(.up))
        }
    }
}

#endif
