package ni.devotion.duet_media

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.plugin.common.PluginRegistry.RequestPermissionsResultListener

/**
 * Asks the user for the camera and the microphone when they are first needed.
 *
 * The question for the camera includes the microphone, so there is one dialog and
 * not two. Nothing is asked when the permission is there already, so an app can
 * also ask by itself, at a moment of its choice. A permission that the app
 * removed from its manifest is never asked for.
 *
 * Confined to the main thread.
 */
internal class PermissionPrompt : RequestPermissionsResultListener {

    /** The activity that can show the question, or null in the background. */
    var activity: Activity? = null

    private class Waiting(val permission: String, val onAnswer: (Boolean) -> Unit)

    private val waiting = mutableListOf<Waiting>()

    /**
     * Calls [onAnswer] with whether the camera may be used. The question is also
     * about the microphone [withMicrophone].
     */
    fun ensureCamera(
        context: Context,
        withMicrophone: Boolean,
        onAnswer: (Boolean) -> Unit,
    ) = ensure(context, CAMERA, if (withMicrophone) BOTH else listOf(CAMERA), onAnswer)

    /** Calls [onAnswer] with whether the microphone may be used. */
    fun ensureMicrophone(context: Context, onAnswer: (Boolean) -> Unit) =
        ensure(context, MICROPHONE, listOf(MICROPHONE), onAnswer)

    private fun ensure(
        context: Context,
        permission: String,
        question: List<String>,
        onAnswer: (Boolean) -> Unit,
    ) {
        val asker = activity
        val open = question.filter { it in context.declared() && !context.allows(it) }
        if (asker == null || permission !in open) {
            onAnswer(context.allows(permission))
            return
        }
        waiting.add(Waiting(permission, onAnswer))
        if (waiting.size == 1) asker.requestPermissions(open.toTypedArray(), REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE) return false
        activity?.let(::answer)
        return true
    }

    /** Answers everybody who waits, because no activity is left to ask. */
    fun giveUp(context: Context) {
        activity = null
        answer(context)
    }

    private fun answer(context: Context) {
        val answered = waiting.toList()
        waiting.clear()
        answered.forEach { it.onAnswer(context.allows(it.permission)) }
    }

    private fun Context.declared(): Set<String> = packageManager
        .getPackageInfo(packageName, PackageManager.GET_PERMISSIONS)
        .requestedPermissions.orEmpty().toSet()

    private fun Context.allows(permission: String) =
        checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    companion object {
        /** Unlikely to be used by the app or another plugin. */
        const val REQUEST_CODE = 41737

        private const val CAMERA = Manifest.permission.CAMERA
        private const val MICROPHONE = Manifest.permission.RECORD_AUDIO
        private val BOTH = listOf(CAMERA, MICROPHONE)
    }
}
