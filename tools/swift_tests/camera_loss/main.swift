import AVFoundation

var failures = 0

func expect(_ actual: String, _ expected: String, _ name: String) {
    guard actual != expected else {
        print("ok   \(name)")
        return
    }
    failures += 1
    print("FAIL \(name): expected \(expected), got \(actual)")
}

expect(interruptionLossReason(.videoDeviceInUseByAnotherClient), "inUse", "another app holds the camera")
expect(interruptionLossReason(.audioDeviceInUseByAnotherClient), "inUse", "another app holds the microphone")
expect(interruptionLossReason(.videoDeviceNotAvailableInBackground), "notAvailableInBackground", "background")
expect(
    interruptionLossReason(.videoDeviceNotAvailableWithMultipleForegroundApps),
    "notAvailableInBackground",
    "split view"
)
expect(interruptionLossReason(.videoDeviceNotAvailableDueToSystemPressure), "systemPressure", "system pressure")
expect(interruptionLossReason(nil), "unknown", "no reason in the notification")

expect(runtimeErrorLossReason(AVError(.deviceNotConnected)), "disconnected", "camera unplugged")
expect(runtimeErrorLossReason(AVError(.unknown)), "deviceError", "other runtime errors")
expect(runtimeErrorLossReason(nil), "deviceError", "runtime error without an AVError")

if failures > 0 {
    print("\(failures) failure(s)")
    exit(1)
}
print("all camera loss reason checks passed")
