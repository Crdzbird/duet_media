package ni.devotion.duet_media

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager

/** Whether the app may record sound right now. */
internal fun Context.canRecordSound(): Boolean =
    checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
        PackageManager.PERMISSION_GRANTED
