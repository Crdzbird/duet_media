import AVFoundation
import Foundation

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
                hasFlash: device.hasFlash
            ))
        }

        let supportsDual = AVCaptureMultiCamSession.isMultiCamSupported
        let maxSingle = maxResolutionPreset(
            for: devices.first(where: { $0.position == .back }) ?? devices.first
        )
        let maxDual: ApiResolutionPreset? = supportsDual ? .hd720 : nil

        return ApiDeviceCapabilities(
            supportsDualCamera: supportsDual,
            maxSingleResolution: maxSingle,
            maxDualResolution: maxDual,
            cameras: cameras
        )
    }

    // MARK: - Private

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
