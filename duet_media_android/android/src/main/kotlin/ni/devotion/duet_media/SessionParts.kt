package ni.devotion.duet_media

import android.content.Context
import java.io.File

/** Whether an analysis or a stream for [target] means this camera. */
internal fun CameraUnit.matches(target: ApiDetectionCamera?): Boolean = when (target) {
    null, ApiDetectionCamera.BOTH -> true
    ApiDetectionCamera.BACK -> profile.lensDirection == ApiLensDirection.BACK
    ApiDetectionCamera.FRONT -> profile.lensDirection == ApiLensDirection.FRONT
}

/**
 * The recording a detection starts. It has sound when the session [hasSound] and
 * the app may use the microphone: a detection cannot ask for the permission, and
 * a recording without sound is better than none.
 */
internal fun detectionRecording(
    context: Context,
    actions: ApiDetectionActionConfig,
    hasSound: Boolean,
): RecordingRequest = RecordingRequest(
    folder = actions.videoOutputDirectory,
    bitrate = actions.videoBitrate,
    audioEnabled = hasSound && context.canRecordSound(),
)

/** What [unit] records for [request] with the display as it is turned now. */
internal fun videoSpec(
    unit: CameraUnit,
    request: RecordingRequest,
    file: File,
    defaultBitrate: Int,
    displayRotation: Int,
) = VideoSpec(
    file = file,
    size = unit.resolution,
    bitrate = videoBitrate(request.bitrate, defaultBitrate),
    fps = unit.recordingFps,
    orientation = unit.profile.captureOrientation(displayRotation),
    recordAudio = request.hasSound,
    codec = request.codec,
    timelapseSpeed = request.speed,
)

/** The experimental engine, which writes the file without `MediaRecorder`. */
internal fun codecRecorder(spec: VideoSpec) = MediaCodecRecorder(
    outputPath = spec.file.absolutePath,
    width = spec.size.width,
    height = spec.size.height,
    bitrate = spec.bitrate,
    videoCodec = spec.codec,
    orientationHintDegrees = spec.orientation,
    timelapseSpeed = spec.timelapseSpeed,
    frameRate = spec.fps.toInt(),
    recordAudio = spec.recordAudio,
)
