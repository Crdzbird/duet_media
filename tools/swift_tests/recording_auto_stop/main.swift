import Foundation

/// Checks RecordingAutoStop with a fake clock, as RecordingAutoStopTest.kt
/// does for Android, plus one run on a real queue.

var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    guard actual != expected else {
        print("ok   \(name)")
        return
    }
    failures += 1
    print("FAIL \(name): expected \(expected), got \(actual)")
}

var clock: Int64 = 1_000
var armed: Int64?

func fresh() -> RecordingAutoStop {
    clock = 1_000
    armed = nil
    return RecordingAutoStop(
        now: { clock }, arm: { armed = $0 }, disarm: { armed = nil }
    )
}

var autoStop = fresh()
autoStop.schedule(afterMs: 5_000)
expect(armed, 5_000, "a manual limit is armed as given")
autoStop.schedule(afterMs: nil)
expect(armed, nil, "no limit arms nothing and cancels an older timer")

autoStop = fresh()
autoStop.beginDetectionRecording(capMs: 5_000)
autoStop.extendDetectionRecording(windowMs: 3_000)
expect(armed, 3_000, "a detection arms its window")
clock += 2_500
autoStop.extendDetectionRecording(windowMs: 3_000)
expect(armed, 2_500, "a later detection never passes the cap")
clock += 9_000
autoStop.extendDetectionRecording(windowMs: 3_000)
expect(armed, 0, "a detection after the cap stops at once")

autoStop = fresh()
autoStop.schedule(afterMs: 5_000)
clock += 2_000
autoStop.pause()
expect(armed, nil, "a pause cancels the timer")
clock += 60_000
autoStop.resume()
expect(armed, 3_000, "a resume continues with the time that was left")

autoStop = fresh()
autoStop.beginDetectionRecording(capMs: 5_000)
autoStop.extendDetectionRecording(windowMs: nil)
clock += 1_000
autoStop.pause()
clock += 60_000
autoStop.extendDetectionRecording(windowMs: 3_000)
expect(armed, nil, "a detection during a pause arms nothing")
autoStop.resume()
autoStop.extendDetectionRecording(windowMs: 10_000)
expect(armed, 4_000, "the cap does not count paused time")

autoStop.reset()
expect(autoStop.isDetectionRecording, false, "reset clears the detection mark")
expect(armed, nil, "reset cancels the timer")
autoStop.schedule(afterMs: 2_000)
expect(armed, 2_000, "reset during a pause does not hold back the next one")

let queue = DispatchQueue(label: "recording-auto-stop-test")
let fired = DispatchSemaphore(value: 0)
var stops = 0
let live = RecordingAutoStop(queue: queue) {
    stops += 1
    fired.signal()
}
queue.sync {
    live.schedule(afterMs: 20)
    live.schedule(afterMs: 60)
}
expect(fired.wait(timeout: .now() + 2), .success, "the timer runs on the queue")
Thread.sleep(forTimeInterval: 0.1)
expect(queue.sync { stops }, 1, "a replaced timer does not fire")

guard failures == 0 else {
    print("\(failures) auto stop checks failed")
    exit(1)
}
print("all auto stop checks passed")
