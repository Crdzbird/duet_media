import AVFoundation
import Foundation

/// Queries the machine for available cameras and capabilities,
/// returning Pigeon-generated types.
enum DeviceCapabilityInspector {

    /// Device types to discover: the built-in camera plus external (USB)
    /// webcams. `.externalUnknown` was renamed `.external` in macOS 14.
    static var discoveryDeviceTypes: [AVCaptureDevice.DeviceType] {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
        if #available(macOS 14.0, *) {
            types.append(.external)
        } else {
            types.append(.externalUnknown)
        }
        return types
    }

    /// Returns an `ApiDeviceCapabilities` describing the machine's camera
    /// capabilities. Dual camera is never supported on macOS, and the
    /// mobile-only controls (zoom) report nil ranges.
    static func queryCapabilities() -> ApiDeviceCapabilities {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: discoveryDeviceTypes,
            mediaType: .video,
            position: .unspecified
        )

        let devices = discoverySession.devices
        var cameras: [ApiCameraDescription] = []

        for device in devices {
            // Desktop cameras rarely report a position: treat anything that
            // is not explicitly front/back as external (USB webcams, and the
            // built-in FaceTime camera on most machines).
            let direction: ApiLensDirection
            switch device.position {
            case .back:
                direction = .back
            case .front:
                direction = .front
            default:
                direction = .external
            }

            let id = device.uniqueID

            if cameras.contains(where: { $0.id == id }) {
                continue
            }

            // Desktop cameras are upright (sensorOrientation 0), and macOS
            // AVCaptureDevice exposes no zoom factor — nil min/max zoom.
            cameras.append(ApiCameraDescription(
                id: id,
                lensDirection: direction,
                sensorOrientation: macSensorOrientationDegrees,
                minZoom: nil,
                maxZoom: nil
            ))
        }

        let maxSingle = maxResolutionPreset(for: devices.first)

        return ApiDeviceCapabilities(
            supportsDualCamera: false,
            maxSingleResolution: maxSingle,
            maxDualResolution: nil,
            cameras: cameras,
            // macOS has never compiled object_detector.cpp or defined
            // GUARD_NEST_TFLITE — it is the detection-free configuration the
            // other platforms are now able to choose. A compile-time no, so
            // it is stated here rather than asked of the bridge.
            supportsObjectDetection: false,
            // macOS runs one capture session at a time here, and has no
            // AVCaptureMultiCamSession at all — that class is iOS-only.
            maxConcurrentCameras: 1,
            concurrentCameraSets: []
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
