#ifndef GUARD_NEST_NATIVE_BRIDGE_H
#define GUARD_NEST_NATIVE_BRIDGE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define FFI_PLUGIN_EXPORT __declspec(dllexport)
#else
#define FFI_PLUGIN_EXPORT __attribute__((visibility("default")))
#endif

// ---------------------------------------------------------------------------
// Detector context (per camera stream)
// ---------------------------------------------------------------------------

/// Opaque per-stream detector state. Create one per concurrent camera
/// stream so dual-camera analysis does not share frame-differencing state,
/// and so calls from different streams are not racing the same buffers.
typedef struct DetectorContext DetectorContext;

/// Allocates a zero-initialized detector context. Returns NULL on OOM.
FFI_PLUGIN_EXPORT DetectorContext* detector_create(void);

/// Frees a context created by detector_create(). NULL is a no-op.
///
/// Thread contract: detector_destroy() must NOT run concurrently with any
/// detect_* / detector_* call on the same context - the context is freed
/// in place, not reference-counted. Callers must sequence destruction after
/// every in-flight call on that context has returned.
FFI_PLUGIN_EXPORT void detector_destroy(DetectorContext* ctx);

/// Returns the human-readable message for the most recent failure on `ctx`,
/// or the empty string when the last fallible call succeeded. Set by
/// detector_load_model() (file unreadable, corrupt model, interpreter
/// create/allocate failure, unexpected input/output tensor signature) and by
/// the detect_objects* calls (inference failure).
///
/// Never returns NULL; a NULL `ctx` yields "". The returned pointer aliases
/// a buffer inside the context: it is overwritten by the next fallible call
/// and freed by detector_destroy(). The buffer is not synchronized - read it
/// from the same thread that made the failing call, before the next call on
/// this context.
FFI_PLUGIN_EXPORT const char* detector_last_error(const DetectorContext* ctx);

/// Clears the stored previous frame so the next detect_motion() call on
/// this context starts fresh (no motion reported on the first frame).
FFI_PLUGIN_EXPORT void detector_reset(DetectorContext* ctx);

// ---------------------------------------------------------------------------
// Motion detection
// ---------------------------------------------------------------------------

typedef struct {
    float change_percentage;   // 0.0-1.0
    int32_t motion_detected;   // 0 or 1
} MotionResult;

/// Detects motion by frame-differencing `y_plane` against the previous frame
/// stored in `ctx`.
///
/// `row_stride` is the number of bytes between the start of consecutive rows
/// in `y_plane`. Camera Y-planes are frequently padded so that
/// `row_stride > width`; pass the true stride (e.g. Image.Plane.rowStride on
/// Android). Pass `width` when the buffer is tightly packed.
///
/// `threshold` is the fraction (0.0-1.0) of the 160x120 analysis grid that
/// must change by more than `dead_zone` luma steps for motion to be
/// reported; the comparison is strict, so 0.0 reports any changed sample
/// and 1.0 never reports motion. NaN is treated as 0.05, and values outside
/// 0.0-1.0 are clamped to it.
FFI_PLUGIN_EXPORT MotionResult detect_motion(
    DetectorContext* ctx,
    const uint8_t* y_plane,
    int32_t width,
    int32_t height,
    int32_t row_stride,    // bytes per row; pass width if tightly packed
    float threshold,       // 0.0-1.0, default 0.05
    int32_t dead_zone      // pixel diff threshold, default 15
);

/// Detects motion directly from a 32-bit BGRA frame (e.g. an iOS
/// kCVPixelFormatType_32BGRA CVPixelBuffer), so callers never extract a
/// full-resolution grayscale copy. Luma is computed per sampled pixel with
/// the integer BT.601 weights (299 R + 587 G + 114 B) / 1000 - reading the
/// same B=0/G=1/R=2 channel order as detect_objects_bgra's swizzle - and fed
/// to the same fixed 160x120 analysis grid as detect_motion(), so results
/// from the two entry points are directly comparable and the per-frame cost
/// is constant regardless of capture resolution.
///
/// `bytes_per_row` is the byte stride between rows (e.g.
/// CVPixelBufferGetBytesPerRow), >= width*4; smaller values are clamped up.
///
/// Writes three floats into `out` (must point to at least 3 floats):
///   out[0] = change percentage, 0.0-1.0
///   out[1] = motion flag, 0.0 or 1.0
///   out[2] = average luminance of the sampled grid, 0.0 (black)-1.0 (white)
/// On a NULL/invalid frame or context all three are written as 0.
///
/// Fills the same per-context diff buffer as detect_motion(), so
/// detect_human_bgra() may follow on the same context and frame.
///
/// Thread contract: same as the other detect_* calls - per-stream contexts
/// are unsynchronized, so calls on one context must not run concurrently
/// (one capture queue per camera stream satisfies this).
FFI_PLUGIN_EXPORT void detect_motion_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t bytes_per_row,  // bytes per row; >= width*4
    float threshold,        // 0.0-1.0, default 0.05
    int32_t dead_zone,      // pixel diff threshold, default 15
    float* out              // [change_pct, motion_flag, avg_luma]
);

// ---------------------------------------------------------------------------
// Human detection (HOG-like heuristic)
// ---------------------------------------------------------------------------

typedef struct {
    int32_t human_detected;    // 0 or 1
    int32_t detection_count;   // number of human-shaped regions
    float confidence;          // 0.0-1.0
} HumanResult;

