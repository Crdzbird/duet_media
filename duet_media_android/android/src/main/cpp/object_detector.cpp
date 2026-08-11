#include "object_detector.h"
#include "detector_context.h"
#include "resample.h"

#if defined(__APPLE__)
// iOS links against the TensorFlowLiteC pod, whose umbrella header re-exports
// the C API *and* xnnpack_delegate.h (verified on pod 2.17.0, which also
// exports the TfLiteXNNPackDelegate* symbols), so the typed delegate API is
// available directly.
#include <TensorFlowLiteC/TensorFlowLiteC.h>
#define GN_XNNPACK_HEADER 1
#else
// LiteRT (the maintained TFLite distribution) lays its headers out under
// tflite/; the older TensorFlow Lite releases used tensorflow/lite/. Probe
// for both so this file compiles against either without a build-system
// shim.
#if defined(__has_include) && __has_include("tflite/core/c/c_api.h")
#include "tflite/core/c/c_api.h"
#else
#include "tensorflow/lite/core/c/c_api.h"
#endif
#if defined(__has_include) && \
    __has_include("tflite/delegates/xnnpack/xnnpack_delegate.h")
#include "tflite/delegates/xnnpack/xnnpack_delegate.h"
#define GN_XNNPACK_HEADER 1
#elif defined(__has_include) && \
    __has_include("tensorflow/lite/delegates/xnnpack/xnnpack_delegate.h")
#include "tensorflow/lite/delegates/xnnpack/xnnpack_delegate.h"
#define GN_XNNPACK_HEADER 1
#else
// Neither header layout ships xnnpack_delegate.h (LiteRT 1.4.2 does not),
// but libtensorflowlite_jni.so exports the symbols. Resolve them at runtime
// via dlsym so the build never depends on the header and still works
// against a .so built without XNNPACK.
#include <dlfcn.h>
#define GN_XNNPACK_HEADER 0
#endif
#if defined(__ANDROID__) && defined(__has_include) && \
    __has_include("tflite/delegates/nnapi/nnapi_delegate_c_api.h")
#include "tflite/delegates/nnapi/nnapi_delegate_c_api.h"
#define GN_NNAPI_HEADER 1
#elif defined(__ANDROID__) && defined(__has_include) && \
    __has_include("tensorflow/lite/delegates/nnapi/nnapi_delegate_c_api.h")
#include "tensorflow/lite/delegates/nnapi/nnapi_delegate_c_api.h"
#define GN_NNAPI_HEADER 1
#else
#define GN_NNAPI_HEADER 0
#endif
#endif

// Runtime-bound TFLite on Android (roadmap D4): redirects the C API
// names above to dlsym-resolved wrappers, so this library carries no
// link-time dependency on libtensorflowlite_jni.so. A no-op elsewhere —
// Apple links TensorFlowLiteC statically.
#include "tflite_runtime.h"
#ifndef GN_NNAPI_HEADER
#define GN_NNAPI_HEADER 0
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

// The letterbox/resample machinery lives in resample.h (TFLite-free, so
// the host harness differential-tests it — including the NEON path).
using gn_resample::Letterbox;
using gn_resample::TapTable;
using gn_resample::build_axis_taps;
using gn_resample::compute_letterbox;
using gn_resample::fill_letterbox_margins;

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
    // Which ladder rung the interpreter actually runs on.
    const char* delegate_name = "cpu";
    // Float-input models (P2.3): the resample loops write uint8 RGB into
    // this staging buffer instead of the tensor, and run_and_parse
    // converts it to normalized float32 ((v - 127.5) / 127.5, the
    // standard SSD/EfficientDet float-export contract) right before
    // invoke. Empty for uint8 models, whose tensors are written directly.
    bool input_is_float = false;
    std::vector<uint8_t> float_staging;
    // Tap tables are cached across frames (see resample.h): camera
    // dimensions are fixed for a session, so rebuilding ~1.3k entries of
    // float math per frame is pure waste.
    TapTable taps_x, taps_y;    // luma / RGB axes
    TapTable taps_cx, taps_cy;  // chroma axes (YUV path)
    // Per-stream separable-resample scratch (row caches + line buffers).
    gn_resample::Scratch scratch;
};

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

