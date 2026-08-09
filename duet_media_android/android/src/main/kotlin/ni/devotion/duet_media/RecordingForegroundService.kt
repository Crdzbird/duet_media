package ni.devotion.duet_media

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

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

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Recording"
        val text = intent?.getStringExtra(EXTRA_TEXT)
        val iconName = intent?.getStringExtra(EXTRA_ICON)
        val withAudio = intent?.getBooleanExtra(EXTRA_AUDIO, true) ?: true

        createChannel()
        val notification = buildNotification(title, text, iconName)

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
        // The plugin's recording lifecycle owns this service; the system
        // must not resurrect it with a null intent after a process kill.
        return START_NOT_STICKY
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
         * Starts the service. Throws when the platform refuses it —
         * missing permission, or a background start on API 31+ — so the
         * caller can fail the recording instead of starting one the
         * system will kill seconds later.
         */
        fun start(
            context: Context,
            config: ApiBackgroundRecordingConfig,
            audioEnabled: Boolean,
        ) {
            val intent = Intent(context, RecordingForegroundService::class.java)
                .putExtra(EXTRA_TITLE, config.notificationTitle)
                .putExtra(EXTRA_TEXT, config.notificationText)
                .putExtra(EXTRA_ICON, config.notificationIcon)
                .putExtra(EXTRA_AUDIO, audioEnabled)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        /** Stops the service; safe to call when it was never started. */
        fun stop(context: Context) {
            context.stopService(
                Intent(context, RecordingForegroundService::class.java),
            )
        }
    }
}
