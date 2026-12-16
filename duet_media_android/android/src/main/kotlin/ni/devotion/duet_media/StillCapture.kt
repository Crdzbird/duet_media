package ni.devotion.duet_media

import android.graphics.ImageFormat
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CaptureFailure
import android.hardware.camera2.CaptureRequest
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.util.Size
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Takes photos on a running capture session, one at a time, without touching
 * the preview or a recording.
 *
 * Every photo gets exactly one result: its file, or the reason it failed. The
 * camera can drop a request without telling anyone, so a photo without an image
 * fails after [TIMEOUT_MS].
 *
 * Confined to the thread of [handler].
 *
 * @param defaultFolder where photos go when the caller names no folder
 * @param store writes the JPEG of a camera to a path and reports the result
 */
internal class StillCapture(
    private val handler: Handler,
    private val defaultFolder: File,
    private val displayRotation: () -> Int,
    private val store: (ByteArray, String, String, (Result<String>) -> Unit) -> Unit,
) {
    /** The running camera a photo is taken with. */
    class Source(
        val camera: CameraProfile,
        val controls: CameraControls,
        val device: CameraDevice,
        val session: CameraCaptureSession,
        val reader: ImageReader,
    )

    /** How a photo is taken and where it goes; null keeps the default. */
    class Options(
        val folder: String? = null,
        val jpegQuality: Long? = null,
        val flashMode: String? = null,
    )

    private val slot = PhotoSlot<Image>({ it.timestamp }, { it.close() })
    private var timeout: Runnable? = null

    val isBusy: Boolean get() = slot.isBusy

    /** Creates the JPEG output of [cameraId] for its capture sessions. */
    fun createReader(cameraId: String, size: Size): ImageReader {
        val reader = ImageReader.newInstance(
            size.width, size.height, ImageFormat.JPEG, MAX_IMAGES,
        )
        reader.setOnImageAvailableListener({ source ->
            source.acquireLatestImage()
                ?.let { slot.arrived(cameraId, it) }
                ?.let(::deliver)
        }, handler)
        return reader
    }

    fun take(source: Source, options: Options, onResult: (Result<String>) -> Unit) {
        val cameraId = source.camera.cameraId
        val request = PhotoSlot.Request(cameraId, newPath(options.folder, cameraId), onResult)
        if (!slot.begin(request)) {
            onResult(failure("A photo capture is already in progress"))
            return
        }
        try {
            source.session.capture(
                stillRequest(source, options), captureCallback(request), handler,
            )
            armTimeout(request)
        } catch (e: Exception) {
            finish(request, Result.failure(e))
        }
    }

    /**
     * Fails the photo in flight, if any. Call it whenever the capture session
     * goes away: the image will never arrive, and until the slot is free every
     * new photo is rejected.
     */
    fun fail(message: String) {
        cancelTimeout()
        slot.take()?.onResult?.invoke(failure(message))
    }

    /** The photo shows what the user sees: zoom, torch and metering points. */
    private fun stillRequest(source: Source, options: Options): CaptureRequest {
        val builder = source.device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE)
        builder.addTarget(source.reader.surface)
        source.controls.state.applyTo(builder)
        builder.set(
            CaptureRequest.JPEG_ORIENTATION,
            source.camera.captureOrientation(displayRotation()),
        )
        applyOneShotFlash(builder, options.flashMode, source.controls.state)
        options.jpegQuality?.let {
            builder.set(CaptureRequest.JPEG_QUALITY, it.coerceIn(1L, 100L).toByte())
        }
        return builder.build()
    }

    private fun captureCallback(request: PhotoSlot.Request) =
        object : CameraCaptureSession.CaptureCallback() {
            override fun onCaptureStarted(
                session: CameraCaptureSession,
                captured: CaptureRequest,
                timestamp: Long,
                frameNumber: Long,
            ) {
                slot.started(request, timestamp)?.let(::deliver)
            }

            override fun onCaptureFailed(
                session: CameraCaptureSession,
                captured: CaptureRequest,
                failure: CaptureFailure,
            ) {
                finish(request, failure("Capture failed (reason ${failure.reason})"))
            }
        }

    /** Copies the JPEG out, so the image can be closed, and has it stored. */
    private fun deliver(image: Image) {
        cancelTimeout()
        val request = slot.take()
        try {
            if (request == null) return
            val buffer = image.planes[0].buffer
            val bytes = ByteArray(buffer.remaining())
            buffer.get(bytes)
            store(bytes, request.path, request.cameraId, request.onResult)
        } catch (e: Exception) {
            request?.onResult?.invoke(Result.failure(e))
        } finally {
            image.close()
        }
    }

    /** Ends [request] with [result], unless it already has one. */
    private fun finish(request: PhotoSlot.Request, result: Result<String>) {
        if (!slot.end(request)) return
        cancelTimeout()
        request.onResult(result)
    }

    private fun armTimeout(request: PhotoSlot.Request) {
        val task = Runnable { finish(request, failure("Photo capture timed out")) }
        timeout = task
        handler.postDelayed(task, TIMEOUT_MS)
    }

    private fun cancelTimeout() {
        timeout?.let(handler::removeCallbacks)
        timeout = null
    }

    private fun newPath(folder: String?, cameraId: String): String {
        val target = folder?.let(::File) ?: defaultFolder
        if (!target.exists()) target.mkdirs()
        val time = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).format(Date())
        return File(target, "IMG_${time}_$cameraId.jpg").absolutePath
    }

    private fun failure(message: String): Result<String> =
        Result.failure(IllegalStateException(message))

    private companion object {
        const val TIMEOUT_MS = 5_000L
        const val MAX_IMAGES = 2
    }
}
