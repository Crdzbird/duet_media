#include "object_detector.h"
#include "detector_context.h"

#if defined(__APPLE__)
// iOS links against the TensorFlowLiteC pod, whose umbrella header re-exports
// the C API *and* xnnpack_delegate.h (verified on pod 2.17.0, which also
// exports the TfLiteXNNPackDelegate* symbols), so the typed delegate API is
// available directly.
#include <TensorFlowLiteC/TensorFlowLiteC.h>
#define GN_XNNPACK_HEADER 1
#else
#include "tensorflow/lite/core/c/c_api.h"
#if defined(__has_include) && \
    __has_include("tensorflow/lite/delegates/xnnpack/xnnpack_delegate.h")
#include "tensorflow/lite/delegates/xnnpack/xnnpack_delegate.h"
#define GN_XNNPACK_HEADER 1
#else
// The vendored Android headers do not ship xnnpack_delegate.h, but the
// prebuilt libtensorflowlite_jni.so (2.16.1) exports the symbols. Resolve
// them at runtime via dlsym so the build never depends on the header and
// still works against a .so built without XNNPACK.
#include <dlfcn.h>
#define GN_XNNPACK_HEADER 0
#endif
#endif

#include <algorithm>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <new>
#include <thread>
#include <vector>

namespace {

/// Letterbox geometry: the source frame is scaled by
/// min(input_w/src_w, input_h/src_h), centered on the model input, and the
/// margins are filled with the conventional gray (114). Detections come back
/// normalized to the letterboxed input, so run_and_parse() inverts this
/// mapping before boxes are returned.
struct Letterbox {
    int32_t x0 = 0;  // left padding, input pixels
    int32_t y0 = 0;  // top padding, input pixels
    int32_t w = 0;   // scaled content width, input pixels
    int32_t h = 0;   // scaled content height, input pixels
};

struct TfState {
    TfLiteModel* model = nullptr;
    TfLiteInterpreterOptions* options = nullptr;
    TfLiteInterpreter* interpreter = nullptr;
    // Input geometry read from the model at load time ([1,H,W,3] uint8), so
    // any EfficientDet-Lite variant (lite0 = 320, lite2 = 448, ...) works.
    int32_t input_w = 0;
    int32_t input_h = 0;
    // TFLite_Detection_PostProcess output indices, validated once at load:
    // boxes [1,N,4], classes [1,N], scores [1,N], count [1].
    int32_t boxes_idx = 0;
    int32_t classes_idx = 0;
    int32_t scores_idx = 0;
    int32_t count_idx = 0;
    // XNNPACK delegate (nullptr when unavailable). The deleter is stored as a
    // pointer because on platforms without the delegate header it is resolved
    // via dlsym at load time. The delegate must outlive the interpreter.
    TfLiteDelegate* xnnpack = nullptr;
    void (*xnnpack_delete)(TfLiteDelegate*) = nullptr;
    // Letterbox geometry of the most recent frame (see compute_letterbox).
    // Tap tables are cached across frames: camera dimensions are fixed for a
    // session, so rebuilding ~1.3k entries of float math per frame is pure
    // waste. Each table remembers the (src, dst, pixel-stride) key it was
    // built with — the pixel stride is baked into the taps, so a key change
    // (e.g. switching the Y path for the BGRA path) forces a rebuild rather
    // than double-multiplying the baked stride.
    struct AxisTap {
        int32_t i0;
        int32_t i1;
        int32_t f;  // Q8 weight of i1; (256 - f) is the weight of i0
    };
    struct TapTable {
        std::vector<AxisTap> taps;
        int32_t src = -1;
        int32_t dst = -1;
        int32_t pixel_stride = -1;
    };
    TapTable taps_x, taps_y;    // luma / RGB axes
    TapTable taps_cx, taps_cy;  // chroma axes (YUV path)
};

constexpr uint8_t kPadGray = 114;

Letterbox compute_letterbox(
    int32_t src_w, int32_t src_h, int32_t in_w, int32_t in_h) {
    const float scale = std::min(static_cast<float>(in_w) / src_w,
                                 static_cast<float>(in_h) / src_h);
    Letterbox lb;
    lb.w = std::min(in_w, std::max<int32_t>(
        1, static_cast<int32_t>(src_w * scale + 0.5f)));
    lb.h = std::min(in_h, std::max<int32_t>(
        1, static_cast<int32_t>(src_h * scale + 0.5f)));
    lb.x0 = (in_w - lb.w) / 2;
    lb.y0 = (in_h - lb.h) / 2;
    return lb;
}

/// Precomputes one axis of a bilinear resample: each destination index maps
/// to two source taps and a Q8 blend weight, using the center-aligned mapping
/// src = (dst + 0.5) * src_size / dst_size - 0.5 (clamped at the borders).
/// `pixel_stride` is baked into the tap indices (1 for planar bytes, 2 for
/// semi-planar chroma, 4 for BGRA pixels).
///
/// Cached: rebuilt only when (src, dst, pixel_stride) differ from what the
/// table already holds — camera dimensions are fixed for a session, so this
/// runs once, not per frame.
void build_axis_taps(int32_t src_size, int32_t dst_size,
                     int32_t pixel_stride, TfState::TapTable& table) {
    if (table.src == src_size && table.dst == dst_size &&
        table.pixel_stride == pixel_stride) {
        return;
    }
    table.taps.resize(static_cast<size_t>(dst_size));
    const float step = static_cast<float>(src_size) / dst_size;
    for (int32_t d = 0; d < dst_size; ++d) {
        float s = (d + 0.5f) * step - 0.5f;
        if (s < 0.0f) s = 0.0f;
        int32_t i0 = static_cast<int32_t>(s);
        if (i0 > src_size - 1) i0 = src_size - 1;
        const int32_t i1 = std::min(i0 + 1, src_size - 1);
        int32_t f = static_cast<int32_t>((s - i0) * 256.0f + 0.5f);
        f = std::min(256, std::max(0, f));
        table.taps[static_cast<size_t>(d)] = {
            i0 * pixel_stride, i1 * pixel_stride, f};
    }
    table.src = src_size;
    table.dst = dst_size;
    table.pixel_stride = pixel_stride;
}

/// Fills only the letterbox margins of the RGB input buffer with pad gray.
/// The content region [x0,x0+w) x [y0,y0+h) is fully overwritten by the
/// resample loops every frame, so filling it here would be wasted work —
/// on a 16:9 frame into a square input that skips ~56% of the buffer.
void fill_letterbox_margins(
    uint8_t* dst, int32_t in_w, int32_t in_h, const Letterbox& lb) {
    // Top margin rows.
    std::memset(dst, kPadGray, static_cast<size_t>(lb.y0) * in_w * 3);
    // Bottom margin rows.
    const int32_t bottom = lb.y0 + lb.h;
    std::memset(dst + static_cast<size_t>(bottom) * in_w * 3, kPadGray,
                static_cast<size_t>(in_h - bottom) * in_w * 3);
    // Left/right margin columns of each content row.
    const int32_t right = lb.x0 + lb.w;
    for (int32_t y = lb.y0; y < bottom; ++y) {
        uint8_t* row = dst + static_cast<size_t>(y) * in_w * 3;
        std::memset(row, kPadGray, static_cast<size_t>(lb.x0) * 3);
        std::memset(row + static_cast<size_t>(right) * 3, kPadGray,
                    static_cast<size_t>(in_w - right) * 3);
    }
}


/// 2x2 bilinear blend of four uint8 taps with Q8 weights (fx blends toward
/// the right column, fy toward the bottom row), rounded to nearest. Integer
/// math throughout: max intermediate is 256*256*255 < 2^31.
inline int32_t bilerp(int32_t p00, int32_t p01, int32_t p10, int32_t p11,
                      int32_t fx, int32_t fy) {
    const int32_t top = (256 - fx) * p00 + fx * p01;
    const int32_t bot = (256 - fx) * p10 + fx * p11;
    return ((256 - fy) * top + fy * bot + (1 << 15)) >> 16;
}

inline float clamp01(float v) {
    return v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v);
}

