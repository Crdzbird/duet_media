#pragma once

#include "bridge.h"

// TensorFlow Lite object detector (EfficientDet-Lite style SSD post-process).
// Compiled only where GUARD_NEST_TFLITE is defined (Android NDK build today);
// the public ABI in bridge.h falls back to "unavailable" elsewhere.
//
// All state lives behind the DetectorContext's opaque `object_detector` slot,
// so each camera stream owns its own interpreter (interpreters are not
// thread-safe).

/// Whether the TFLite runtime this file was compiled against can actually
/// be reached. On Android the symbols are resolved with dlopen at first use
/// (see tflite_runtime.h), so this loads the runtime to find out — the
/// answer is "is libtensorflowlite_jni.so packaged in this app", i.e. did
/// the app depend on duet_media_detection. On Apple TensorFlowLiteC is a
/// static framework linked into the pod binary, so reaching this file at
/// all means the runtime is present.
bool object_detector_available();

/// Loads `model_path` into `ctx`. Returns true on success.
bool object_detector_load(DetectorContext* ctx, const char* model_path,
                          int32_t delegate_preference,
                          int32_t requested_threads);
const char* object_detector_delegate_name(const DetectorContext* ctx);

/// Runs detection on a Y-plane (expanded to RGB internally, resized to the
/// model input). Writes up to `max_out` detections (score >= threshold) into
/// `out` and returns the count. Returns 0 if no model is loaded.
int32_t object_detector_run(
    DetectorContext* ctx,
    const uint8_t* y_plane,
    int32_t width,
    int32_t height,
    int32_t row_stride,
    float threshold,
    Detection* out,
    int32_t max_out);

/// Runs detection on a full YUV 4:2:0 frame, converting to RGB while
/// resizing to the model input (no full-frame RGB buffer). See
/// detect_objects_yuv() in bridge.h for the plane/stride contract.
int32_t object_detector_run_yuv(
    DetectorContext* ctx,
    const uint8_t* y_plane,
    const uint8_t* u_plane,
    const uint8_t* v_plane,
    int32_t width,
    int32_t height,
    int32_t y_row_stride,
    int32_t uv_row_stride,
    int32_t uv_pixel_stride,
    float threshold,
    Detection* out,
    int32_t max_out);

/// Runs detection on a 32-bit BGRA frame, swizzling to RGB while resizing to
/// the model input. `row_stride_bytes` >= width*4.
int32_t object_detector_run_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t row_stride_bytes,
    float threshold,
    Detection* out,
    int32_t max_out);

/// Releases the interpreter/model held by `ctx` (if any).
void object_detector_free(DetectorContext* ctx);
