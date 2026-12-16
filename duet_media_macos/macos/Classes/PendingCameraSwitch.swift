import Foundation

/// The reply of a camera switch that waits for the first frame of the new
/// camera.
///
/// It is set on the session queue and taken on the video queue, so a lock
/// guards it. Each switch has its own number: a timeout can only take the
/// reply of the switch it was started for, never that of a later one.
final class PendingCameraSwitch {

    typealias Completion = (Result<Void, Error>) -> Void

    private let lock = NSLock()
    private var completion: Completion?
    private var number = 0

    /// Stores the reply of a new switch. Returns its number, and the reply of
    /// an older switch that never finished, which the caller must fail.
    func begin(_ completion: @escaping Completion) -> (number: Int, superseded: Completion?) {
        lock.lock()
        defer { lock.unlock() }
        let superseded = self.completion
        self.completion = completion
        number += 1
        return (number, superseded)
    }

    /// Takes the waiting reply, so that only one caller can send it. With a
    /// number, takes it only when that switch is still the current one.
    func take(number expected: Int? = nil) -> Completion? {
        lock.lock()
        defer { lock.unlock() }
        if let expected, expected != number { return nil }
        let waiting = completion
        completion = nil
        return waiting
    }
}