/// printf-style write into ctx->last_error (truncated to the buffer size).
/// Read back via detector_last_error() from the same thread.
void set_error(DetectorContext* ctx, const char* fmt, ...) {
    va_list args;
    va_start(args, fmt);
    std::vsnprintf(ctx->last_error, sizeof(ctx->last_error), fmt, args);
    va_end(args);
}

void destroy(TfState* st) {
    if (st == nullptr) return;
    if (st->interpreter) TfLiteInterpreterDelete(st->interpreter);
    if (st->options) TfLiteInterpreterOptionsDelete(st->options);
    // The delegate must only be destroyed after the interpreter using it.
    if (st->xnnpack && st->xnnpack_delete) st->xnnpack_delete(st->xnnpack);
    if (st->model) TfLiteModelDelete(st->model);
    delete st;
}

inline uint8_t clamp_u8(int32_t v) {
    return static_cast<uint8_t>(v < 0 ? 0 : (v > 255 ? 255 : v));
}

/// Returns the model's input buffer, written in place by the resample loops
/// (saves the 300 KB TfLiteTensorCopyFromBuffer memcpy per frame). Fetched
/// per frame rather than cached — the pointer is stable after
/// AllocateTensors, but re-fetching costs nothing and survives any future
/// re-allocation. nullptr on failure (recorded in ctx->last_error).
uint8_t* input_buffer(DetectorContext* ctx) {
    auto* st = static_cast<TfState*>(ctx->object_detector);
    TfLiteTensor* input = TfLiteInterpreterGetInputTensor(st->interpreter, 0);
    void* data = input ? TfLiteTensorData(input) : nullptr;
    if (data == nullptr) {
        set_error(ctx, "input tensor buffer unavailable");
    }
    return static_cast<uint8_t*>(data);
}

