package ni.devotion.duet_media

import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraDevice

/**
 * Typed cause of a lost or refused camera, sent to Dart as the `reason`
 * of an error event. The values are the names of the Dart
 * `DuetCameraLossReason` enum.
 */
internal object CameraLossReason {
    const val DISCONNECTED = "disconnected"
    const val IN_USE = "inUse"
    const val MAX_CAMERAS_IN_USE = "maxCamerasInUse"
    const val DISABLED = "disabled"
    const val DEVICE_ERROR = "deviceError"
    const val SERVICE_ERROR = "serviceError"
    const val PERMISSION_DENIED = "permissionDenied"
    const val UNKNOWN = "unknown"

    /**
     * Reasons where another client holds the camera, so the camera service
     * reports it available again once that client closes it.
     */
    private val contention = setOf(DISCONNECTED, IN_USE, MAX_CAMERAS_IN_USE)

    /** True when [reason] means another client took or holds the camera. */
    fun isContention(reason: String?): Boolean = reason in contention

    /** Maps the code of [CameraDevice.StateCallback.onError]. */
    fun fromStateError(error: Int): String = when (error) {
        CameraDevice.StateCallback.ERROR_CAMERA_IN_USE -> IN_USE
        CameraDevice.StateCallback.ERROR_MAX_CAMERAS_IN_USE -> MAX_CAMERAS_IN_USE
        CameraDevice.StateCallback.ERROR_CAMERA_DISABLED -> DISABLED
        CameraDevice.StateCallback.ERROR_CAMERA_DEVICE -> DEVICE_ERROR
        CameraDevice.StateCallback.ERROR_CAMERA_SERVICE -> SERVICE_ERROR
        else -> UNKNOWN
    }

    /** Maps [CameraAccessException.getReason]. */
    fun fromAccessReason(reason: Int): String = when (reason) {
        CameraAccessException.CAMERA_IN_USE -> IN_USE
        CameraAccessException.MAX_CAMERAS_IN_USE -> MAX_CAMERAS_IN_USE
        CameraAccessException.CAMERA_DISABLED -> DISABLED
        CameraAccessException.CAMERA_DISCONNECTED -> DISCONNECTED
        CameraAccessException.CAMERA_ERROR -> DEVICE_ERROR
        else -> UNKNOWN
    }

    /**
     * The reason for an exception thrown by `CameraManager.openCamera`, or
     * null when the exception is not the camera service refusing the open
     * (a bad id, for example), which callers keep treating as before.
     */
    fun fromOpenFailure(error: Throwable): String? = when (error) {
        is CameraAccessException -> fromAccessReason(error.reason)
        is SecurityException -> PERMISSION_DENIED
        else -> null
    }

    /**
     * The error code reported with [reason]: the codes Dart already knows,
     * so consumers matching on `camera_disconnected` and `camera_error`
     * keep working.
     */
    fun errorCode(reason: String): String =
        if (reason == DISCONNECTED) "camera_disconnected" else "camera_error"

    /** Human-readable text for [reason], used in error messages. */
    fun describe(reason: String): String = when (reason) {
        DISCONNECTED -> "disconnected (taken by a higher-priority client or removed)"
        IN_USE -> "in use by another client"
        MAX_CAMERAS_IN_USE -> "too many cameras open"
        DISABLED -> "disabled by policy (app not visible, device policy or sensor privacy)"
        DEVICE_ERROR -> "fatal device error"
        SERVICE_ERROR -> "camera service error"
        PERMISSION_DENIED -> "camera permission denied"
        else -> "unknown error"
    }
}
