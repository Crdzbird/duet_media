#if os(iOS)

import AVFoundation

/// The `DuetCameraLossReason` name for an interruption reason, sent to Dart
/// as the `reason` of `camera_interrupted` error events.
func interruptionLossReason(
    _ reason: AVCaptureSession.InterruptionReason?
) -> String {
    guard let reason else { return "unknown" }
    switch reason {
    case .videoDeviceInUseByAnotherClient, .audioDeviceInUseByAnotherClient:
        return "inUse"
    case .videoDeviceNotAvailableInBackground,
         .videoDeviceNotAvailableWithMultipleForegroundApps:
        return "notAvailableInBackground"
    case .videoDeviceNotAvailableDueToSystemPressure:
        return "systemPressure"
    default:
        return "unknown"
    }
}

/// The `DuetCameraLossReason` name for a capture session runtime error, sent
/// to Dart as the `reason` of `camera_runtime_error` events.
func runtimeErrorLossReason(_ error: AVError?) -> String {
    if error?.code == .deviceNotConnected {
        return "disconnected"
    }
    return "deviceError"
}

#endif
