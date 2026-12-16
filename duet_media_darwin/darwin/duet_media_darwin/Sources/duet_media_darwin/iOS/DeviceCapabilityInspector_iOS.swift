#if os(iOS)

import AVFoundation
import Foundation
#if COCOAPODS
@_implementationOnly import duet_media_native
#else
import duet_media_native
#endif

/// Queries the device for available cameras and capabilities,
/// returning Pigeon-generated types.
enum DeviceCapabilityInspector {

    /// Returns an `ApiDeviceCapabilities` describing the device's camera capabilities.
    static func queryCapabilities() -> ApiDeviceCapabilities {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [
                .builtInWideAngleCamera,
                .builtInUltraWideCamera,
                .builtInTelephotoCamera,
            ],
            mediaType: .video,
            position: .unspecified
        )

        let devices = discoverySession.devices
        var cameras: [ApiCameraDescription] = []

        for device in devices {
            let direction: ApiLensDirection
            switch device.position {
            case .back:
                direction = .back
            case .front:
                direction = .front
            default:
                direction = .external
            }

            let id: String
            switch device.position {
            case .back:
                id = "back_camera"
            case .front:
                id = "front_camera"
            default:
                id = device.uniqueID
            }

            // Avoid duplicates (multiple back cameras with different lens types).
            if cameras.contains(where: { $0.id == id }) {
                continue
            }

            // All iOS camera sensors are landscape-mounted — 90°, exactly
            // what every rotation formula in this plugin assumes (a 0 here
            // would break Dart-side rotation math built from capabilities).
            cameras.append(ApiCameraDescription(
                id: id,
                lensDirection: direction,
                sensorOrientation: iosSensorOrientationDegrees,
                minZoom: Double(device.minAvailableVideoZoomFactor),
                maxZoom: Double(device.maxAvailableVideoZoomFactor),
                // iOS exposure bias is continuous, so no step is reported.
                minExposureOffset: Double(device.minExposureTargetBias),
                maxExposureOffset: Double(device.maxExposureTargetBias),
                exposureOffsetStep: nil,
                hasFlash: device.hasFlash,
                maxFps: maxFrameRate(for: device, highSpeedOnly: false),
                maxHighSpeedFps: maxFrameRate(for: device, highSpeedOnly: true),
                // Always empty on Apple platforms: every lens is already
                // its own AVCaptureDevice, so there is nothing hidden
                // behind a logical id the way Android hides five back
                // sensors behind camera "0". An empty list here means
                // "no sensors are being concealed", not "unknown".
                physicalCameraIds: []
            ))
        }

        let lenses = Set(cameras.map(\.lensDirection))
        let supportsDual = AVCaptureMultiCamSession.isMultiCamSupported
            && lenses.isSuperset(of: [.front, .back])
        let maxSingle = maxResolutionPreset(
            for: devices.first(where: { $0.position == .back }) ?? devices.first
        )
        let maxDual: ApiResolutionPreset? = supportsDual ? .hd720 : nil

        return ApiDeviceCapabilities(
            supportsDualCamera: supportsDual,
            maxSingleResolution: maxSingle,
            maxDualResolution: maxDual,
            cameras: cameras,
            // Asked of the native bridge rather than hardcoded, so this
            // stays honest if the pod is ever built without TensorFlowLiteC:
            // the bridge reports the configuration it was actually compiled
            // in, exactly as it does for detector_load_model().
            supportsObjectDetection: detector_object_detection_available() != 0,
            // AVFoundation exposes no enumeration of runnable camera
            // COMBINATIONS the way Android's getConcurrentCameraIds()
            // does — only whether multi-cam is supported at all, and a
            // per-configuration hardwareCost you can read after building
            // a session graph. So the set list stays empty here and the
            // number is what the platform will commit to up front: 2
            // where multi-cam is supported (the pair this plugin
            // implements), 1 otherwise. Devices may manage a third input
            // under the cost budget; until that is measured on hardware
            // (roadmap N1), claiming it would be a guess.
            maxConcurrentCameras: supportsDual ? 2 : min(1, Int64(cameras.count)),
            concurrentCameraSets: []
        )
    }

    // MARK: - Private

    /// Highest frame rate across [device]'s formats (F3.2).
    ///
    /// A "high-speed" format is one whose rate exceeds what a standard
    /// session preset selects — AVFoundation exposes no explicit flag, so
    /// they are separated by the [highSpeedThreshold] rate: at or below it
    /// a format is reachable by pinning `activeVideoMinFrameDuration` on a
    /// preset-configured session, above it the app must select
    /// `activeFormat` explicitly (slow-motion capture). Returns nil when
    /// no format qualifies.
    private static func maxFrameRate(
        for device: AVCaptureDevice, highSpeedOnly: Bool
    ) -> Int64? {
        var best: Double = 0
        for format in device.formats {
            for range in format.videoSupportedFrameRateRanges {
                let rate = range.maxFrameRate
                let isHighSpeed = rate > highSpeedThreshold
                guard isHighSpeed == highSpeedOnly else { continue }
                best = max(best, rate)
            }
        }
        return best > 0 ? Int64(best.rounded()) : nil
    }

    /// Frame rates above this need an explicit `activeFormat` selection.
    private static let highSpeedThreshold: Double = 60

    private static func maxResolutionPreset(for device: AVCaptureDevice?) -> ApiResolutionPreset {
        guard let device = device else { return .hd720 }

        var maxHeight: Int32 = 0
        for format in device.formats {
            let desc = format.formatDescription
            let dimensions = CMVideoFormatDescriptionGetDimensions(desc)
            if dimensions.height > maxHeight {
                maxHeight = dimensions.height
            }
        }

        if maxHeight >= 2160 {
            return .uhd2160
        } else if maxHeight >= 1080 {
            return .fhd1080
        } else if maxHeight >= 720 {
            return .hd720
        } else {
            return .sd480
        }
    }
}

#endif
