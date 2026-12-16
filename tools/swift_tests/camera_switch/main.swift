import Foundation

/// Checks that a switch reply is sent once, and that the timeout of an old
/// switch can never fail a newer one.

var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    guard actual != expected else {
        print("ok   \(name)")
        return
    }
    failures += 1
    print("FAIL \(name): expected \(expected), got \(actual)")
}

var log: [String] = []

func reply(_ name: String) -> PendingCameraSwitch.Completion {
    { result in
        if case .success = result {
            log.append("\(name) succeeded")
            return
        }
        log.append("\(name) failed")
    }
}

struct Timeout: Error {}

let pending = PendingCameraSwitch()
let first = pending.begin(reply("first"))
expect(first.superseded == nil, true, "the first switch replaces nothing")
pending.take()?(.success(()))
pending.take()?(.success(()))
expect(log, ["first succeeded"], "a reply is sent once")

let second = pending.begin(reply("second"))
pending.take(number: first.number)?(.failure(Timeout()))
expect(log, ["first succeeded"], "an old timeout leaves the new switch alone")
pending.take(number: second.number)?(.failure(Timeout()))
expect(log.last, "second failed", "the timeout of the current switch fails it")

log = []
_ = pending.begin(reply("third"))
let fourth = pending.begin(reply("fourth"))
fourth.superseded?(.failure(Timeout()))
pending.take()?(.success(()))
expect(log, ["third failed", "fourth succeeded"], "a replaced switch is answered")

guard failures == 0 else {
    print("\(failures) camera switch checks failed")
    exit(1)
}
print("all camera switch checks passed")