/// Detects human-shaped regions. Must be called after detect_motion() on the
/// same `ctx` and frame, since it reuses that context's motion diff buffer.
/// `row_stride` follows the same contract as detect_motion().
FFI_PLUGIN_EXPORT HumanResult detect_human(
    DetectorContext* ctx,
    const uint8_t* grayscale,
    int32_t width,
    int32_t height,
    int32_t row_stride
);

/// detect_human() on a 32-bit BGRA frame, after detect_motion_bgra() on the same
/// `ctx` and frame. Reads only the 160x120 samples it needs, so the caller makes
/// no grayscale copy. `bytes_per_row` follows detect_motion_bgra().
FFI_PLUGIN_EXPORT HumanResult detect_human_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t bytes_per_row
);

// ---------------------------------------------------------------------------
// Object detection (TensorFlow Lite, optional)
// ---------------------------------------------------------------------------

/// One detected object. Box coordinates are normalized to [0,1] relative to
/// the analyzed frame (ymin/xmin top-left, ymax/xmax bottom-right).
typedef struct {
    int32_t class_id;   // model class index (e.g. COCO: 0 == person)
    float score;        // 0.0-1.0
    float ymin;
    float xmin;
    float ymax;
    float xmax;
} Detection;

/// Looks up one function of the TensorFlow Lite C API by its exact name, or
/// returns null when the runtime does not have it.
typedef const void* (*DetectorRuntimeResolver)(const char* name);

/// Tells the detector where the TensorFlow Lite functions are. Needed on Apple
/// platforms, where the runtime is linked into the app and only the package that
/// brings it knows its functions. Call it once, before any other function that
/// uses a model. Android finds the runtime itself and ignores the call.
FFI_PLUGIN_EXPORT void detector_set_runtime_resolver(
    DetectorRuntimeResolver resolver
);

/// Whether model-backed object detection can run in this app on this device: 1
/// when the TensorFlow Lite runtime is there, 0 otherwise. The runtime comes with
/// the `duet_media_detection` package, and there is none for macOS.
FFI_PLUGIN_EXPORT int32_t detector_object_detection_available(void);

/// Loads a TFLite object-detection model into `ctx` from `model_path`.
/// Accepts uint8 (quantized) and float32 input models ([1,H,W,3]; float
/// inputs are fed (pixel - 127.5) / 127.5, the standard SSD/EfficientDet
/// float-export contract). Returns 1 on success, 0 on failure (including
/// when there is no TensorFlow Lite runtime). The swap is atomic: a
/// previously loaded model keeps running when the new load fails, so
/// callers may hot-swap mid-analysis.
/// `delegate_preference` picks the acceleration rung: 3 = plain CPU, any
/// other value = XNNPACK, then CPU when XNNPACK rejects the model.
/// The rung actually chosen is readable via detector_delegate_name().
/// `num_threads` caps the interpreter's thread pool: <= 0 auto-selects
/// 1 on Android and min(4, cores/2) (floor 2) elsewhere, and 1-8 pins it. Fewer threads is the
/// main lever against sustained heat - inference dominates this
/// pipeline's power draw, and dual mode runs two pools at once.
FFI_PLUGIN_EXPORT int32_t detector_load_model(
    DetectorContext* ctx,
    const char* model_path,
    int32_t delegate_preference,
    int32_t num_threads
);

/// Name of the delegate the loaded model runs on: "xnnpack" or "cpu";
/// "none" when no model is loaded (or there is no runtime).
/// Same buffer/threading contract as detector_last_error().
FFI_PLUGIN_EXPORT const char* detector_delegate_name(
    const DetectorContext* ctx
);

/// Tells the detector which clockwise turn in degrees makes the next frames
/// upright. The model then sees them upright. Boxes always refer to the frame
/// as it was passed in. Motion detection ignores the rotation.
FFI_PLUGIN_EXPORT void detector_set_rotation(
    DetectorContext* ctx,
    int32_t degrees
);

/// Runs object detection on a Y-plane (expanded to RGB and resized to the
/// model input internally). Writes up to `max_out` detections with
/// score >= threshold into `out`, returns the number written. Returns 0 if no
/// model is loaded. `row_stride` follows the detect_motion() contract.
///
/// Prefer detect_objects_yuv() when chroma planes are available - grayscale
/// input measurably lowers detection scores.
FFI_PLUGIN_EXPORT int32_t detect_objects(
    DetectorContext* ctx,
    const uint8_t* y_plane,
    int32_t width,
    int32_t height,
    int32_t row_stride,
    float threshold,
    Detection* out,
    int32_t max_out
);

/// Runs object detection on a full YUV 4:2:0 frame (e.g. Android
/// YUV_420_888). The YUV->RGB conversion happens during the resize to the
/// model input, so no full-frame RGB buffer is ever allocated.
///
/// `u_plane`/`v_plane` must share `uv_row_stride` and `uv_pixel_stride`
/// (guaranteed by YUV_420_888; pixel stride is 1 for planar, 2 for
/// semi-planar interleaved chroma).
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
);

/// Runs object detection on a 32-bit BGRA frame (e.g. an iOS
/// kCVPixelFormatType_32BGRA CVPixelBuffer). Channels are swizzled to RGB
/// while resizing to the model input. `row_stride_bytes` is the byte stride
/// between rows (CVPixelBufferGetBytesPerRow), >= width*4.
FFI_PLUGIN_EXPORT int32_t detect_objects_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t row_stride_bytes,
    float threshold,
    Detection* out,
    int32_t max_out
);

#ifdef __cplusplus
}
#endif

#endif // GUARD_NEST_NATIVE_BRIDGE_H
