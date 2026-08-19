package com.example.duet_media.example

import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.camera2.params.StreamConfigurationMap
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Roadmap N1: reports what the device's camera hardware actually allows,
 * so Part 4 (beyond two cameras) is planned against measurements rather
 * than assumptions.
 *
 * This lives in the example rather than the plugin on purpose. N1 is the
 * gate that decides whether the N-camera API in N3/N4 is worth
 * designing, and adding capability fields to the public API before that
 * question is answered would be the design-ahead-of-evidence mistake the
 * roadmap keeps rejecting.
 *
 * Three things dumpsys cannot answer, all of them in-process APIs:
 *
 *  - [CameraManager.getConcurrentCameraIds] — the FULL set list, not
 *    just "is there a front+back pair". The size of the largest set is
 *    the number that decides Part 4.
 *  - [CameraCharacteristics.getPhysicalCameraIds] — which app-visible
 *    cameras are logical multi-cameras hiding several sensors.
 *  - What resolutions those concurrent sets are actually guaranteed at
 *    (the CDD promises 720p, devices may allow more).
 */
object CameraTopologyProbe {

    fun probe(context: Context): String {
        val manager =
            context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val root = JSONObject()
        root.put("device", "${Build.MANUFACTURER} ${Build.MODEL}")
        root.put("apiLevel", Build.VERSION.SDK_INT)

        val ids = try {
            manager.cameraIdList
        } catch (e: Exception) {
            root.put("error", "cameraIdList: ${e.message}")
            return root.toString(2)
        }
        root.put("cameraIdList", JSONArray(ids.toList()))

        val cameras = JSONArray()
        for (id in ids) {
            cameras.put(describe(manager, id))
        }
        root.put("cameras", cameras)

        // The question Part 4 turns on. Sets of size > 2 are what would
        // make an N-camera session mean anything on Android.
        val sets = JSONArray()
        var maxSet = 0
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            try {
                for (set in manager.concurrentCameraIds) {
                    sets.put(JSONArray(set.toList()))
                    maxSet = maxOf(maxSet, set.size)
                }
            } catch (e: Exception) {
                root.put("concurrentError", "${e.javaClass.simpleName}: ${e.message}")
            }
        }
        root.put("concurrentCameraIds", sets)
        root.put("maxConcurrentCameras", maxSet)
        return root.toString(2)
    }

    private fun describe(manager: CameraManager, id: String): JSONObject {
        val o = JSONObject().put("id", id)
        val c = try {
            manager.getCameraCharacteristics(id)
        } catch (e: Exception) {
            return o.put("error", e.message)
        }

        o.put(
            "facing",
            when (c.get(CameraCharacteristics.LENS_FACING)) {
                CameraCharacteristics.LENS_FACING_BACK -> "back"
                CameraCharacteristics.LENS_FACING_FRONT -> "front"
                CameraCharacteristics.LENS_FACING_EXTERNAL -> "external"
                else -> "unknown"
            },
        )

        val caps = c.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES)
            ?: IntArray(0)
        val isLogical = caps.contains(
            CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA,
        )
        o.put("logicalMultiCamera", isLogical)

        // The physical sensors hidden behind a logical camera: the
        // difference between "3 cameras" and "3 sensors you can address".
        if (isLogical && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            o.put("physicalCameraIds", JSONArray(c.physicalCameraIds.toList()))
        } else {
            o.put("physicalCameraIds", JSONArray())
        }

        val map = c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        o.put("maxOutputSize", map?.let { largestJpeg(it) } ?: "?")
        o.put(
            "sensorOrientation",
            c.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: -1,
        )
        return o
    }

    private fun largestJpeg(map: StreamConfigurationMap): String {
        val sizes = map.getOutputSizes(android.graphics.ImageFormat.JPEG)
            ?: return "?"
        val best = sizes.maxByOrNull { it.width.toLong() * it.height } ?: return "?"
        return "${best.width}x${best.height}"
    }
}
