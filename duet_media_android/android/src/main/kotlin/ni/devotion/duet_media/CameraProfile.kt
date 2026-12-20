package ni.devotion.duet_media

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata

/**
 * What one camera says about itself: which way it faces and how its sensor is
 * mounted.
 *
 * @param fallbackLens the direction assumed when the camera service does not
 *   answer, so a failed lookup never stops a capture
 */
internal class CameraProfile(
    private val context: Context,
    val cameraId: String,
    private val fallbackLens: ApiLensDirection = ApiLensDirection.BACK,
) {
    /** Asks the camera service. Throws when the camera is gone. */
    fun characteristics(): CameraCharacteristics {
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        return manager.getCameraCharacteristics(cameraId)
    }

    val lensDirection: ApiLensDirection
        get() = try {
            when (characteristics().get(CameraCharacteristics.LENS_FACING)) {
                CameraCharacteristics.LENS_FACING_FRONT -> ApiLensDirection.FRONT
                CameraCharacteristics.LENS_FACING_BACK -> ApiLensDirection.BACK
                else -> ApiLensDirection.EXTERNAL_
            }
        } catch (_: Exception) {
            fallbackLens
        }

    /** Whether the camera has an old driver, which Android translates for. */
    val isLegacy: Boolean
        get() = try {
            characteristics().get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL) ==
                CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY
        } catch (_: Exception) {
            false
        }

    /** Clockwise mounting angle of the sensor, in degrees. */
    val sensorOrientation: Int
        get() = try {
            characteristics().get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0
        } catch (_: Exception) {
            0
        }

    /**
     * Orientation for a photo or a recording that starts now, with the display
     * turned by [displayRotation] degrees.
     */
    fun captureOrientation(displayRotation: Int): Int = uprightRotation(
        sensor = sensorOrientation,
        display = displayRotation,
        front = lensDirection == ApiLensDirection.FRONT,
    )
}

/**
 * Clockwise rotation in degrees that turns a sensor frame upright on the
 * display. The front camera adds the display rotation, because its image is
 * mirrored; every other camera subtracts it. In portrait both give the same
 * result, so a wrong sign only shows in landscape.
 */
internal fun uprightRotation(sensor: Int, display: Int, front: Boolean): Int =
    if (front) (sensor + display) % 360 else (sensor - display + 360) % 360
