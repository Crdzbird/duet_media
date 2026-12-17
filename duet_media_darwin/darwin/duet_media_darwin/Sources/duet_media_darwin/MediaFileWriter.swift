import AVFoundation
import Foundation

/// Wraps `AVAssetWriter` to record H.264 video and AAC audio to a file.
///
/// All state and `AVAssetWriterInput.append` calls are confined to a single
/// serial `writerQueue`. Video and audio sample buffers arrive on separate
/// capture queues (and in dual mode two video queues feed two writers), so
/// without this confinement `sessionStarted`/`isPaused`/`append` would race.
final class MediaFileWriter {

    /// Serializes every state mutation and append. Public methods hop onto it.
    private let writerQueue = DispatchQueue(label: "com.duetMedia.mediaWriter")

    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?

    private var isWriting = false
    private var isPaused = false
    private var sessionStarted = false

    /// Latched on the first write failure (`startWriting()`/`append` returning
    /// false, or the writer flipping to `.failed`). Once set, every later
    /// buffer is dropped and `finishWriting` reports the failure instead of
    /// handing the caller a corrupt file.
    private var writeFailed = false
    /// The error behind the latched failure, captured when it happened.
    private var writeError: Error?
    /// Microphone buffers the audio input accepted, the proof behind the
    /// `hasAudio` that `finishWriting` reports.
    private var audioBuffersWritten = 0

    /// Offset accumulated during pauses.
    private var timeOffset = CMTime.zero

    // Timelapse: output pts run [timelapseSpeed]x faster, scaled
    // around the first (pause-adjusted) video pts. Set at startWriting;
    // writerQueue-confined like the rest of the timing state.
    private var timelapseSpeed: Double?
    private var timelapseBasePts: CMTime?
    /// The timestamp when the latest pause began.
    private var pauseStartTime: CMTime?
    /// Where the recorded picture and sound end, in the time of the camera.
    private var recordedUntil: CMTime?

    /// The file URL being written to.
    private(set) var outputURL: URL?

    /// Floor for caller-requested video bitrates; anything lower produces
    /// unusable output, so requests are coerced up to this.
    private static let minimumVideoBitrate: Int64 = 100_000

    /// Starts a new recording session writing to `url`. Synchronous so the
    /// caller's `try` reflects setup failure.
    ///
    /// [bitrate] is the requested average video bitrate in bits/second
    /// (coerced to at least 100 kbit/s); nil keeps the encoder default.
    ///
    /// [rotationDegrees] is the clockwise rotation players must apply so the
    /// video displays upright; it is written as the video track's transform
    /// (the buffers themselves stay sensor-oriented). Sessions compute it
    /// from the sensor-to-display delta at recording start.
    ///
    /// When [includeAudio] is false no audio track is created and any audio
    /// buffers handed to `appendAudioBuffer` are dropped. Sessions decide it
    /// with `recordsAudio(audioEnabled:timelapseSpeed:)`; in dual mode both
    /// writers get the track and the one microphone feeds both.
    func startWriting(
        to url: URL,
        width: Int,
        height: Int,
        bitrate: Int64? = nil,
        rotationDegrees: Int = 0,
        includeAudio: Bool = true,
        videoCodec: String? = nil,
        timelapseSpeed: Double? = nil,
        frameRate: Int? = nil
    ) throws {
        try writerQueue.sync {
            self.timelapseSpeed =
                (timelapseSpeed ?? 0) > 1.0 ? timelapseSpeed : nil
            self.timelapseBasePts = nil
            try startWritingLocked(
                to: url,
                width: width,
                height: height,
                bitrate: bitrate,
                rotationDegrees: rotationDegrees,
                includeAudio: includeAudio,
                videoCodec: videoCodec,
                frameRate: frameRate
            )
        }
    }

    /// Whether a recording's files carry the microphone: always, unless the
    /// caller turned sound off ([audioEnabled] false) or records a
    /// timelapse (speed above 1), whose sped-up sound would be noise.
    static func recordsAudio(audioEnabled: Bool?, timelapseSpeed: Double?) -> Bool {
        (audioEnabled ?? true) && (timelapseSpeed ?? 0) <= 1.0
    }

    /// Appends a video sample buffer, adjusting for any pause offset.
    func appendVideoBuffer(_ sampleBuffer: CMSampleBuffer) {
        writerQueue.async { [weak self] in
            self?.appendVideoLocked(sampleBuffer)
        }
    }

    /// Appends an audio sample buffer, adjusting for any pause offset.
    func appendAudioBuffer(_ sampleBuffer: CMSampleBuffer) {
        writerQueue.async { [weak self] in
            self?.appendAudioLocked(sampleBuffer)
        }
    }

