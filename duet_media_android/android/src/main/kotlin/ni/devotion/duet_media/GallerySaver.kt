package ni.devotion.duet_media

import android.Manifest
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.exifinterface.media.ExifInterface
import java.io.File

/**
 * Copies finished captures into the device gallery.
 *
 * API 29+ uses scoped MediaStore inserts (no storage permission): the
 * row is created `IS_PENDING`, the bytes are streamed into the provider,
 * and the pending flag clears - so a half-written file never appears in
 * the gallery. Below 29 the file is copied into the public
 * Pictures/Movies directory and handed to the media scanner (the app
 * must hold WRITE_EXTERNAL_STORAGE there; the plugin does not request
 * it).
 *
 * GPS enrichment: [latitude]/[longitude] are written as EXIF GPS tags
 * into JPEG photos before the copy. Videos are inserted without GPS -
 * MP4 location atoms are container-level metadata MediaStore no longer
 * accepts via insert columns, and rewriting the container is out of
 * scope for a save helper.
 *
 * Runs synchronously; call from a background thread.
 */
internal object GallerySaver {

    /**
     * Saves [filePath] into the gallery under [album] (defaults to
     * "DuetMedia") and returns the content URI. Throws on failure.
     */
    fun save(
        context: Context,
        filePath: String,
        album: String?,
        latitude: Double?,
        longitude: Double?,
    ): String {
        val file = File(filePath)
        require(file.exists()) { "file does not exist: $filePath" }

        val isVideo = file.extension.lowercase() in VIDEO_EXTENSIONS
        val isJpeg = file.extension.lowercase() in JPEG_EXTENSIONS
        require(isVideo || isJpeg) {
            "unsupported file type: .${file.extension} (jpg/jpeg/mp4)"
        }

        // GPS EXIF into the photo itself, before any copy, so both the
        // original and the gallery copy carry it.
        if (isJpeg && latitude != null && longitude != null) {
            ExifInterface(file.absolutePath).apply {
                setGpsInfo(android.location.Location("duet_media").also {
                    it.latitude = latitude
                    it.longitude = longitude
                })
                saveAttributes()
            }
        }

        val albumName = album ?: DEFAULT_ALBUM
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            saveScoped(context, file, isVideo, albumName)
        } else {
            saveLegacy(context, file, isVideo, albumName)
        }
    }

    private fun saveScoped(
        context: Context,
        file: File,
        isVideo: Boolean,
        album: String,
    ): String {
        val collection = if (isVideo) {
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        } else {
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        }
        val relativeDir =
            if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
            put(
                MediaStore.MediaColumns.MIME_TYPE,
                if (isVideo) "video/mp4" else "image/jpeg",
            )
            put(MediaStore.MediaColumns.RELATIVE_PATH, "$relativeDir/$album")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val resolver = context.contentResolver
        val uri: Uri = resolver.insert(collection, values)
            ?: throw IllegalStateException("MediaStore insert failed")
        try {
            resolver.openOutputStream(uri)?.use { out ->
                file.inputStream().use { it.copyTo(out) }
            } ?: throw IllegalStateException("MediaStore stream unavailable")
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
        } catch (e: Exception) {
            // Never leave a pending ghost row behind.
            resolver.delete(uri, null, null)
            throw e
        }
        return uri.toString()
    }

    private fun saveLegacy(
        context: Context,
        file: File,
        isVideo: Boolean,
        album: String,
    ): String {
        val permission = Manifest.permission.WRITE_EXTERNAL_STORAGE
        if (context.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            throw SecurityException(
                "saving to the gallery on Android 9 and older needs the permission $permission",
            )
        }
        @Suppress("DEPRECATION")
        val baseDir = Environment.getExternalStoragePublicDirectory(
            if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES,
        )
        val dir = File(baseDir, album).apply { mkdirs() }
        val dest = File(dir, file.name)
        file.copyTo(dest, overwrite = true)
        MediaScannerConnection.scanFile(
            context, arrayOf(dest.absolutePath), null, null,
        )
        return Uri.fromFile(dest).toString()
    }

    private const val DEFAULT_ALBUM = "DuetMedia"
    private val VIDEO_EXTENSIONS = setOf("mp4")
    private val JPEG_EXTENSIONS = setOf("jpg", "jpeg")
}
