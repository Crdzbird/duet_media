package ni.devotion.duet_media

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Process

/**
 * Keeps a recording alive while the app is in the background.
 *
 * Android denies camera access to background apps (API 28+), so a
 * recording that must survive a backgrounding needs a foreground service
 * holding the `camera` (and, with audio, `microphone`) service type. The
 * service owns nothing but the notification and the type claim — the
 * capture session stays in the plugin — so its whole job is to keep the
 * process foreground-eligible.
 *
 * Started when recording starts, NOT when the app pauses: API 31+ forbids
 * starting a camera-type foreground service from the background, so
 * deferring it to the pause callback would be too late.
 *
 * The host app must declare the permissions (`FOREGROUND_SERVICE`, plus
 * `FOREGROUND_SERVICE_CAMERA`/`FOREGROUND_SERVICE_MICROPHONE` on API 34+).
 * They are deliberately NOT in the plugin manifest: every consuming app
 * would then request them and owe Google Play a foreground-service
 * declaration, including apps that never record in the background.
 */
internal class RecordingForegroundService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    /**
     * Enters the foreground and reports instead of crashing when the
     * platform refuses: startForeground throws on the main thread (a
     * SecurityException for a missing type permission, an
     * IllegalStateException subclass for a disallowed start), where an
     * uncaught exception kills the app. On refusal the service stops
     * itself and hands the reason to the listener registered by [start].
     *
     * A [stop] that was requested before this ran is honored here, after
     * startForeground: stopping a service started with
     * startForegroundService before it has entered the foreground makes
     * the system crash the app.
     */
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Recording"
        val text = intent?.getStringExtra(EXTRA_TEXT)
        val iconName = intent?.getStringExtra(EXTRA_ICON)
        val withAudio = intent?.getBooleanExtra(EXTRA_AUDIO, true) ?: true

        createChannel()
        val notification = buildNotification(title, text, iconName)

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                // Claim only what is actually in use: a microphone claim with
                // no audio recording is a permission the app need not justify.
                var type = ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
                if (withAudio) {
                    type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                }
                startForeground(NOTIFICATION_ID, notification, type)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            val listener = failureListener
            failureListener = null
            stopPending = false
            stopSelf()
            listener?.invoke(e.message ?: e.javaClass.simpleName)
            return START_NOT_STICKY
        }
        if (stopPending) {
            stopPending = false
            stopSelf()
            return START_NOT_STICKY
        }
        running = this
        // The plugin's recording lifecycle owns this service; the system
        // must not resurrect it with a null intent after a process kill.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (running === this) running = null
        super.onDestroy()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Recording",
                // LOW: ongoing and silent — a recording indicator should
                // not buzz or peek.
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Shown while a video recording is in progress"
                setShowBadge(false)
            },
        )
    }

    private fun buildNotification(
        title: String,
        text: String?,
        iconName: String?,
    ): Notification {
        // Relaunch the app when the notification is tapped, rather than
        // leaving the user stranded with a recording they cannot reach.
        val launch = packageManager.getLaunchIntentForPackage(packageName)?.let {
            android.app.PendingIntent.getActivity(
                this,
                0,
                it,
                android.app.PendingIntent.FLAG_IMMUTABLE,
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle(title)
            .apply {
                text?.let { setContentText(it) }
                launch?.let { setContentIntent(it) }
            }
            .setSmallIcon(resolveIcon(iconName))
            .setOngoing(true)
            .setUsesChronometer(true)
            .build()
    }

    /**
     * Resolves [iconName] as a drawable in the host app, falling back to a
     * system camera icon — a missing or misnamed drawable must not crash a
     * recording.
     */
    private fun resolveIcon(iconName: String?): Int {
        if (iconName != null) {
            @Suppress("DiscouragedApi")
            val id = resources.getIdentifier(iconName, "drawable", packageName)
            if (id != 0) return id
        }
        return android.R.drawable.ic_menu_camera
    }

    companion object {
        private const val CHANNEL_ID = "duet_media_recording"
        private const val NOTIFICATION_ID = 0xD0E7

        private const val EXTRA_TITLE = "title"
        private const val EXTRA_TEXT = "text"
        private const val EXTRA_ICON = "icon"
        private const val EXTRA_AUDIO = "audio"

        /**
         * Main-thread handler that owns the three fields below. [start]
         * and [stop] are called from other threads and only post here, so
         * their effects are ordered with the service lifecycle callbacks,
         * which the system also delivers on the main thread.
         */
        private val mainHandler = Handler(Looper.getMainLooper())

        /** The instance currently in the foreground. Main thread only. */
        private var running: RecordingForegroundService? = null

        /**
         * A [stop] arrived before the service entered the foreground;
         * [onStartCommand] honors it once it has. Main thread only.
         */
        private var stopPending = false

        /**
         * Receives the reason when [onStartCommand] cannot enter the
         * foreground. Invoked on the main thread, at most once per
         * [start]. Main thread only.
         */
        private var failureListener: ((String) -> Unit)? = null

        /**
         * Starts the service. Throws when the platform is known to refuse
         * it: a FOREGROUND_SERVICE* permission the host app did not
         * declare (checked here, because that refusal otherwise surfaces
         * inside the service where it cannot be turned into a result), or
         * a background start on API 31+. The caller can then fail the
         * recording instead of starting one the system will kill seconds
         * later.
         *
         * A refusal that only shows up when the service enters the
         * foreground is reported to [onFailure] on the main thread.
         */
        fun start(
            context: Context,
            config: ApiBackgroundRecordingConfig,
            audioEnabled: Boolean,
            onFailure: (String) -> Unit,
        ) {
            requireDeclaredPermissions(context, audioEnabled)
            val intent = Intent(context, RecordingForegroundService::class.java)
                .putExtra(EXTRA_TITLE, config.notificationTitle)
                .putExtra(EXTRA_TEXT, config.notificationText)
                .putExtra(EXTRA_ICON, config.notificationIcon)
                .putExtra(EXTRA_AUDIO, audioEnabled)
            mainHandler.post {
                stopPending = false
                failureListener = onFailure
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        /**
         * Throws a [SecurityException] naming every foreground-service
         * permission the platform will enforce for this start and the
         * host app has not declared. They are normal permissions, so
         * "granted" means "declared in the manifest".
         *
         * The platform enforces FOREGROUND_SERVICE for apps targeting API
         * 28+ and the per-type permissions for apps targeting API 34+, so
         * an app targeting an older level is not held to them here.
         */
        private fun requireDeclaredPermissions(
            context: Context,
            audioEnabled: Boolean,
        ) {
            val targetSdk = context.applicationInfo.targetSdkVersion
            val required = mutableListOf<String>()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
                targetSdk >= Build.VERSION_CODES.P
            ) {
                required.add(Manifest.permission.FOREGROUND_SERVICE)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
                targetSdk >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE
            ) {
                required.add(Manifest.permission.FOREGROUND_SERVICE_CAMERA)
                if (audioEnabled) {
                    required.add(Manifest.permission.FOREGROUND_SERVICE_MICROPHONE)
                }
            }
            val missing = required.filter {
                context.checkPermission(it, Process.myPid(), Process.myUid()) !=
                    PackageManager.PERMISSION_GRANTED
            }
            if (missing.isNotEmpty()) {
                throw SecurityException(
                    "missing manifest permission(s): ${missing.joinToString()}",
                )
            }
        }

        /**
         * Stops the service; safe to call from any thread and when it was
         * never started. A service that has not entered the foreground
         * yet is stopped by [onStartCommand] as soon as it has, never
         * through Context.stopService: stopping it earlier makes the
         * system crash the app for not calling startForeground.
         */
        fun stop() {
            mainHandler.post {
                failureListener = null
                val service = running
                if (service == null) {
                    stopPending = true
                } else {
                    running = null
                    service.stopSelf()
                }
            }
        }
    }
}