    /// Pauses recording. Buffers received while paused are discarded. The
    /// pause begins after the last recorded frame, so [resume] closes the gap
    /// also when the camera delivered nothing during it.
    func pause() {
        writerQueue.async { [weak self] in
            guard let self = self, self.isWriting, !self.isPaused else { return }
            self.isPaused = true
            self.pauseStartTime = self.recordedUntil
        }
    }

    /// Resumes recording. The paused duration is folded into `timeOffset` on
    /// the first buffer received after resume.
    func resume() {
        writerQueue.async { [weak self] in
            guard let self = self, self.isWriting, self.isPaused else { return }
            self.isPaused = false
        }
    }

    /// Finishes writing and invokes the completion with the output URL and
    /// whether the file holds sound (at least one microphone buffer went
    /// into its audio track), or nil plus the underlying error when the
    /// writer failed: a latched
    /// append failure, a writer that never started, or a finish that ends in
    /// any status other than `.completed`. The partial file is removed on
    /// failure so callers never receive (or leak) a corrupt recording.
    ///
    /// `self` is captured strongly on purpose: callers typically drop their
    /// reference to the writer immediately after calling this, and a weak
    /// capture would let the writer deallocate before this block runs,
    /// silently losing the recording. The strong self, writerQueue and block cycle
    /// is temporary - it resolves the moment the block returns.
    func finishWriting(completion: @escaping (URL?, Bool, Error?) -> Void) {
        writerQueue.async {
            guard self.isWriting, let writer = self.assetWriter else {
                completion(nil, false, nil)
                return
            }
            self.isWriting = false
            let url = self.outputURL
            let hasAudio = self.audioInput != nil && self.audioBuffersWritten > 0
            // A latched write failure - or a writer that never reached
            // `.writing` (failed, or no buffer ever arrived) - cannot produce
            // a playable file: cancel, drop the partial file, and report.
            if self.writeFailed || !self.sessionStarted || writer.status != .writing {
                let error = self.writeError ?? writer.error
                writer.cancelWriting()
                if let url = url {
                    try? FileManager.default.removeItem(at: url)
                }
                completion(nil, false, error)
                return
            }
            self.videoInput?.markAsFinished()
            self.audioInput?.markAsFinished()
            writer.finishWriting {
                if writer.status == .completed {
                    completion(url, hasAudio, nil)
                } else {
                    if let url = url {
                        try? FileManager.default.removeItem(at: url)
                    }
                    completion(nil, false, writer.error)
                }
            }
        }
    }

    /// Cancels writing and removes the partial file. Synchronous so the file
    /// is gone before teardown continues.
    func cancelWriting() {
        writerQueue.sync {
            isWriting = false
            assetWriter?.cancelWriting()
            if let url = outputURL {
                try? FileManager.default.removeItem(at: url)
            }
            cleanupLocked()
        }
    }

    // MARK: - Private (all run on writerQueue)

    private func startWritingLocked(
        to url: URL, width: Int, height: Int, bitrate: Int64?,
        rotationDegrees: Int, includeAudio: Bool, videoCodec: String?,
        frameRate: Int?
    ) throws {
        outputURL = url
        timeOffset = .zero
        pauseStartTime = nil
        recordedUntil = nil
        sessionStarted = false
        writeFailed = false
        writeError = nil
        audioBuffersWritten = 0

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)

