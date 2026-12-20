package ni.devotion.duet_media

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.view.Display
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.view.TextureRegistry
import java.util.concurrent.Executors

/**
 * Flutter plugin entry point for duet_media on Android.
 *
 * Implements [DuetMediaHostApi] (Pigeon-generated) so that all method calls
 * from Dart are handled via type-safe Pigeon bindings.
 *
 * Heavy camera operations are dispatched to a background executor to avoid
 * blocking the main thread. Pigeon callbacks are always posted back to main.
 */
class DuetMediaPlugin : FlutterPlugin, ActivityAware, DuetMediaHostApi {

    private var sessionManager: CameraSessionManager? = null
    private var flutterApi: DuetMediaFlutterApi? = null
    private var textureRegistry: TextureRegistry? = null
    private var applicationContext: Context? = null

    private val permissions = PermissionPrompt()
    private var activityBinding: ActivityPluginBinding? = null

    private val executor = Executors.newSingleThreadExecutor()

    /** Copies files for the gallery, so a long copy never holds up the camera. */
    private val galleryExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    private var displayManager: DisplayManager? = null
    private var lastRotationDegrees = -1

    // Registered with the main-thread handler, so emits run on main -
    // required for FlutterApi calls.
    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) {}
        override fun onDisplayRemoved(displayId: Int) {}
        override fun onDisplayChanged(displayId: Int) {
            if (displayId == Display.DEFAULT_DISPLAY) emitDisplayRotation()
        }
    }

    /**
     * Reports the default display's rotation (0/90/180/270) to Dart so
     * previews can stay upright across device rotation. Deduplicated -
     * onDisplayChanged also fires for non-rotation changes.
     */
    private fun emitDisplayRotation() {
        val rotation = displayManager
            ?.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: return
        val degrees = rotation * 90
        // Keep the session manager's snapshot current so sessions orient
        // stills/recordings for the rotation in effect at capture time.
        sessionManager?.displayRotationDegrees = degrees
        if (degrees == lastRotationDegrees) return
        lastRotationDegrees = degrees
        flutterApi?.onDeviceOrientationChanged(degrees.toLong()) {}
    }

    // -------------------------------------------------------------------------
    // FlutterPlugin
    // -------------------------------------------------------------------------

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val messenger = binding.binaryMessenger

        DuetMediaHostApi.setUp(
            messenger, this, messageChannelSuffix = "android",
        )

        flutterApi = DuetMediaFlutterApi(
            messenger, messageChannelSuffix = "android",
        )
        textureRegistry = binding.textureRegistry
        applicationContext = binding.applicationContext

        sessionManager = CameraSessionManager(
            textureRegistry = binding.textureRegistry,
            applicationContext = binding.applicationContext,
            flutterApi = flutterApi!!,
        )

        displayManager = binding.applicationContext
            .getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
        displayManager?.registerDisplayListener(displayListener, mainHandler)
        mainHandler.post { emitDisplayRotation() }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        DuetMediaHostApi.setUp(
            binding.binaryMessenger, null, messageChannelSuffix = "android",
        )
        displayManager?.unregisterDisplayListener(displayListener)
        displayManager = null
        lastRotationDegrees = -1
        sessionManager?.close()
        sessionManager = null
        flutterApi = null
        textureRegistry = null
        applicationContext = null
        // Each engine attach creates a plugin instance with its own
        // single-thread executor; without shutdown every attach/detach
        // cycle leaks one live non-daemon thread.
        executor.shutdown()
        galleryExecutor.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        permissions.activity = binding.activity
        binding.addRequestPermissionsResultListener(permissions)
    }

    override fun onDetachedFromActivityForConfigChanges() = forgetActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        forgetActivity()
        applicationContext?.let(permissions::giveUp)
    }

    private fun forgetActivity() {
        activityBinding?.removeRequestPermissionsResultListener(permissions)
        activityBinding = null
        permissions.activity = null
    }

    // -------------------------------------------------------------------------
    // DuetMediaHostApi - synchronous (lightweight, safe on main thread)
    // -------------------------------------------------------------------------

    override fun getPlatformName(): String {
        return "Android ${android.os.Build.VERSION.RELEASE}"
    }

    override fun queryDeviceCapabilities(
        callback: (Result<ApiDeviceCapabilities>) -> Unit,
    ) {
        val ctx = applicationContext ?: run {
            callback(
                Result.failure(
                    FlutterError("no_engine", "Plugin not attached to engine"),
                ),
            )
            return
        }
        // Characteristics enumeration takes tens of milliseconds on some
        // devices; off the platform thread so a query during preview never
        // drops frames. The reply hops back to main - Pigeon channel
        // replies are platform-thread-only.
        executor.execute {
            val result = try {
                Result.success(DeviceCapabilityChecker.queryCapabilities(ctx))
            } catch (e: Exception) {
                Result.failure(
                    FlutterError("operation_error", e.message ?: "query failed"),
                )
            }
            mainHandler.post { callback(result) }
        }
    }

    override fun startAutoCapture(config: ApiAutoCaptureConfig) {
        val manager = sessionManager
            ?: throw FlutterError("no_engine", "Plugin not attached to engine")
        manager.startAutoCapture(config)
    }

    override fun stopAutoCapture() {
        val manager = sessionManager
            ?: throw FlutterError("no_engine", "Plugin not attached to engine")
        manager.stopAutoCapture()
    }

    // -------------------------------------------------------------------------
    // DuetMediaHostApi - async (dispatched to background executor)
    // -------------------------------------------------------------------------

    override fun initialize(
        mode: ApiCameraMode,
        primaryResolution: ApiResolutionConfig?,
        secondaryResolution: ApiResolutionConfig?,
        previewEnabled: Boolean?,
        audioEnabled: Boolean?,
        callback: (Result<ApiTextureIds>) -> Unit,
    ) {
        val manager = sessionManager
        if (manager == null) {
            callback(
                Result.failure(
                    FlutterError("no_engine", "Plugin not attached"),
                ),
            )
            return
        }
        val context = applicationContext ?: return
        val hasSound = audioEnabled != false
        permissions.ensureCamera(context, withMicrophone = hasSound) { isAllowed ->
            if (!isAllowed) {
                callback(
                    Result.failure(
                        FlutterError("permission_denied", "Camera permission denied"),
                    ),
                )
                return@ensureCamera
            }
            manager.hasSound = hasSound
            openSession(
                manager, mode, primaryResolution, secondaryResolution, previewEnabled, callback,
            )
        }
    }

    private fun openSession(
        manager: CameraSessionManager,
        mode: ApiCameraMode,
        primaryResolution: ApiResolutionConfig?,
        secondaryResolution: ApiResolutionConfig?,
        previewEnabled: Boolean?,
        callback: (Result<ApiTextureIds>) -> Unit,
    ) {
        // Any previous session tears down asynchronously first (the
        // old path joined its camera thread here, blocking main up to
        // ~2.3 s on mode switches); fresh textures are then created on the
        // main thread and camera setup runs in the background.
        manager.prepareTextures(isDual = mode.type == ApiCameraModeType.DUAL) {
            executor.execute {
                try {
                    val ids = manager.initializeSession(
                        mode, primaryResolution, secondaryResolution,
                        previewEnabled ?: true,
                    )
                    mainHandler.post { callback(Result.success(ids)) }
                } catch (e: Exception) {
                    val error = FlutterError("init_error", e.message)
                    mainHandler.post { callback(Result.failure(error)) }
                }
            }
        }
    }

    override fun startPreview(callback: (Result<Unit>) -> Unit) {
        runInBackground(callback) { manager -> manager.startPreview() }
    }

    override fun getPerfStats(
        callback: (Result<List<ApiCameraPerfStats>>) -> Unit,
    ) {
        val manager = sessionManager
        val stats = manager?.perfStats().orEmpty().map { (camId, s) ->
            ApiCameraPerfStats(
                cameraId = camId,
                analyzedFrames = s.analyzedFrames,
                droppedFrames = s.droppedFrames,
                analyzedFps = s.analyzedFps,
                stagingCopyUs = s.stagingCopyUs,
                nativeAnalysisUs = s.nativeAnalysisUs,
                activeDelegate = s.activeDelegate,
                effectiveSkipFrames = s.effectiveSkipFrames,
            )
        }
        callback(Result.success(stats))
    }

    override fun switchCamera(cameraId: String, callback: (Result<Unit>) -> Unit) {
        val manager = sessionManager ?: run {
            callback(
                Result.failure(
                    FlutterError("no_engine", "Plugin not attached to engine"),
                ),
            )
            return
        }
        // The session resolves the result on its camera thread; hop back to
        // main - Pigeon channel replies are platform-thread-only.
        manager.switchCamera(cameraId) { result ->
            mainHandler.post { callback(result.coded("operation_error")) }
        }
    }

    override fun startRecording(
        outputDirectory: String?,
        videoBitrate: Long?,
        maxDurationMs: Long?,
        audioEnabled: Boolean?,
        videoCodec: String?,
        engine: String?,
        timelapseSpeed: Double?,
        composite: ApiCompositeConfig?,
        background: ApiBackgroundRecordingConfig?,
        callback: (Result<Unit>) -> Unit,
    ) {
        val withSound = audioEnabled != false && sessionManager?.hasSound != false
        val record = {
            runInBackground(callback) { manager ->
                manager.startRecording(
                    outputDirectory, videoBitrate, maxDurationMs, withSound,
                    videoCodec, engine, timelapseSpeed, composite, background,
                )
            }
        }
        val context = applicationContext
        if (!withSound || context == null) return record()
        permissions.ensureMicrophone(context) { isAllowed ->
            if (isAllowed) return@ensureMicrophone record()
            callback(
                Result.failure(
                    FlutterError("permission_denied", "Microphone permission denied"),
                ),
            )
        }
    }

    override fun setAnalysisSuspended(
        suspended: Boolean,
        callback: (Result<Unit>) -> Unit,
    ) {
        runInBackground(callback) { manager ->
            manager.setAnalysisSuspended(suspended)
        }
    }

    override fun pauseRecording(callback: (Result<Unit>) -> Unit) {
        runInBackground(callback) { manager -> manager.pauseRecording() }
    }

    override fun resumeRecording(callback: (Result<Unit>) -> Unit) {
        runInBackground(callback) { manager -> manager.resumeRecording() }
    }

    override fun stopRecording(callback: (Result<Unit>) -> Unit) {
        runInBackground(callback) { manager -> manager.stopRecording() }
    }

    override fun stopPreview(callback: (Result<Unit>) -> Unit) {
        runInBackground(callback) { manager -> manager.stopPreview() }
    }

    override fun disposeCamera(callback: (Result<Unit>) -> Unit) {
        val manager = sessionManager ?: run {
            callback(
                Result.failure(
                    FlutterError("no_engine", "Plugin not attached to engine"),
                ),
            )
            return
        }
        // Resolves once teardown has fully completed - a stronger
        // contract than the old queued-the-work acknowledgment, so Dart
        // callers awaiting dispose() can re-initialize immediately after.
        manager.dispose {
            callback(Result.success(Unit))
        }
    }

    override fun takePicture(
        cameraId: String?,
        jpegQuality: Long?,
        flashMode: String?,
        callback: (Result<String>) -> Unit,
    ) {
        val manager = sessionManager
        if (manager == null) {
            callback(
                Result.failure(
                    FlutterError("no_engine", "Plugin not attached to engine"),
                ),
            )
            return
        }
        // Build the request off the main thread; the capture itself is async
        // (resolved from the camera callback thread), so nothing blocks and the
        // preview/recording is not interrupted.
        executor.execute {
            manager.takePicture(cameraId, jpegQuality, flashMode) { result ->
                mainHandler.post { callback(result.coded("PHOTO_CAPTURE_FAILED")) }
            }
        }
    }

    override fun startFrameAnalysis(
        config: ApiFrameAnalysisConfig,
        callback: (Result<Unit>) -> Unit,
    ) {
        // Unlike the other fire-and-forget hops, this one resolves only once
        // the session reports configuration complete - the TFLite model load
        // runs synchronously on the camera thread inside the hop, so load
        // failures surface in the Dart future (the model_load_failed event
        // still fires for event-channel listeners).
        dispatchWithResult(callback) { manager, onResult ->
            manager.startFrameAnalysis(config, onResult)
        }
    }

    // stopFrameAnalysis/startStreaming/stopStreaming post a fire-and-forget
    // hop onto the session's camera handler; the callback resolves success
    // once that hop is queued (runInBackground), and any in-hop failure
    // surfaces through the capture-event channel as before.

    override fun saveToGallery(
        filePath: String,
        album: String?,
        latitude: Double?,
        longitude: Double?,
        callback: (Result<String>) -> Unit,
    ) {
        val ctx = applicationContext ?: run {
            callback(
                Result.failure(
                    FlutterError("no_engine", "Plugin not attached to engine"),
                ),
            )
            return
        }
        galleryExecutor.execute {
            val result = try {
                Result.success(
                    GallerySaver.save(ctx, filePath, album, latitude, longitude),
                )
            } catch (e: Exception) {
                Result.failure(
                    FlutterError(
                        "gallery_save_failed",
                        e.message ?: "Failed to save to gallery",
                    ),
                )
            }
            mainHandler.post { callback(result) }
        }
    }

    override fun setDetectionModel(
        modelPath: String,
        callback: (Result<Unit>) -> Unit,
    ) {
        // Resolves only once the swap has landed on the analyzer worker(s),
        // so callers can await the new model being live.
        dispatchWithResult(callback) { manager, onResult ->
            manager.setDetectionModel(modelPath, onResult)
        }
    }

    override fun stopFrameAnalysis(callback: (Result<Unit>) -> Unit) {
        runInBackground(callback) { manager -> manager.stopFrameAnalysis() }
    }

    override fun startStreaming(config: ApiStreamConfig, callback: (Result<Unit>) -> Unit) {
        runInBackground(callback) { manager -> manager.startStreaming(config) }
    }

    override fun stopStreaming(callback: (Result<Unit>) -> Unit) {
        runInBackground(callback) { manager -> manager.stopStreaming() }
    }

    // -------------------------------------------------------------------------
    // DuetMediaHostApi - capture controls (torch / zoom / focus / exposure).
    // Same delivery pattern as takePicture: dispatched off the main thread,
    // resolved from the camera handler thread by the session, and the Pigeon
    // callback is always posted back to main.
    // -------------------------------------------------------------------------

    override fun setTorch(
        enabled: Boolean,
        cameraId: String?,
        callback: (Result<Unit>) -> Unit,
    ) {
        dispatchWithResult(callback) { manager, onResult ->
            manager.control(cameraId, onResult) { it.setTorch(enabled) }
        }
    }

    override fun setZoom(
        zoom: Double,
        cameraId: String?,
        rampDurationMs: Long?,
        callback: (Result<Unit>) -> Unit,
    ) {
        dispatchWithResult(callback) { manager, onResult ->
            manager.control(cameraId, onResult) { it.setZoom(zoom, rampDurationMs) }
        }
    }

    override fun setExposureOffset(
        offset: Double,
        cameraId: String?,
        callback: (Result<Unit>) -> Unit,
    ) {
        dispatchWithResult(callback) { manager, onResult ->
            manager.control(cameraId, onResult) { it.setExposureOffset(offset) }
        }
    }

    override fun setFocusMode(
        mode: String,
        cameraId: String?,
        callback: (Result<Unit>) -> Unit,
    ) {
        dispatchWithResult(callback) { manager, onResult ->
            manager.control(cameraId, onResult) { it.setFocusMode(mode) }
        }
    }

    override fun setExposureMode(
        mode: String,
        cameraId: String?,
        callback: (Result<Unit>) -> Unit,
    ) {
        dispatchWithResult(callback) { manager, onResult ->
            manager.control(cameraId, onResult) { it.setExposureMode(mode) }
        }
    }

    override fun setFocusPoint(
        x: Double?,
        y: Double?,
        cameraId: String?,
        callback: (Result<Unit>) -> Unit,
    ) {
        dispatchWithResult(callback) { manager, onResult ->
            manager.control(cameraId, onResult) { it.setFocusPoint(x, y) }
        }
    }

    override fun setExposurePoint(
        x: Double?,
        y: Double?,
        cameraId: String?,
        callback: (Result<Unit>) -> Unit,
    ) {
        dispatchWithResult(callback) { manager, onResult ->
            manager.control(cameraId, onResult) { it.setExposurePoint(x, y) }
        }
    }

    // -------------------------------------------------------------------------
    // Helpers
    // -------------------------------------------------------------------------

    /**
     * Dispatch for host methods whose completion is reported by the session
     * itself (capture controls, frame-analysis start): [block] runs on the
     * background executor and hands the manager a result callback that may
     * fire from any thread - typically the camera handler. The Pigeon
     * [callback] is always posted back to the main thread, matching how
     * [takePicture] delivers its result.
     */
    private fun dispatchWithResult(
        callback: (Result<Unit>) -> Unit,
        block: (CameraSessionManager, (Result<Unit>) -> Unit) -> Unit,
    ) {
        val manager = sessionManager
        if (manager == null) {
            callback(
                Result.failure(
                    FlutterError("no_engine", "Plugin not attached to engine"),
                ),
            )
            return
        }
        executor.execute {
            try {
                block(manager) { result ->
                    mainHandler.post { callback(result.coded("operation_error")) }
                }
            } catch (e: Exception) {
                val error = FlutterError(
                    "operation_error",
                    e.message ?: "Unknown error",
                )
                mainHandler.post { callback(Result.failure(error)) }
            }
        }
    }

    /**
     * Runs [block] on the background executor, then posts the result back
     * to the main thread via [callback].
     *
     * This keeps Camera2 operations (which involve latches, device open/close,
     * and session configuration) off the main thread entirely.
     */
    private fun <T> runInBackground(
        callback: (Result<T>) -> Unit,
        block: (CameraSessionManager) -> T,
    ) {
        val manager = sessionManager
        if (manager == null) {
            callback(
                Result.failure(
                    FlutterError("no_engine", "Plugin not attached to engine"),
                ),
            )
            return
        }
        executor.execute {
            try {
                val result = block(manager)
                mainHandler.post { callback(Result.success(result)) }
            } catch (e: Exception) {
                val error = FlutterError(
                    "operation_error",
                    e.message ?: "Unknown error",
                )
                mainHandler.post { callback(Result.failure(error)) }
            }
        }
    }
}