/// Invokes the interpreter (the entry points have already resampled the
/// frame directly into the input tensor) and parses the SSD post-process
/// outputs into `out`. Shared by the grayscale, YUV and BGRA entry points.
/// Output tensors are bound by the indices validated at load time, so a
/// person-only scene (all class ids 0.0) cannot be mistaken for scores.
/// `lb` is the letterbox geometry the frame was placed with: the model's
/// boxes are normalized to the letterboxed input, so they are un-letterboxed
/// here back to coordinates normalized to the original frame.
int32_t run_and_parse(
    DetectorContext* ctx, const Letterbox& lb, float threshold,
    Detection* out, int32_t max_out) {
    auto* st = static_cast<TfState*>(ctx->object_detector);
    // A NaN threshold would compare false against every score and pass
    // everything (including stale slots); sanitize to [0,1].
    if (!(threshold >= 0.0f)) threshold = 0.0f;
    if (threshold > 1.0f) threshold = 1.0f;

    if (TfLiteInterpreterInvoke(st->interpreter) != kTfLiteOk) {
        set_error(ctx, "TfLiteInterpreterInvoke failed");
        return 0;
    }

    const TfLiteTensor* boxes =
        TfLiteInterpreterGetOutputTensor(st->interpreter, st->boxes_idx);
    const TfLiteTensor* classes_t =
        TfLiteInterpreterGetOutputTensor(st->interpreter, st->classes_idx);
    const TfLiteTensor* scores_t =
        TfLiteInterpreterGetOutputTensor(st->interpreter, st->scores_idx);
    const TfLiteTensor* count_t =
        TfLiteInterpreterGetOutputTensor(st->interpreter, st->count_idx);
    if (boxes == nullptr || classes_t == nullptr || scores_t == nullptr ||
        count_t == nullptr) {
        set_error(ctx, "output tensors unavailable at inference time");
        return 0;
    }

    const auto* boxes_d = static_cast<const float*>(TfLiteTensorData(boxes));
    const auto* classes = static_cast<const float*>(TfLiteTensorData(classes_t));
    const auto* scores = static_cast<const float*>(TfLiteTensorData(scores_t));
    const auto* count_d = static_cast<const float*>(TfLiteTensorData(count_t));
    int32_t num = TfLiteTensorDim(boxes, 1);
    if (boxes_d == nullptr || classes == nullptr || scores == nullptr ||
        count_d == nullptr || num <= 0) {
        set_error(ctx, "output tensor data unavailable at inference time");
        return 0;
    }
    // TFLite_Detection_PostProcess only guarantees the first `count` slots;
    // the rest is stale arena memory from previous invocations. Without this
    // clamp a low threshold can resurrect prior-frame boxes as phantom
    // detections.
    const int32_t valid = static_cast<int32_t>(count_d[0]);
    if (valid >= 0 && valid < num) num = valid;

    // Inverse letterbox transform: model coords are normalized over the full
    // input (in_w x in_h); the original frame occupies [x0, x0+w) x [y0, y0+h)
    // of it. orig = (model * input_size - pad) / content_size, clamped to
    // [0,1] so padding-only hits cannot produce out-of-frame boxes.
    const float in_w = static_cast<float>(st->input_w);
    const float in_h = static_cast<float>(st->input_h);
    const float pad_x = static_cast<float>(lb.x0);
    const float pad_y = static_cast<float>(lb.y0);
    const float inv_w = 1.0f / static_cast<float>(lb.w);
    const float inv_h = 1.0f / static_cast<float>(lb.h);

    int32_t written = 0;
    for (int32_t i = 0; i < num && written < max_out; ++i) {
        if (scores[i] < threshold) continue;
        Detection& d = out[written++];
        d.class_id = static_cast<int32_t>(classes[i]);
        d.score = scores[i];
        d.ymin = clamp01((boxes_d[i * 4 + 0] * in_h - pad_y) * inv_h);
        d.xmin = clamp01((boxes_d[i * 4 + 1] * in_w - pad_x) * inv_w);
        d.ymax = clamp01((boxes_d[i * 4 + 2] * in_h - pad_y) * inv_h);
        d.xmax = clamp01((boxes_d[i * 4 + 3] * in_w - pad_x) * inv_w);
    }
    return written;
}

}  // namespace