        // HEVC roughly halves the file size at equal quality; H.264
        // stays the universally-playable default.
        let codec: AVVideoCodecType =
            videoCodec == "hevc" ? .hevc : .h264
        var videoSettings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            // A camera without the requested shape loses its edges. By default
            // the picture would be stretched.
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
        ]
        // Compression properties: the bitrate cap and, when the session
        // runs above the default cadence, the expected source frame
        // rate - the encoder sizes its rate control and keyframe spacing
        // from it, and without it a 60 fps feed is rate-controlled as if it
        // were 30.
        var compression: [String: Any] = [:]
        if let bitrate = bitrate {
            compression[AVVideoAverageBitRateKey] =
                max(bitrate, Self.minimumVideoBitrate)
        }
        if let frameRate = frameRate, frameRate > 0 {
            compression[AVVideoExpectedSourceFrameRateKey] = frameRate
        }
        if !compression.isEmpty {
            videoSettings[AVVideoCompressionPropertiesKey] = compression
        }
        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vInput.expectsMediaDataInRealTime = true
        if rotationDegrees != 0 {
            // Display matrix rotation: players rotate at playback time, so
            // the encoder still sees the sensor-oriented buffers untouched.
            vInput.transform = CGAffineTransform(
                rotationAngle: CGFloat(rotationDegrees) * .pi / 180
            )
        }

        if writer.canAdd(vInput) { writer.add(vInput) }

        // Audio is optional: with no audio input, appendAudioLocked's
        // `audioInput` guard silently drops any buffers that still arrive.
        if includeAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 128000,
            ]
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            aInput.expectsMediaDataInRealTime = true
            if writer.canAdd(aInput) { writer.add(aInput) }
            audioInput = aInput
        } else {
            audioInput = nil
        }

        // Opens the file and the encoders now. Doing it on the first frame held
        // that frame up, and a failure only showed when the recording stopped.
        guard writer.startWriting() else {
            try? FileManager.default.removeItem(at: url)
            throw writer.error ?? CocoaError(.fileWriteUnknown)
        }

        assetWriter = writer
        videoInput = vInput
        isWriting = true
        isPaused = false
    }

    private func appendVideoLocked(_ sampleBuffer: CMSampleBuffer) {
        guard isWriting, !writeFailed else { return }
        if isPaused {
            // Record when the pause began so resume can offset the PTS gap.
            markPauseTimestamp(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
            return
        }
        guard let writer = assetWriter, let input = videoInput else { return }

        if !sessionStarted {
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            writer.startSession(atSourceTime: pts)
            sessionStarted = true
        }

        guard let adjusted = adjustedBuffer(sampleBuffer) else { return }

        if input.isReadyForMoreMediaData {
            if !input.append(adjusted) || writer.status == .failed {
                latchWriteFailureLocked(writer.error)
            }
            noteRecorded(sampleBuffer)
        }
    }

    private func appendAudioLocked(_ sampleBuffer: CMSampleBuffer) {
        guard isWriting, !writeFailed, !isPaused, sessionStarted else { return }
        guard let writer = assetWriter, let input = audioInput else { return }
        guard let adjusted = adjustedBuffer(sampleBuffer) else { return }

        guard input.isReadyForMoreMediaData else { return }
        guard input.append(adjusted), writer.status != .failed else {
            latchWriteFailureLocked(writer.error)
            return
        }
        audioBuffersWritten += 1
        noteRecorded(sampleBuffer)
    }

    private func noteRecorded(_ sampleBuffer: CMSampleBuffer) {
        let duration = CMSampleBufferGetDuration(sampleBuffer)
        let end = CMTimeAdd(
            CMSampleBufferGetPresentationTimeStamp(sampleBuffer),
            duration.isNumeric && duration > .zero
                ? duration : CMTime(value: 1, timescale: 30)
        )
        recordedUntil = recordedUntil.map { max($0, end) } ?? end
    }

    /// Must run on `writerQueue`. Latches the first write failure: later
    /// buffers are dropped and `finishWriting` reports the failure instead of
    /// completing with a URL to a corrupt file.
    private func latchWriteFailureLocked(_ error: Error?) {
        guard !writeFailed else { return }
        writeFailed = true
        writeError = error
    }

    private func markPauseTimestamp(_ time: CMTime) {
        if isPaused, pauseStartTime == nil {
            pauseStartTime = time
        }
    }

    /// Folds the paused duration into `timeOffset` on the first buffer after
    /// a resume.
    private func adjustOffsetIfNeeded(for sampleBuffer: CMSampleBuffer) {
        if let start = pauseStartTime {
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let pauseDuration = CMTimeSubtract(pts, start)
            timeOffset = CMTimeAdd(timeOffset, pauseDuration)
            pauseStartTime = nil
        }
    }

    private func adjustedBuffer(_ sampleBuffer: CMSampleBuffer) -> CMSampleBuffer? {
        adjustOffsetIfNeeded(for: sampleBuffer)

        if timeOffset == .zero && timelapseSpeed == nil {
            return sampleBuffer
        }

        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        var timingInfo = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: count, arrayToFill: &timingInfo, entriesNeededOut: nil)

        for i in 0..<count {
            var pts = CMTimeSubtract(
                timingInfo[i].presentationTimeStamp, timeOffset
            )
            // Timelapse: compress around the first adjusted pts -
            // pts' = base + (pts - base) / speed.
            if let speed = timelapseSpeed {
                let base = timelapseBasePts ?? pts
                if timelapseBasePts == nil { timelapseBasePts = pts }
                pts = CMTimeAdd(
                    base,
                    CMTimeMultiplyByFloat64(
                        CMTimeSubtract(pts, base), multiplier: 1.0 / speed
                    )
                )
            }
            timingInfo[i].presentationTimeStamp = pts
            // Surface-captured H.264/HEVC from the camera has no B-frames;
            // keeping dts = pts preserves validity under scaling.
            timingInfo[i].decodeTimeStamp = pts
        }

        var adjustedBuffer: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: count,
            sampleTimingArray: &timingInfo,
            sampleBufferOut: &adjustedBuffer
        )
        return adjustedBuffer
    }

    private func cleanupLocked() {
        assetWriter = nil
        videoInput = nil
        audioInput = nil
        outputURL = nil
        sessionStarted = false
        timeOffset = .zero
        pauseStartTime = nil
        recordedUntil = nil
        timelapseSpeed = nil
        timelapseBasePts = nil
        writeFailed = false
        writeError = nil
        audioBuffersWritten = 0
    }
}
