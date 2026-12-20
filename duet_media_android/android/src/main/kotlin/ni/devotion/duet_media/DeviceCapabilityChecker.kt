package ni.devotion.duet_media

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.MediaRecorder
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

            // Frame-rate ceilings. The AE target ranges are what a
            // NORMAL capture session can sustain - the ceiling for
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
                    physicalCameraIds = physicalIdsOf(characteristics),
                )
            )

            // Photo sizes do not count: a camera often takes larger photos
            // than it can record.
            val configMap = characteristics.get(
                CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP
            )
            if (configMap != null) {
                val outputSizes = configMap.getOutputSizes(MediaRecorder::class.java)
                if (outputSizes != null) {
                    for (size in outputSizes) {
                        if (!VideoEncoders.accept(PixelSize(size.width, size.height))) continue
                        if (size.width.toLong() * size.height.toLong() >
                            maxSingleSize.width.toLong() * maxSingleSize.height.toLong()
                        ) {
                            maxSingleSize = size
                        }
                    }
                }
            }
        }

        // Concurrent camera support (API 30+). The full set list is
        // reported now, not just "is one of them a
        // front+back pair" - a device can allow {0,1} and {0,2} without
        // allowing {1,2}, and no app can reconstruct that from a bool.
        var supportsDualCamera = false
        var maxDualResolution: ApiResolutionPreset? = null
        val concurrentSets = mutableListOf<ApiConcurrentCameraSet>()
        var maxConcurrent = 1

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                for (set in concurrentCameras(context)) {
                    concurrentSets.add(ApiConcurrentCameraSet(cameraIds = set.toList()))
                    if (set.size > maxConcurrent) maxConcurrent = set.size

                    // The front+back pair is still called out separately:
                    // it is the combination THIS plugin's dual mode
                    // implements, which is narrower than "can run two".
                    if (!supportsDualCamera && set.size >= 2) {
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
                        }
                    }
                }
            } catch (_: Exception) {
                // concurrentCameraIds may throw on some devices; an
                // unanswerable question stays at the 1-camera floor
                // rather than becoming a guess.
            }
        }

        return ApiDeviceCapabilities(
            supportsDualCamera = supportsDualCamera,
            maxSingleResolution = resolutionPreset(maxSingleSize),
            maxDualResolution = maxDualResolution,
            cameras = cameras,
            supportsObjectDetection = objectDetectionAvailable(),
            // Floor of 1: an empty set list means "no concurrent
            // combinations", not "no cameras". A Galaxy Tab Active5 Pro
            // reports three cameras and an empty list.
            maxConcurrentCameras = maxConcurrent.toLong(),
            concurrentCameraSets = concurrentSets,
        )
    }

    /**
     * The physical sensors behind a logical multi-camera, or an empty
     * list when this camera is a single sensor.
     *
     * This is why a Pixel 7 Pro reports two cameras for four visible
     * lenses: five sensors sit behind logical id `0`. Reported so an app
     * can tell that apart from a device that genuinely has one back
     * camera - the ids themselves are not usable as a `cameraId` here.
     */
    private fun physicalIdsOf(
        characteristics: CameraCharacteristics,
    ): List<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return emptyList()
        val caps = characteristics.get(
            CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES,
        ) ?: return emptyList()
        val isLogical = caps.contains(
            CameraCharacteristics
                .REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA,
        )
        if (!isLogical) return emptyList()
        return try {
            characteristics.physicalCameraIds.toList()
        } catch (_: Exception) {
            emptyList()
        }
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
     * the same thing - no native analysis at all, so certainly no detection.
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
