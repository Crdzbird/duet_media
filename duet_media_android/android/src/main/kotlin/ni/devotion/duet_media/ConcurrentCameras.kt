package ni.devotion.duet_media

import android.content.Context
import android.content.pm.ApplicationInfo
import android.hardware.camera2.CameraManager
import android.os.Build
import android.util.Log
import androidx.annotation.RequiresApi

/**
 * The sets of cameras this device can run at the same time.
 *
 * An emulator lists no pair, although its cameras do run together. To test dual
 * mode there, a debuggable app treats all cameras as one set after
 * `adb shell setprop log.tag.DuetForceDual DEBUG`.
 */
@RequiresApi(Build.VERSION_CODES.R)
internal fun concurrentCameras(context: Context): Set<Set<String>> {
    val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
    val reported = manager.concurrentCameraIds
    if (reported.any { it.size > 1 } || !isDualForced(context)) return reported
    return setOf(manager.cameraIdList.toSet())
}

private fun isDualForced(context: Context): Boolean {
    val debuggable = context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
    return debuggable && Log.isLoggable("DuetForceDual", Log.DEBUG)
}
