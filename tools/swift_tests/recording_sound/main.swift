import AVFoundation
import Foundation

/// Checks that MediaFileWriter puts the microphone into every file that
/// shares it and reports the sound truthfully. Runs on the Mac and, built
/// for the simulator, inside an iOS simulator.

var failures = 0

func expect<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    guard actual != expected else {
        print("ok   \(name)")
        return
    }
    failures += 1
    print("FAIL \(name): expected \(expected), got \(actual)")
}

let sampleRate = 44_100
let framesPerAudioBuffer = 1_024
let width = 320
let height = 240
let seconds = 2.0
let start = CMTime(seconds: 1_000, preferredTimescale: 1_000_000_000)

func videoBuffer(at pts: CMTime) -> CMSampleBuffer {
    var pixels: CVPixelBuffer?
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &pixels)
    var format: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: nil, imageBuffer: pixels!, formatDescriptionOut: &format
    )
    var timing = CMSampleTimingInfo(
        duration: CMTime(value: 1, timescale: 30),
        presentationTimeStamp: pts,
        decodeTimeStamp: .invalid
    )
    var buffer: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(
        allocator: nil, imageBuffer: pixels!, formatDescription: format!,
        sampleTiming: &timing, sampleBufferOut: &buffer
    )
    return buffer!
}

func audioBuffer(at pts: CMTime, firstFrame: Int) -> CMSampleBuffer {
    var description = AudioStreamBasicDescription(
        mSampleRate: Float64(sampleRate),
        mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
        mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
        mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
    )
    var format: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(
        allocator: nil, asbd: &description, layoutSize: 0, layout: nil,
        magicCookieSize: 0, magicCookie: nil, extensions: nil,
        formatDescriptionOut: &format
    )
    let byteCount = framesPerAudioBuffer * 2
    var block: CMBlockBuffer?
    CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: byteCount,
        blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
        dataLength: byteCount, flags: kCMBlockBufferAssureMemoryNowFlag,
        blockBufferOut: &block
    )
    var tone = (0..<framesPerAudioBuffer).map { index -> Int16 in
        let phase = Double(firstFrame + index) * 440.0 * 2.0 * .pi / Double(sampleRate)
        return Int16(sin(phase) * 8_000)
    }
    CMBlockBufferReplaceDataBytes(
        with: &tone, blockBuffer: block!, offsetIntoDestination: 0, dataLength: byteCount
    )
    var buffer: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: block!, formatDescription: format!,
        sampleCount: framesPerAudioBuffer, presentationTimeStamp: pts,
        packetDescriptions: nil, sampleBufferOut: &buffer
    )
    return buffer!
}

struct Finished {
    let url: URL?
    let hasAudio: Bool
}

func finish(_ writer: MediaFileWriter) -> Finished {
    let done = DispatchSemaphore(value: 0)
    var result = Finished(url: nil, hasAudio: false)
    writer.finishWriting { url, hasAudio, _ in
        result = Finished(url: url, hasAudio: hasAudio)
        done.signal()
    }
    done.wait()
    return result
}

/// Feeds [seconds] of camera frames to every writer and, when
/// [microphone] is set, the same microphone buffers to every writer, the
/// way the dual session shares its one microphone between two files.
func record(_ writers: [MediaFileWriter], microphone: Bool, after offset: Double = 0) {
    let start = start + CMTime(seconds: offset, preferredTimescale: 1_000_000_000)
    let videoStep = 1.0 / 30.0
    let audioStep = Double(framesPerAudioBuffer) / Double(sampleRate)
    var nextVideo = 0.0
    var nextAudio = 0.0
    var audioFrames = 0
    while nextVideo < seconds || (microphone && nextAudio < seconds) {
        if !microphone || nextVideo <= nextAudio {
            let frame = videoBuffer(at: start + CMTime(seconds: nextVideo, preferredTimescale: 1_000_000_000))
            writers.forEach { $0.appendVideoBuffer(frame) }
            nextVideo += videoStep
            Thread.sleep(forTimeInterval: videoStep / 2)
            continue
        }
        let sound = audioBuffer(
            at: start + CMTime(seconds: nextAudio, preferredTimescale: 1_000_000_000),
            firstFrame: audioFrames
        )
        writers.forEach { $0.appendAudioBuffer(sound) }
        audioFrames += framesPerAudioBuffer
        nextAudio += audioStep
    }
}