/// Returns the model's input buffer, written in place by the resample loops
/// (saves the 300 KB TfLiteTensorCopyFromBuffer memcpy per frame). Fetched
/// per frame rather than cached — the pointer is stable after
/// AllocateTensors, but re-fetching costs nothing and survives any future
/// re-allocation. nullptr on failure (recorded in ctx->last_error).
uint8_t* input_buffer(DetectorContext* ctx) {
    auto* st = static_cast<TfState*>(ctx->object_detector);
    // Float-input models stage as uint8 here; run_and_parse converts into
    // the tensor right before invoke. Keeps every resample loop and its
    // differential tests byte-identical across model input types.
    if (st->input_is_float) return st->float_staging.data();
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

    if (st->input_is_float) {
        TfLiteTensor* input =
            TfLiteInterpreterGetInputTensor(st->interpreter, 0);
        auto* dst = input == nullptr
            ? nullptr : static_cast<float*>(TfLiteTensorData(input));
        if (dst == nullptr) {
            set_error(ctx, "input tensor buffer unavailable");
            return 0;
        }
        const uint8_t* src = st->float_staging.data();
        const size_t n = st->float_staging.size();
        constexpr float kInvHalf = 1.0f / 127.5f;
        for (size_t i = 0; i < n; ++i) {
            dst[i] = (static_cast<float>(src[i]) - 127.5f) * kInvHalf;
        }
    }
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

bool object_detector_load(DetectorContext* ctx, const char* model_path,
                          int32_t delegate_preference,
                          int32_t requested_threads) {
#if defined(__ANDROID__)
    // The runtime is resolved at load time, not linked (roadmap D4), so
    // its absence is a normal state: an app that did not opt into
    // detection reports the same "not linked" error macOS has always
    // returned, instead of failing to load this library at all.
    if (!duet_tfl::available()) {
        std::snprintf(ctx->last_error, sizeof(ctx->last_error),
                      "TFLite is not linked on this platform");
        return false;
    }
#endif
    if (ctx == nullptr || model_path == nullptr) return false;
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
    // Thread policy. A caller-supplied count (>0) wins: inference threads
    // are the dominant power draw in this pipeline, and on big.LITTLE
    // phones each extra thread parks another big core at high clock, so
    // trading a little latency for fewer threads is the main lever an app
    // has against sustained heat. Two concurrent analyzers in dual mode
    // double whatever is chosen here. Auto (<= 0) keeps the historical
    // policy: min(4, hardware_concurrency / 2), floor 2.
    int32_t num_threads = requested_threads;
    if (num_threads <= 0) {
        const unsigned hc = std::thread::hardware_concurrency();
        num_threads = static_cast<int32_t>(
            std::min(4u, std::max(2u, hc / 2u)));
    } else if (num_threads > 8) {
        num_threads = 8;
    }

    st->options = TfLiteInterpreterOptionsCreate();
    TfLiteInterpreterOptionsSetNumThreads(st->options, num_threads);

    // Delegate ladder (roadmap P2.2). Preference: 0 = auto (XNNPACK ->
    // CPU), 1 = NNAPI, 2 = XNNPACK, 3 = CPU. NNAPI is opt-in only, never
    // part of auto: measured on Pixel 7 Pro (Tensor G2, 2026-08-08) its
    // delegate compilation blocks the load >10 s and inference then runs
    // ~905 ms/frame vs ~90 ms on XNNPACK in the same session — see
    // baselines/pixel-7-pro.md. Each rung is tried by creating the interpreter
    // with that delegate attached; failure falls through to the next rung,
    // never to a load error — acceleration is an optimization, not a
    // requirement. The chosen rung is exposed via
    // detector_delegate_name().
    struct Rung {
        TfLiteDelegate* d;
        void (*del)(TfLiteDelegate*);
        const char* name;
    };
    auto make_nnapi = [&]() -> Rung {
#if GN_NNAPI_HEADER
        TfLiteNnapiDelegateOptions no = TfLiteNnapiDelegateOptionsDefault();
        no.allow_fp16 = 1;
        TfLiteDelegate* d = TfLiteNnapiDelegateCreate(&no);
        return {d, &TfLiteNnapiDelegateDelete, "nnapi"};
#else
        return {nullptr, nullptr, "nnapi"};
#endif
    };
    auto make_xnnpack = [&]() -> Rung {
#if GN_XNNPACK_HEADER
        TfLiteXNNPackDelegateOptions xo = TfLiteXNNPackDelegateOptionsDefault();
        xo.num_threads = num_threads;
        xo.flags |= TFLITE_XNNPACK_DELEGATE_FLAG_QS8 |
                    TFLITE_XNNPACK_DELEGATE_FLAG_QU8;
        return {TfLiteXNNPackDelegateCreate(&xo),
                &TfLiteXNNPackDelegateDelete, "xnnpack"};
#else
        using XnnCreateFn = TfLiteDelegate* (*)(const void*);
        using XnnDeleteFn = void (*)(TfLiteDelegate*);
        auto create_fn = reinterpret_cast<XnnCreateFn>(
            dlsym(RTLD_DEFAULT, "TfLiteXNNPackDelegateCreate"));
        auto delete_fn = reinterpret_cast<XnnDeleteFn>(
            dlsym(RTLD_DEFAULT, "TfLiteXNNPackDelegateDelete"));
        if (create_fn == nullptr || delete_fn == nullptr) {
            return {nullptr, nullptr, "xnnpack"};
        }
        return {create_fn(nullptr), delete_fn, "xnnpack"};
#endif
    };

    const int32_t pref = delegate_preference;
    Rung rungs[2] = {{nullptr, nullptr, nullptr}, {nullptr, nullptr, nullptr}};
    int32_t n_rungs = 0;
    if (pref == 1) rungs[n_rungs++] = make_nnapi();
    if (pref == 0 || pref == 2) rungs[n_rungs++] = make_xnnpack();

    st->delegate_name = "cpu";
    for (int32_t i = 0; i < n_rungs && st->interpreter == nullptr; ++i) {
        if (rungs[i].d == nullptr) continue;
        TfLiteInterpreterOptionsAddDelegate(st->options, rungs[i].d);
        st->interpreter = TfLiteInterpreterCreate(st->model, st->options);
        if (st->interpreter != nullptr &&
            TfLiteInterpreterAllocateTensors(st->interpreter) != kTfLiteOk) {
            TfLiteInterpreterDelete(st->interpreter);
            st->interpreter = nullptr;
        }
        if (st->interpreter != nullptr) {
            st->xnnpack = rungs[i].d;
            st->xnnpack_delete = rungs[i].del;
            st->delegate_name = rungs[i].name;
        } else {
            // Rejected: drop this rung's delegate and rebuild clean
            // options for the next attempt.
            if (rungs[i].del) rungs[i].del(rungs[i].d);
            rungs[i].d = nullptr;
            TfLiteInterpreterOptionsDelete(st->options);
            st->options = TfLiteInterpreterOptionsCreate();
            TfLiteInterpreterOptionsSetNumThreads(st->options, num_threads);
        }
    }
    // Release any rung that was created but never attempted/kept.
    for (int32_t i = 0; i < n_rungs; ++i) {
        if (rungs[i].d != nullptr && rungs[i].d != st->xnnpack &&
            rungs[i].del != nullptr) {
            rungs[i].del(rungs[i].d);
        }
    }
    if (st->interpreter == nullptr) {
        st->interpreter = TfLiteInterpreterCreate(st->model, st->options);
        if (st->interpreter != nullptr &&
            TfLiteInterpreterAllocateTensors(st->interpreter) != kTfLiteOk) {
            TfLiteInterpreterDelete(st->interpreter);
            st->interpreter = nullptr;
        }
    }
    if (st->interpreter == nullptr) {
        set_error(ctx, "TfLiteInterpreterCreate/AllocateTensors failed on "
                       "every delegate rung");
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
    if (TfLiteTensorType(in_t) == kTfLiteUInt8) {
        st->input_is_float = false;
    } else if (TfLiteTensorType(in_t) == kTfLiteFloat32) {
        // Float-input models (P2.3). Note fp16-QUANTIZED models still
        // expose float32 I/O, so they land here too; only a raw float16
        // input tensor is rejected below.
        st->input_is_float = true;
    } else {
        set_error(ctx, "input tensor type %d is not uint8 or float32",
                  static_cast<int>(TfLiteTensorType(in_t)));
        destroy(st);
        return false;
    }
    st->input_h = TfLiteTensorDim(in_t, 1);
    st->input_w = TfLiteTensorDim(in_t, 2);
    if (st->input_is_float) {
        st->float_staging.resize(
            static_cast<size_t>(st->input_w) * st->input_h * 3);
    }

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

    // Atomic swap (F2.5 hot-swap): any previously loaded model stays live
    // through the whole build above, so a failed load leaves the running
    // detector untouched. Both interpreters coexist only for this brief
    // handover.
    object_detector_free(ctx);
    ctx->object_detector = st;
    return true;
}

bool object_detector_available() {
#if defined(__ANDROID__)
    // dlopen + dlsym, memoized behind a local static: the same resolution
    // a model load would do, just asked earlier. Costs one dlopen of an
    // already-mapped-or-absent library.
    return duet_tfl::available();
#else
    // TensorFlowLiteC is a static framework; its symbols are inside this
    // binary. Nothing to resolve, nothing that can be missing at runtime.
    return true;
#endif
}

const char* object_detector_delegate_name(const DetectorContext* ctx) {
    if (ctx == nullptr || ctx->object_detector == nullptr) return "none";
    return static_cast<const TfState*>(ctx->object_detector)->delegate_name;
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

    // Letterboxed separable bilinear resize of the Y-plane into the model
    // input, expanding the single luminance channel to R=G=B (chroma
    // unavailable on this path). Margins are gray (114); aspect ratio is
    // preserved.
    ctx->last_error[0] = '\0';
    const Letterbox lb = compute_letterbox(width, height, in_w, in_h);
    build_axis_taps(width, lb.w, 1, st->taps_x);
    build_axis_taps(height, lb.h, 1, st->taps_y);

    uint8_t* in = input_buffer(ctx);
    if (in == nullptr) return 0;
    fill_letterbox_margins(in, in_w, in_h, lb);
    gn_resample::resample_gray_to_rgb(
        y_plane, row_stride, st->taps_x, st->taps_y, lb, in_w, in,
        st->scratch);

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
    gn_resample::resample_yuv_to_rgb(
        y_plane, u_plane, v_plane, y_row_stride, uv_row_stride,
        st->taps_x, st->taps_y, st->taps_cx, st->taps_cy, lb, in_w, in,
        st->scratch);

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
    gn_resample::resample_bgra_to_rgb(
        bgra, row_stride_bytes, st->taps_x, st->taps_y, lb, in_w, in,
        st->scratch);

    return run_and_parse(ctx, lb, threshold, out, max_out);
}
