package ni.devotion.duet_media

import android.view.Surface

/**
 * Records [main] and [inset] into the one video that [spec] describes.
 *
 * @param reportAs the camera id the finished file is announced with
 */
internal fun compositeRecording(
    main: CameraUnit,
    inset: CameraUnit,
    layout: ApiCompositeConfig,
    spec: VideoSpec,
    displayRotation: Int,
    reportAs: String,
): ActiveRecording {
    val (mainTile, insetTile) = tiles(main, inset, layout, spec, displayRotation)
    val pipeline = CompositeRecordingPipeline(
        outputPath = spec.file.absolutePath,
        canvasWidth = main.resolution.width,
        canvasHeight = main.resolution.height,
        mainCameraWidth = main.resolution.width,
        mainCameraHeight = main.resolution.height,
        insetCameraWidth = inset.resolution.width,
        insetCameraHeight = inset.resolution.height,
        bitrate = spec.bitrate,
        videoCodec = spec.codec,
        orientationHintDegrees = spec.orientation,
        timelapseSpeed = spec.timelapseSpeed,
        mainTile = mainTile,
        insetTile = insetTile,
        frameRate = spec.fps.toInt(),
        recordAudio = spec.recordAudio,
    )
    return ActiveRecording(
        takes = listOf(ActiveRecording.Take(CompositeEngine(pipeline), spec.file, reportAs)),
        surfaces = mapOf(
            main.cameraId to pipeline.primarySurface,
            inset.cameraId to pipeline.secondarySurface,
        ),
    )
}

private fun tiles(
    main: CameraUnit,
    inset: CameraUnit,
    layout: ApiCompositeConfig,
    spec: VideoSpec,
    displayRotation: Int,
): Pair<CompositeTile, CompositeTile> {
    val place = CompositeLayout(main.recordedSize(), spec.orientation, displayRotation)
    val mainPicture = main.uprightSize()
    val insetPicture = inset.uprightSize()
    if (layout.layout == "sideBySide") {
        return place.half(mainPicture, isFirst = true) to place.half(insetPicture, isFirst = false)
    }
    val fraction = (layout.pipFraction ?: DEFAULT_PIP_FRACTION).toFloat()
        .coerceIn(MIN_PIP_FRACTION, MAX_PIP_FRACTION)
    val corner = layout.pipPosition ?: "bottomRight"
    return place.full(mainPicture) to place.inset(insetPicture, corner, fraction)
}

private fun CameraUnit.recordedSize() = PixelSize(resolution.width, resolution.height)

/** The size of the picture on a phone in its natural orientation. */
private fun CameraUnit.uprightSize() = recordedSize().turned(profile.sensorOrientation)

/** The pipeline encodes from its creation, so there is nothing left to start. */
private class CompositeEngine(
    private val pipeline: CompositeRecordingPipeline,
) : RecordingEngine {
    override val surface: Surface get() = pipeline.primarySurface
    override val failure: String? get() = pipeline.failure
    override fun start() = Unit
    override fun pause() = pipeline.pause()
    override fun resume() = pipeline.resume()
    override fun stopAndRelease(): Boolean = pipeline.stopAndRelease()
    override fun abandonAndRelease() = pipeline.abandonAndRelease()
}

private const val DEFAULT_PIP_FRACTION = 0.3
private const val MIN_PIP_FRACTION = 0.15f
private const val MAX_PIP_FRACTION = 0.5f