bool object_detector_load(DetectorContext* ctx, const char* model_path) {
    if (ctx == nullptr || model_path == nullptr) return false;
    object_detector_free(ctx);
    ctx->last_error[0] = '\0';

    // Probe readability first so callers can tell a missing/unreadable file
    // apart from a corrupt flatbuffer.
    std::FILE* probe = std::fopen(model_path, "rb");
    if (probe == nullptr) {
        set_error(ctx, "model file unreadable: %s", model_path);
        return false;
    }
    std::fclose(probe);

    auto* st = new (std::nothrow) TfState();
    if (st == nullptr) {
        set_error(ctx, "out of memory allocating detector state");
        return false;
    }

    st->model = TfLiteModelCreateFromFile(model_path);
    if (st->model == nullptr) {
        set_error(ctx, "TfLiteModelCreateFromFile failed (corrupt or "
                       "unsupported model): %s", model_path);
        destroy(st);
        return false;
    }
    // Thread policy: min(4, hardware_concurrency / 2) but at least 2. Half
    // the cores keeps the camera/encoder pipelines responsive on big.LITTLE
    // phones, the cap of 4 avoids diminishing returns on big-core counts, and
    // the floor of 2 (also the fallback when hardware_concurrency() returns
    // 0) preserves the previous behavior on small devices.
    const unsigned hc = std::thread::hardware_concurrency();
    const int32_t num_threads = static_cast<int32_t>(
        std::min(4u, std::max(2u, hc / 2u)));

    st->options = TfLiteInterpreterOptionsCreate();
    TfLiteInterpreterOptionsSetNumThreads(st->options, num_threads);

    // XNNPACK delegate. Where the typed header is available (iOS pod >= 2.x;
    // any vendored copy of xnnpack_delegate.h) it is used directly with
    // explicit options. Otherwise (Android: the vendored headers ship no
    // xnnpack_delegate.h even though libtensorflowlite_jni.so exports the
    // symbols) the entry points are resolved at runtime with dlsym and the
    // delegate is created with nullptr options, which the API documents as
    // "use defaults" — TfLiteXNNPackDelegateOptionsDefault() cannot be called
    // through dlsym because it returns a struct by value whose size varies
    // across TFLite versions. Failure at any step degrades gracefully to the
    // plain CPU interpreter.
#if GN_XNNPACK_HEADER
    {
        TfLiteXNNPackDelegateOptions xo = TfLiteXNNPackDelegateOptionsDefault();
        xo.num_threads = num_threads;
        // The models on this path are uint8-quantized; make sure quantized
        // inference is delegated even if the defaults omit it.
        xo.flags |= TFLITE_XNNPACK_DELEGATE_FLAG_QS8 |
                    TFLITE_XNNPACK_DELEGATE_FLAG_QU8;
        st->xnnpack = TfLiteXNNPackDelegateCreate(&xo);
        st->xnnpack_delete = &TfLiteXNNPackDelegateDelete;
    }
#else
    {
        using XnnCreateFn = TfLiteDelegate* (*)(const void*);
        using XnnDeleteFn = void (*)(TfLiteDelegate*);
        auto create_fn = reinterpret_cast<XnnCreateFn>(
            dlsym(RTLD_DEFAULT, "TfLiteXNNPackDelegateCreate"));
        auto delete_fn = reinterpret_cast<XnnDeleteFn>(
            dlsym(RTLD_DEFAULT, "TfLiteXNNPackDelegateDelete"));
        if (create_fn != nullptr && delete_fn != nullptr) {
            st->xnnpack = create_fn(nullptr);
            st->xnnpack_delete = delete_fn;
        }
    }
#endif
    if (st->xnnpack != nullptr) {
        TfLiteInterpreterOptionsAddDelegate(st->options, st->xnnpack);
    }

    st->interpreter = TfLiteInterpreterCreate(st->model, st->options);
    if (st->interpreter == nullptr && st->xnnpack != nullptr) {
        // The delegate rejected the graph outright; retry on plain CPU.
        st->xnnpack_delete(st->xnnpack);
        st->xnnpack = nullptr;
        st->xnnpack_delete = nullptr;
        TfLiteInterpreterOptionsDelete(st->options);
        st->options = TfLiteInterpreterOptionsCreate();
        TfLiteInterpreterOptionsSetNumThreads(st->options, num_threads);
        st->interpreter = TfLiteInterpreterCreate(st->model, st->options);
    }
    if (st->interpreter == nullptr) {
        set_error(ctx, "TfLiteInterpreterCreate failed");
        destroy(st);
        return false;
    }
    if (TfLiteInterpreterAllocateTensors(st->interpreter) != kTfLiteOk) {
        set_error(ctx, "TfLiteInterpreterAllocateTensors failed");
        destroy(st);
        return false;
    }

    // Read the input geometry from the model instead of assuming 320x320, so
    // larger variants (e.g. EfficientDet-Lite2 at 448) load and run. The
    // resize paths only handle uint8 [1,H,W,3], so reject anything else.
    const TfLiteTensor* in_t =
        TfLiteInterpreterGetInputTensor(st->interpreter, 0);
    if (in_t == nullptr || TfLiteTensorNumDims(in_t) != 4 ||
        TfLiteTensorDim(in_t, 0) != 1 || TfLiteTensorDim(in_t, 3) != 3 ||
        TfLiteTensorDim(in_t, 1) <= 0 || TfLiteTensorDim(in_t, 2) <= 0) {
        set_error(ctx, "input tensor is not [1,H,W,3]");
        destroy(st);
        return false;
    }
    if (TfLiteTensorType(in_t) != kTfLiteUInt8) {
        set_error(ctx, "input tensor type %d is not uint8 (quantized models "
                       "only)", static_cast<int>(TfLiteTensorType(in_t)));
        destroy(st);
        return false;
    }
    st->input_h = TfLiteTensorDim(in_t, 1);
    st->input_w = TfLiteTensorDim(in_t, 2);

    // TFLite_Detection_PostProcess emits exactly 4 outputs in fixed order:
    // 0 = boxes [1,N,4], 1 = classes [1,N], 2 = scores [1,N], 3 = count [1].
    // Validate the signature once here so inference can bind by index
    // (shape-sniffing at run time misfires when classes are all 0.0).
    const int32_t n_out =
        TfLiteInterpreterGetOutputTensorCount(st->interpreter);
    if (n_out != 4) {
        set_error(ctx, "unexpected output tensor count %d (expected 4: "
                       "boxes, classes, scores, count)", n_out);
        destroy(st);
        return false;
    }
    const TfLiteTensor* boxes =
        TfLiteInterpreterGetOutputTensor(st->interpreter, 0);
    const TfLiteTensor* classes =
        TfLiteInterpreterGetOutputTensor(st->interpreter, 1);
    const TfLiteTensor* scores =
        TfLiteInterpreterGetOutputTensor(st->interpreter, 2);
    const TfLiteTensor* count =
        TfLiteInterpreterGetOutputTensor(st->interpreter, 3);
    if (boxes == nullptr || TfLiteTensorType(boxes) != kTfLiteFloat32 ||
        TfLiteTensorNumDims(boxes) != 3 || TfLiteTensorDim(boxes, 0) != 1 ||
        TfLiteTensorDim(boxes, 1) <= 0 || TfLiteTensorDim(boxes, 2) != 4) {
        set_error(ctx, "output 0 is not a [1,N,4] float32 boxes tensor");
        destroy(st);
        return false;
    }
    const int32_t num = TfLiteTensorDim(boxes, 1);
    if (classes == nullptr || TfLiteTensorType(classes) != kTfLiteFloat32 ||
        TfLiteTensorNumDims(classes) != 2 ||
        TfLiteTensorDim(classes, 0) != 1 ||
        TfLiteTensorDim(classes, 1) != num) {
        set_error(ctx, "output 1 is not a [1,N] float32 classes tensor");
        destroy(st);
        return false;
    }
    if (scores == nullptr || TfLiteTensorType(scores) != kTfLiteFloat32 ||
        TfLiteTensorNumDims(scores) != 2 ||
        TfLiteTensorDim(scores, 0) != 1 ||
        TfLiteTensorDim(scores, 1) != num) {
        set_error(ctx, "output 2 is not a [1,N] float32 scores tensor");
        destroy(st);
        return false;
    }
    if (count == nullptr || TfLiteTensorType(count) != kTfLiteFloat32 ||
        TfLiteTensorNumDims(count) != 1 || TfLiteTensorDim(count, 0) != 1) {
        set_error(ctx, "output 3 is not a [1] float32 count tensor");
        destroy(st);
        return false;
    }
    st->boxes_idx = 0;
    st->classes_idx = 1;
    st->scores_idx = 2;
    st->count_idx = 3;

    ctx->object_detector = st;
    return true;
}

