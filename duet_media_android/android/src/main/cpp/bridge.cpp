#include "bridge.h"
#include "detector_context.h"
#include "motion_detector.h"
#include "human_detector.h"

#ifdef GUARD_NEST_TFLITE
#include "object_detector.h"
#endif

#include <cstdio>
#include <new>

extern "C" {

FFI_PLUGIN_EXPORT DetectorContext* detector_create(void) {
    // Value-initialization zeroes every buffer and sets has_previous = false.
    return new (std::nothrow) DetectorContext();
}

FFI_PLUGIN_EXPORT void detector_destroy(DetectorContext* ctx) {
#ifdef GUARD_NEST_TFLITE
    object_detector_free(ctx);
#endif
    delete ctx;
}

FFI_PLUGIN_EXPORT const char* detector_last_error(const DetectorContext* ctx) {
    if (ctx == nullptr) return "";
    return ctx->last_error;
}

FFI_PLUGIN_EXPORT int32_t detector_object_detection_available(void) {
#ifdef GUARD_NEST_TFLITE
    return object_detector_available() ? 1 : 0;
#else
    // The configuration macOS ships: the object detector is not compiled in,
    // so the answer is a compile-time no.
    return 0;
#endif
}

FFI_PLUGIN_EXPORT int32_t detector_load_model(
    DetectorContext* ctx,
    const char* model_path,
    int32_t delegate_preference,
    int32_t num_threads
) {
    if (ctx == nullptr) return 0;
#ifdef GUARD_NEST_TFLITE
    return object_detector_load(
        ctx, model_path, delegate_preference, num_threads) ? 1 : 0;
#else
    (void)model_path; (void)delegate_preference; (void)num_threads;
    std::snprintf(ctx->last_error, sizeof(ctx->last_error),
                  "TFLite is not linked on this platform");
    return 0;
#endif
}

FFI_PLUGIN_EXPORT const char* detector_delegate_name(
    const DetectorContext* ctx
) {
    if (ctx == nullptr) return "none";
#ifdef GUARD_NEST_TFLITE
    return object_detector_delegate_name(ctx);
#else
    return "none";
#endif
}

FFI_PLUGIN_EXPORT int32_t detect_objects(
    DetectorContext* ctx,
    const uint8_t* y_plane,
    int32_t width,
    int32_t height,
    int32_t row_stride,
    float threshold,
    Detection* out,
    int32_t max_out
) {
    if (ctx == nullptr) return 0;
#ifdef GUARD_NEST_TFLITE
    return object_detector_run(
        ctx, y_plane, width, height, row_stride, threshold, out, max_out);
#else
    (void)y_plane; (void)width; (void)height; (void)row_stride;
    (void)threshold; (void)out; (void)max_out;
    return 0;
#endif
}

FFI_PLUGIN_EXPORT int32_t detect_objects_yuv(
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
    int32_t max_out
) {
    if (ctx == nullptr) return 0;
#ifdef GUARD_NEST_TFLITE
    return object_detector_run_yuv(
        ctx, y_plane, u_plane, v_plane, width, height,
        y_row_stride, uv_row_stride, uv_pixel_stride,
        threshold, out, max_out);
#else
    (void)y_plane; (void)u_plane; (void)v_plane;
    (void)width; (void)height;
    (void)y_row_stride; (void)uv_row_stride; (void)uv_pixel_stride;
    (void)threshold; (void)out; (void)max_out;
    return 0;
#endif
}

FFI_PLUGIN_EXPORT int32_t detect_objects_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t row_stride_bytes,
    float threshold,
    Detection* out,
    int32_t max_out
) {
    if (ctx == nullptr) return 0;
#ifdef GUARD_NEST_TFLITE
    return object_detector_run_bgra(
        ctx, bgra, width, height, row_stride_bytes, threshold, out, max_out);
#else
    (void)bgra; (void)width; (void)height; (void)row_stride_bytes;
    (void)threshold; (void)out; (void)max_out;
    return 0;
#endif
}

FFI_PLUGIN_EXPORT void detector_reset(DetectorContext* ctx) {
    motion_reset(ctx);
}

FFI_PLUGIN_EXPORT MotionResult detect_motion(
    DetectorContext* ctx,
    const uint8_t* y_plane,
    int32_t width,
    int32_t height,
    int32_t row_stride,
    float threshold,
    int32_t dead_zone
) {
    if (ctx == nullptr) {
        return MotionResult{};
    }
    return motion_detect(ctx, y_plane, width, height, row_stride,
                         threshold, dead_zone);
}

FFI_PLUGIN_EXPORT void detect_motion_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t bytes_per_row,
    float threshold,
    int32_t dead_zone,
    float* out
) {
    if (out == nullptr) {
        return;
    }
    float avg_luma = 0.0f;
    const MotionResult result = motion_detect_bgra(
        ctx, bgra, width, height, bytes_per_row,
        threshold, dead_zone, &avg_luma);
    out[0] = result.change_percentage;
    out[1] = (result.motion_detected != 0) ? 1.0f : 0.0f;
    out[2] = avg_luma;
}

FFI_PLUGIN_EXPORT HumanResult detect_human(
    DetectorContext* ctx,
    const uint8_t* grayscale,
    int32_t width,
    int32_t height,
    int32_t row_stride
) {
    if (ctx == nullptr) {
        return HumanResult{};
    }
    return human_detect(ctx, grayscale, width, height, row_stride);
}

FFI_PLUGIN_EXPORT HumanResult detect_human_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t bytes_per_row
) {
    return human_detect_bgra(ctx, bgra, width, height, bytes_per_row);
}

} // extern "C"
