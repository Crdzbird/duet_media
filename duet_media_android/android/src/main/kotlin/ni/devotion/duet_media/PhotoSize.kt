package ni.devotion.duet_media

import android.graphics.ImageFormat
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraMetadata
import android.util.Size

/**
 * The photo size a single session can offer next to a preview of [preview].
 *
 * The photo output is part of every session, also while recording and
 * analyzing. Only cameras of the levels FULL and 3 promise that combination at
 * full size, so others get the largest photo of at most twice the preview.
 */
internal fun photoSizeFor(camera: CameraProfile, preview: Size): Size = try {
    val characteristics = camera.characteristics()
    val sizes = characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        ?.getOutputSizes(ImageFormat.JPEG)
        ?.toList()
        .orEmpty()
    val limit = when (characteristics.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)) {
        CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_FULL,
        CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_3 -> Long.MAX_VALUE
        else -> LIMITED_AREA_FACTOR * preview.area
    }
    sizes.filter { it.area <= limit }.maxByOrNull { it.area }
        ?: sizes.minByOrNull { it.area }
        ?: preview
} catch (_: Exception) {
    preview
}

internal val Size.area: Long get() = width.toLong() * height

private const val LIMITED_AREA_FACTOR = 2L