void object_detector_free(DetectorContext* ctx) {
    if (ctx == nullptr || ctx->object_detector == nullptr) return;
    destroy(static_cast<TfState*>(ctx->object_detector));
    ctx->object_detector = nullptr;
}

int32_t object_detector_run(
    DetectorContext* ctx,
    const uint8_t* y_plane,
    int32_t width,
    int32_t height,
    int32_t row_stride,
    float threshold,
    Detection* out,
    int32_t max_out) {
    if (ctx == nullptr || ctx->object_detector == nullptr ||
        y_plane == nullptr || out == nullptr || max_out <= 0 ||
        width <= 0 || height <= 0) {
        return 0;
    }
    if (row_stride < width) row_stride = width;

    auto* st = static_cast<TfState*>(ctx->object_detector);
    const int32_t in_w = st->input_w;
    const int32_t in_h = st->input_h;

    // Letterboxed bilinear resize of the Y-plane into the model input,
    // expanding the single luminance channel to R=G=B (chroma unavailable on
    // this path). Margins are gray (114); aspect ratio is preserved.
    ctx->last_error[0] = '\0';
    const Letterbox lb = compute_letterbox(width, height, in_w, in_h);
    build_axis_taps(width, lb.w, 1, st->taps_x);
    build_axis_taps(height, lb.h, 1, st->taps_y);

    uint8_t* in = input_buffer(ctx);
    if (in == nullptr) return 0;
    fill_letterbox_margins(in, in_w, in_h, lb);
    for (int32_t y = 0; y < lb.h; ++y) {
        const TfState::AxisTap ty = st->taps_y.taps[y];
        const uint8_t* r0 = y_plane + ty.i0 * row_stride;
        const uint8_t* r1 = y_plane + ty.i1 * row_stride;
        uint8_t* dst = in + ((lb.y0 + y) * in_w + lb.x0) * 3;
        for (int32_t x = 0; x < lb.w; ++x) {
            const TfState::AxisTap tx = st->taps_x.taps[x];
            const uint8_t v = static_cast<uint8_t>(bilerp(
                r0[tx.i0], r0[tx.i1], r1[tx.i0], r1[tx.i1], tx.f, ty.f));
            dst[0] = v;
            dst[1] = v;
            dst[2] = v;
            dst += 3;
        }
    }

    return run_and_parse(ctx, lb, threshold, out, max_out);
}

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
    int32_t max_out) {
    if (ctx == nullptr || ctx->object_detector == nullptr ||
        y_plane == nullptr || u_plane == nullptr || v_plane == nullptr ||
        out == nullptr || max_out <= 0 || width <= 0 || height <= 0) {
        return 0;
    }
    if (y_row_stride < width) y_row_stride = width;
    if (uv_pixel_stride < 1) uv_pixel_stride = 1;
    // An undersized chroma row stride would index before/past the plane;
    // clamp to the tightest legal packing (chroma_w * pixel_stride).
    const int32_t min_uv_stride =
        std::max(1, width / 2) * uv_pixel_stride;
    if (uv_row_stride < min_uv_stride) uv_row_stride = min_uv_stride;

    auto* st = static_cast<TfState*>(ctx->object_detector);
    const int32_t in_w = st->input_w;
    const int32_t in_h = st->input_h;

    // Letterboxed bilinear resize with BT.601 YUV->RGB. Strategy is
    // interpolate-then-convert: Y is bilinearly sampled on the full-res luma
    // plane, U and V are bilinearly sampled on the half-res chroma planes
    // (each with its own tap table mapped onto the same destination grid),
    // and one YUV->RGB conversion runs per output pixel. Chroma taps are
    // clamped to the plane so the last (possibly unpadded) chroma row/column
    // is never overrun.
    ctx->last_error[0] = '\0';
    const Letterbox lb = compute_letterbox(width, height, in_w, in_h);
    const int32_t chroma_w = std::max(1, width / 2);
    const int32_t chroma_h = std::max(1, height / 2);
    build_axis_taps(width, lb.w, 1, st->taps_x);
    build_axis_taps(height, lb.h, 1, st->taps_y);
    // The chroma pixel stride is baked into the horizontal taps by the
    // (cached) builder.
    build_axis_taps(chroma_w, lb.w, uv_pixel_stride, st->taps_cx);
    build_axis_taps(chroma_h, lb.h, 1, st->taps_cy);

    uint8_t* in = input_buffer(ctx);
    if (in == nullptr) return 0;
    fill_letterbox_margins(in, in_w, in_h, lb);
    for (int32_t y = 0; y < lb.h; ++y) {
        const TfState::AxisTap ty = st->taps_y.taps[y];
        const TfState::AxisTap tcy = st->taps_cy.taps[y];
        const uint8_t* y0r = y_plane + ty.i0 * y_row_stride;
        const uint8_t* y1r = y_plane + ty.i1 * y_row_stride;
        const uint8_t* u0r = u_plane + tcy.i0 * uv_row_stride;
        const uint8_t* u1r = u_plane + tcy.i1 * uv_row_stride;
        const uint8_t* v0r = v_plane + tcy.i0 * uv_row_stride;
        const uint8_t* v1r = v_plane + tcy.i1 * uv_row_stride;
        uint8_t* dst = in + ((lb.y0 + y) * in_w + lb.x0) * 3;
        for (int32_t x = 0; x < lb.w; ++x) {
            const TfState::AxisTap tx = st->taps_x.taps[x];
            const TfState::AxisTap tcx = st->taps_cx.taps[x];
            const int32_t Y = bilerp(
                y0r[tx.i0], y0r[tx.i1], y1r[tx.i0], y1r[tx.i1], tx.f, ty.f);
            const int32_t U = bilerp(
                u0r[tcx.i0], u0r[tcx.i1], u1r[tcx.i0], u1r[tcx.i1],
                tcx.f, tcy.f) - 128;
            const int32_t V = bilerp(
                v0r[tcx.i0], v0r[tcx.i1], v1r[tcx.i0], v1r[tcx.i1],
                tcx.f, tcy.f) - 128;
            // BT.601 integer approximation (x1024 fixed point).
            dst[0] = clamp_u8(Y + ((1436 * V) >> 10));
            dst[1] = clamp_u8(Y - ((352 * U + 731 * V) >> 10));
            dst[2] = clamp_u8(Y + ((1815 * U) >> 10));
            dst += 3;
        }
    }

    return run_and_parse(ctx, lb, threshold, out, max_out);
}

