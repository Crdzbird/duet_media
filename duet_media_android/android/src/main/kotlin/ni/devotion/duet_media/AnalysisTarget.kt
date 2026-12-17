package ni.devotion.duet_media

import android.hardware.camera2.CaptureRequest
import android.view.Surface

/**
 * Keeps the analysis [surface] in a repeating request only while somebody
 * reads its frames. The surface stays part of the capture session, so turning
 * it on and off costs one request and no new session.
 *
 * @param required true when the request has no other target; it then always
 *   keeps the surface, because a request without a target is not valid
 */
internal class AnalysisTarget(
    private val builder: CaptureRequest.Builder,
    private val surface: Surface?,
    private val required: Boolean = false,
) {
    private var targeted = false

    /** Applies [wanted]. True when the request changed and must be sent again. */
    fun update(wanted: Boolean): Boolean {
        val target = surface ?: return false
        val next = wanted || required
        if (next == targeted) return false
        targeted = next
        if (next) builder.addTarget(target) else builder.removeTarget(target)
        return true
    }
}