func audioTracks(_ url: URL?) -> Int {
    guard let url = url else { return -1 }
    return AVURLAsset(url: url).tracks(withMediaType: .audio).count
}

func audioSeconds(_ url: URL?) -> Double {
    guard let url = url,
          let track = AVURLAsset(url: url).tracks(withMediaType: .audio).first
    else { return 0 }
    return track.timeRange.duration.seconds
}

let dir = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("duet_recording_sound_\(getpid())")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

func writer(_ name: String, includeAudio: Bool) throws -> MediaFileWriter {
    let writer = MediaFileWriter()
    try writer.startWriting(
        to: dir.appendingPathComponent("\(name).mp4"),
        width: width, height: height, includeAudio: includeAudio
    )
    return writer
}

let dual = MediaFileWriter.recordsAudio(audioEnabled: nil, timelapseSpeed: nil)
expect(dual, true, "sound is on unless the caller turns it off")
expect(MediaFileWriter.recordsAudio(audioEnabled: false, timelapseSpeed: nil), false, "audioEnabled false records no sound")
expect(MediaFileWriter.recordsAudio(audioEnabled: true, timelapseSpeed: 4), false, "timelapse records no sound")
expect(MediaFileWriter.recordsAudio(audioEnabled: true, timelapseSpeed: 1), true, "speed 1 is not a timelapse")

let back = try writer("back", includeAudio: dual)
let front = try writer("front", includeAudio: dual)
record([back, front], microphone: true)
let backFile = finish(back)
let frontFile = finish(front)
expect(backFile.hasAudio, true, "back file reports sound")
expect(frontFile.hasAudio, true, "front file reports sound")
expect(audioTracks(backFile.url), 1, "back file holds an audio track")
expect(audioTracks(frontFile.url), 1, "front file holds an audio track")
expect(abs(audioSeconds(frontFile.url) - seconds) < 0.3, true, "front sound lasts the whole take")

let quiet = try writer("quiet", includeAudio: true)
record([quiet], microphone: false)
let quietFile = finish(quiet)
expect(quietFile.hasAudio, false, "no microphone buffers reports no sound")

let muted = try writer("muted", includeAudio: false)
record([muted], microphone: true)
let mutedFile = finish(muted)
expect(mutedFile.hasAudio, false, "sound turned off reports no sound")
expect(audioTracks(mutedFile.url), 0, "sound turned off holds no audio track")

/// During an interruption the camera delivers nothing, so the writer gets no
/// buffer between the pause and the resume.
let interrupted = try writer("interrupted", includeAudio: true)
record([interrupted], microphone: true)
interrupted.pause()
interrupted.resume()
record([interrupted], microphone: true, after: 60)
let interruptedFile = finish(interrupted)
let interruptedSeconds = interruptedFile.url.map { AVURLAsset(url: $0).duration.seconds }
expect(
    abs((interruptedSeconds ?? 0) - 2 * seconds) < 0.3, true,
    "an interruption of a minute leaves no gap"
)

func startFails(to url: URL) -> Bool {
    do {
        try MediaFileWriter().startWriting(to: url, width: width, height: height)
        return false
    } catch {
        return true
    }
}

let missing = dir.appendingPathComponent("missing/clip.mp4")
expect(startFails(to: missing), true, "a folder that does not exist fails at the start")

let empty = try writer("empty", includeAudio: true)
let emptyFile = finish(empty)
expect(emptyFile.url, nil, "a recording without frames reports no file")
expect(
    FileManager.default.fileExists(atPath: dir.appendingPathComponent("empty.mp4").path),
    false, "a recording without frames leaves no file"
)

try? FileManager.default.removeItem(at: dir)
if failures > 0 {
    print("\(failures) failure(s)")
    exit(1)
}
print("all recording sound checks passed")