int32_t object_detector_run_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t row_stride_bytes,
    float threshold,
    Detection* out,
    int32_t max_out) {
    if (ctx == nullptr || ctx->object_detector == nullptr ||
        bgra == nullptr || out == nullptr || max_out <= 0 ||
        width <= 0 || height <= 0) {
        return 0;
    }
    if (row_stride_bytes < width * 4) row_stride_bytes = width * 4;

    auto* st = static_cast<TfState*>(ctx->object_detector);
    const int32_t in_w = st->input_w;
    const int32_t in_h = st->input_h;

    // Letterboxed bilinear resize with BGRA -> RGB channel swizzle, each of
    // R/G/B interpolated independently over the same 2x2 taps. The 4-byte
    // pixel stride is baked into the horizontal taps by the (cached)
    // builder — the stride is part of the cache key, so alternating with
    // the Y/YUV paths on the same context rebuilds instead of re-baking.
    ctx->last_error[0] = '\0';
    const Letterbox lb = compute_letterbox(width, height, in_w, in_h);
    build_axis_taps(width, lb.w, 4, st->taps_x);
    build_axis_taps(height, lb.h, 1, st->taps_y);

    uint8_t* in = input_buffer(ctx);
    if (in == nullptr) return 0;
    fill_letterbox_margins(in, in_w, in_h, lb);
    for (int32_t y = 0; y < lb.h; ++y) {
        const TfState::AxisTap ty = st->taps_y.taps[y];
        const uint8_t* r0 = bgra + ty.i0 * row_stride_bytes;
        const uint8_t* r1 = bgra + ty.i1 * row_stride_bytes;
        uint8_t* dst = in + ((lb.y0 + y) * in_w + lb.x0) * 3;
        for (int32_t x = 0; x < lb.w; ++x) {
            const TfState::AxisTap tx = st->taps_x.taps[x];
            dst[0] = static_cast<uint8_t>(bilerp(  // R
                r0[tx.i0 + 2], r0[tx.i1 + 2],
                r1[tx.i0 + 2], r1[tx.i1 + 2], tx.f, ty.f));
            dst[1] = static_cast<uint8_t>(bilerp(  // G
                r0[tx.i0 + 1], r0[tx.i1 + 1],
                r1[tx.i0 + 1], r1[tx.i1 + 1], tx.f, ty.f));
            dst[2] = static_cast<uint8_t>(bilerp(  // B
                r0[tx.i0], r0[tx.i1],
                r1[tx.i0], r1[tx.i1], tx.f, ty.f));
            dst += 3;
        }
    }

    return run_and_parse(ctx, lb, threshold, out, max_out);
}
