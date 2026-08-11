package ni.devotion.duet_media

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.os.Build
import android.util.Size

/**
 * Queries Camera2 hardware capabilities and returns Pigeon-typed
 * [ApiDeviceCapabilities].
 */
object DeviceCapabilityChecker {

    /**
     * Map a pixel count to the corresponding [ApiResolutionPreset].
     */
    private fun resolutionPreset(size: Size): ApiResolutionPreset {
        val pixels = size.width.toLong() * size.height.toLong()
        return when {
            pixels >= 3840L * 2160L -> ApiResolutionPreset.UHD2160
            pixels >= 1920L * 1080L -> ApiResolutionPreset.FHD1080
            pixels >= 1280L * 720L -> ApiResolutionPreset.HD720
            else -> ApiResolutionPreset.SD480
        }
    }

    private fun lensDirection(facing: Int): ApiLensDirection = when (facing) {
        CameraCharacteristics.LENS_FACING_BACK -> ApiLensDirection.BACK
        CameraCharacteristics.LENS_FACING_FRONT -> ApiLensDirection.FRONT
        CameraCharacteristics.LENS_FACING_EXTERNAL -> ApiLensDirection.EXTERNAL_
        else -> ApiLensDirection.EXTERNAL_
    }

    /**
     * Returns [ApiDeviceCapabilities] describing all cameras and resolution limits.
     */
    fun queryCapabilities(context: Context): ApiDeviceCapabilities {
        val cameraManager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val cameraIds = cameraManager.cameraIdList

        val cameras = mutableListOf<ApiCameraDescription>()
        var maxSingleSize = Size(640, 480)

        for (id in cameraIds) {
            val characteristics = cameraManager.getCameraCharacteristics(id)
            val facing = characteristics.get(CameraCharacteristics.LENS_FACING) ?: continue
            val orientation = characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0

            // Zoom range: CONTROL_ZOOM_RATIO_RANGE on API 30+ (its lower
            // bound dips below 1.0 where an ultra-wide backs the logical
            // camera); otherwise the digital-zoom ceiling, floored at 1.0.
            var minZoom = 1.0
            var maxZoom: Double? = null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                characteristics.get(
                    CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE,
                )?.let {
                    minZoom = it.lower.toDouble()
                    maxZoom = it.upper.toDouble()
                }
            }
            if (maxZoom == null) {
                characteristics.get(
                    CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM,
                )?.let { maxZoom = it.toDouble().coerceAtLeast(1.0) }
            }

            // Exposure compensation range in EV stops: step (a rational,
            // e.g. 1/6 EV) x integer range; devices without compensation
            // report a zero step or a [0,0] range -> nulls.
            val compStep = characteristics.get(
                CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP,
            )?.toDouble() ?: 0.0
            val compRange = characteristics.get(
                CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE,
            )
            val hasCompensation = compStep > 0.0 && compRange != null &&
                (compRange.lower != 0 || compRange.upper != 0)

            // Frame-rate ceilings (F3.2). The AE target ranges are what a
            // NORMAL capture session can sustain — the ceiling for
            // ApiResolutionConfig.fps. High-speed (slow-motion) rates live
            // in a separate table and need a constrained high-speed
            // session, which this plugin does not create; they are
            // reported so apps can distinguish "the device can't" from
            // "the plugin doesn't".
            val maxFps = characteristics.get(
                CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES,
            )?.maxOfOrNull { it.upper }
            val maxHighSpeedFps = characteristics.get(
                CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP,
            )?.highSpeedVideoFpsRanges?.maxOfOrNull { it.upper }

            cameras.add(
                ApiCameraDescription(
                    id = id,
                    lensDirection = lensDirection(facing),
                    sensorOrientation = orientation.toLong(),
                    maxFps = maxFps?.toLong(),
                    maxHighSpeedFps = maxHighSpeedFps?.toLong(),
                    minZoom = minZoom,
                    maxZoom = maxZoom,
                    minExposureOffset =
                        if (hasCompensation) compRange!!.lower * compStep else null,
                    maxExposureOffset =
                        if (hasCompensation) compRange!!.upper * compStep else null,
                    exposureOffsetStep = if (hasCompensation) compStep else null,
                    hasFlash = characteristics.get(
                        CameraCharacteristics.FLASH_INFO_AVAILABLE,
                    ) == true,
                )
            )

            // Determine max output size for this camera
            val configMap = characteristics.get(
                CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP
            )
            if (configMap != null) {
                val outputSizes = configMap.getOutputSizes(android.graphics.ImageFormat.JPEG)
                if (outputSizes != null) {
                    for (size in outputSizes) {
                        if (size.width.toLong() * size.height.toLong() >
                            maxSingleSize.width.toLong() * maxSingleSize.height.toLong()
                        ) {
                            maxSingleSize = size
                        }
                    }
                }
            }
        }

        // Check concurrent / dual-camera support (API 30+)
        var supportsDualCamera = false
        var maxDualResolution: ApiResolutionPreset? = null

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                val concurrentSets = cameraManager.concurrentCameraIds
                for (set in concurrentSets) {
                    if (set.size >= 2) {
                        var hasFront = false
                        var hasBack = false
                        for (id in set) {
                            val chars = cameraManager.getCameraCharacteristics(id)
                            when (chars.get(CameraCharacteristics.LENS_FACING)) {
                                CameraCharacteristics.LENS_FACING_FRONT -> hasFront = true
                                CameraCharacteristics.LENS_FACING_BACK -> hasBack = true
                            }
                        }
                        if (hasFront && hasBack) {
                            supportsDualCamera = true
                            maxDualResolution = ApiResolutionPreset.HD720
                            break
                        }
                    }
                }
            } catch (_: Exception) {
                // concurrentCameraIds may throw on some devices
            }
        }

        return ApiDeviceCapabilities(
            supportsDualCamera = supportsDualCamera,
            maxSingleResolution = resolutionPreset(maxSingleSize),
            maxDualResolution = maxDualResolution,
            cameras = cameras,
            supportsObjectDetection = objectDetectionAvailable(),
        )
    }

    /**
     * Whether model-backed object detection can run in this build.
     *
     * The honest answer on Android is whether the TFLite runtime resolves,
     * not whether the code path was compiled in: the symbols are bound with
     * `dlopen` at first use, so an app that omits `duet_media_detection`
     * compiles the same library and simply has no runtime to open.
     *
     * A capability query must never throw, and every failure mode here means
     * the same thing — no native analysis at all, so certainly no detection.
     * `UnsatisfiedLinkError` is a missing/mismatched
     * `libduet_media_native.so`; the two initializer errors are that library
     * failing `System.loadLibrary` in [NativeDetector]'s companion (first
     * touch, then every touch after).
     */
    private fun objectDetectionAvailable(): Boolean = try {
        NativeDetector.nObjectDetectionAvailable()
    } catch (_: UnsatisfiedLinkError) {
        false
    } catch (_: ExceptionInInitializerError) {
        false
    } catch (_: NoClassDefFoundError) {
        false
    }
}
