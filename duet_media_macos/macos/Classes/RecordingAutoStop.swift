import Foundation

/// Decides when a recording stops by itself, for every camera session.
///
/// Two kinds of recording use it: a manual one with a maximum duration, and
/// one started by a detection, which every new detection extends up to a hard
/// cap. A pause freezes the remaining time, so the limits measure recorded
/// time.
///
/// Every path that ends a recording, or a start that failed, must call
/// `reset`. Otherwise a stale timer can stop the next recording.
///
/// Not thread safe: use it only on the queue that owns the session.
final class RecordingAutoStop {

    private let now: () -> Int64
    private let arm: (Int64) -> Void
    private let disarm: () -> Void

    /// Whether the current recording was started by a detection.
    private(set) var isDetectionRecording = false

    private var detectionStartMs: Int64 = 0
    private var capMs: Int64?
    private var stopAtMs: Int64?
    private var pausedAtMs: Int64?
    private var heldMs: Int64?

    /// - Parameters:
    ///   - now: a monotonic clock in milliseconds.
    ///   - arm: schedules the stop after a delay in milliseconds.
    ///   - disarm: cancels a scheduled stop, and does nothing without one.
    init(
        now: @escaping () -> Int64,
        arm: @escaping (Int64) -> Void,
        disarm: @escaping () -> Void
    ) {
        self.now = now
        self.arm = arm
        self.disarm = disarm
    }

    /// Runs `onStop` on `queue` when the time is up.
    convenience init(queue: DispatchQueue, onStop: @escaping () -> Void) {
        var pending: DispatchWorkItem?
        self.init(
            now: { Int64(DispatchTime.now().uptimeNanoseconds / 1_000_000) },
            arm: { delayMs in
                let item = DispatchWorkItem(block: onStop)
                pending = item
                queue.asyncAfter(
                    deadline: .now() + .milliseconds(Int(delayMs)), execute: item
                )
            },
            disarm: {
                pending?.cancel()
                pending = nil
            }
        )
    }

    /// Marks the recording that just started as started by a detection, never
    /// to last longer than `capMs`.
    func beginDetectionRecording(capMs: Int64?) {
        isDetectionRecording = true
        detectionStartMs = now()
        self.capMs = capMs
    }

    /// Stops after `delayMs`, or never when it is nil. Replaces any timer.
    func schedule(afterMs delayMs: Int64?) {
        disarm()
        stopAtMs = nil
        guard pausedAtMs == nil else {
            heldMs = delayMs
            return
        }
        guard let delayMs else { return }
        stopAtMs = now() + delayMs
        arm(delayMs)
    }

    /// Moves the stop of a detection recording to `windowMs` from now, but
    /// never past the cap. Nil means no window, so only the cap applies.
    func extendDetectionRecording(windowMs: Int64?) {
        let at = pausedAtMs ?? now()
        let capLeftMs = capMs.map { detectionStartMs + $0 - at }
        let delayMs = [windowMs, capLeftMs].compactMap { $0 }.min()
        schedule(afterMs: delayMs.map { max(0, $0) })
    }

    /// Freezes the remaining time until `resume`.
    func pause() {
        guard pausedAtMs == nil else { return }
        let at = now()
        heldMs = stopAtMs.map { max(0, $0 - at) }
        disarm()
        stopAtMs = nil
        pausedAtMs = at
    }

    /// Continues with the time that was left at `pause`.
    func resume() {
        guard let since = pausedAtMs else { return }
        pausedAtMs = nil
        detectionStartMs += now() - since
        let left = heldMs
        heldMs = nil
        schedule(afterMs: left)
    }

    /// Forgets the recording: cancels the timer and clears every mark.
    func reset() {
        disarm()
        isDetectionRecording = false
        capMs = nil
        stopAtMs = nil
        pausedAtMs = nil
        heldMs = nil
    }
}
