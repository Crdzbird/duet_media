// Host-compiled unit tests for the duet_media native detection core.
//
// Compiles the C++ sources from duet_media_android/android/src/main/cpp. There
// is no TFLite runtime on the host, so this covers the motion and human
// detectors, the context lifecycle and what the bridge does without a runtime.
// tools/native_bench runs the object detector on a device or simulator.
//
// Build & run: tools/native_tests/run_tests.sh
//
// Plain assert-style harness - no gtest dependency, so the suite runs
// anywhere a C++17 compiler exists (CI ubuntu/macos runners included).

#include "bridge.h"
#include "detector_context.h"
#include "model_output.h"
#include "motion_detector.h"
#include "resample.h"
#include "rotation.h"

#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace {

int g_failures = 0;
int g_checks = 0;

#define CHECK_MSG(cond, ...)                                            \
    do {                                                                \
        ++g_checks;                                                     \
        if (!(cond)) {                                                  \
            ++g_failures;                                               \
            std::printf("FAIL %s:%d  ", __FILE__, __LINE__);            \
            std::printf(__VA_ARGS__);                                   \
            std::printf("\n");                                          \
        }                                                               \
    } while (0)

#define CHECK(cond) CHECK_MSG(cond, "%s", #cond)

constexpr int32_t kW = 320;
constexpr int32_t kH = 240;

std::vector<uint8_t> flat_frame(uint8_t value, int32_t w = kW, int32_t h = kH,
                                int32_t stride = 0) {
    if (stride == 0) stride = w;
    return std::vector<uint8_t>(static_cast<size_t>(stride) * h, value);
}

/// BGRA frame filled with one color. Order in memory: B, G, R, A.
std::vector<uint8_t> bgra_frame(uint8_t b, uint8_t g, uint8_t r,
                                int32_t w = kW, int32_t h = kH,
                                int32_t bytes_per_row = 0) {
    if (bytes_per_row == 0) bytes_per_row = w * 4;
    std::vector<uint8_t> f(static_cast<size_t>(bytes_per_row) * h, 0);
    for (int32_t y = 0; y < h; ++y) {
        uint8_t* row = f.data() + static_cast<size_t>(y) * bytes_per_row;
        for (int32_t x = 0; x < w; ++x) {
            row[x * 4 + 0] = b;
            row[x * 4 + 1] = g;
            row[x * 4 + 2] = r;
            row[x * 4 + 3] = 255;
        }
    }
    return f;
}

/// A marker in a turned picture, and its box turned back, must meet where the
/// marker was.
void test_rotation_turns_pictures_and_boxes() {
    constexpr int32_t kWidth = 5;
    constexpr int32_t kHeight = 3;
    constexpr int32_t kX = 1;
    constexpr int32_t kY = 2;
    std::vector<uint8_t> src(kWidth * kHeight * 3, 0);
    src[(kY * kWidth + kX) * 3] = 255;
    CHECK(rotation::quarter(-90) == 270);
    CHECK(rotation::quarter(450) == 90);
    CHECK(rotation::quarter(45) == 0);
    const int32_t expected_x[] = {1, 0, 3, 2};
    const int32_t expected_y[] = {2, 1, 0, 3};
    for (int32_t i = 0; i < 4; ++i) {
        const int32_t degrees = i * 90;
        const int32_t width = i % 2 == 0 ? kWidth : kHeight;
        const int32_t height = i % 2 == 0 ? kHeight : kWidth;
        std::vector<uint8_t> dst(src.size(), 0);
        rotation::turn_rgb(src.data(), kWidth, kHeight, degrees, dst.data());
        const float x = static_cast<float>(expected_x[i]);
        const float y = static_cast<float>(expected_y[i]);
        CHECK(dst[static_cast<size_t>(y * width + x) * 3] == 255);
        const rotation::Box box = rotation::turn_back(
            {y / height, x / width, (y + 1) / height, (x + 1) / width},
            degrees);
        CHECK(std::fabs(box.xmin * kWidth - kX) < 1e-4f);
        CHECK(std::fabs(box.ymin * kHeight - kY) < 1e-4f);
        CHECK(std::fabs(box.xmax * kWidth - kX - 1) < 1e-4f);
        CHECK(std::fabs(box.ymax * kHeight - kY - 1) < 1e-4f);
    }
}

void test_model_output_accepts_every_float() {
    const float nan = std::nanf("");
    const float inf = HUGE_VALF;
    CHECK(model_output::slot_count(3.0f, 25) == 3);
    CHECK(model_output::slot_count(0.0f, 25) == 0);
    CHECK(model_output::slot_count(40.0f, 25) == 25);
    CHECK(model_output::slot_count(inf, 25) == 25);
    CHECK(model_output::slot_count(-1.0f, 25) == 0);
    CHECK(model_output::slot_count(nan, 25) == 0);
    CHECK(model_output::class_id(17.0f) == 17);
    CHECK(model_output::class_id(-1.0f) == -1);
    CHECK(model_output::class_id(inf) == -1);
    CHECK(model_output::class_id(nan) == -1);
    CHECK(model_output::clamp01(0.25f) == 0.25f);
    CHECK(model_output::clamp01(-3.0f) == 0.0f);
    CHECK(model_output::clamp01(inf) == 1.0f);
    CHECK(model_output::clamp01(nan) == 0.0f);
}

void test_context_lifecycle() {
    DetectorContext* ctx = detector_create();
    CHECK(ctx != nullptr);
    // A fresh context reports no error.
    CHECK(std::string(detector_last_error(ctx)).empty());
    // NULL-context queries are safe and yield "".
    CHECK(std::string(detector_last_error(nullptr)).empty());
    detector_destroy(ctx);
    detector_destroy(nullptr);  // must be a no-op
}

void test_first_frame_reports_no_motion() {
    DetectorContext* ctx = detector_create();
    const auto f = flat_frame(128);
    const MotionResult r =
        detect_motion(ctx, f.data(), kW, kH, kW, 0.05f, 15);
    CHECK_MSG(r.motion_detected == 0, "first frame must not report motion");
    CHECK_MSG(r.change_percentage == 0.0f, "first frame change pct != 0");
    detector_destroy(ctx);
}

void test_identical_frames_report_no_motion() {
    DetectorContext* ctx = detector_create();
    const auto f = flat_frame(128);
    detect_motion(ctx, f.data(), kW, kH, kW, 0.05f, 15);
    const MotionResult r =
        detect_motion(ctx, f.data(), kW, kH, kW, 0.05f, 15);
    CHECK(r.motion_detected == 0);
    CHECK(r.change_percentage == 0.0f);
    detector_destroy(ctx);
}

void test_full_change_reports_motion() {
    DetectorContext* ctx = detector_create();
    const auto dark = flat_frame(10);
    const auto bright = flat_frame(200);
    detect_motion(ctx, dark.data(), kW, kH, kW, 0.05f, 15);
    const MotionResult r =
        detect_motion(ctx, bright.data(), kW, kH, kW, 0.05f, 15);
    CHECK_MSG(r.motion_detected == 1, "flat 10 -> 200 must trip motion");
    CHECK_MSG(r.change_percentage > 0.99f,
              "expected ~1.0 change, got %f", r.change_percentage);
    detector_destroy(ctx);
}

void test_dead_zone_suppresses_small_deltas() {
    DetectorContext* ctx = detector_create();
    const auto a = flat_frame(100);
    const auto b = flat_frame(110);  // delta 10 <= dead_zone 15
    detect_motion(ctx, a.data(), kW, kH, kW, 0.05f, 15);
    const MotionResult r =
        detect_motion(ctx, b.data(), kW, kH, kW, 0.05f, 15);
    CHECK_MSG(r.motion_detected == 0,
              "delta below dead zone must not count as change");
    CHECK(r.change_percentage == 0.0f);
    detector_destroy(ctx);
}

void test_threshold_gates_motion_flag() {
    DetectorContext* ctx = detector_create();
    // Change only the top half of the frame: ~50% of sampled pixels.
    auto a = flat_frame(10);
    auto b = flat_frame(10);
    std::memset(b.data(), 200, static_cast<size_t>(kW) * (kH / 2));
    detect_motion(ctx, a.data(), kW, kH, kW, 0.05f, 15);
    MotionResult r = detect_motion(ctx, b.data(), kW, kH, kW, 0.75f, 15);
    CHECK_MSG(r.motion_detected == 0,
              "~50%% change must stay under a 75%% threshold");
    CHECK_MSG(std::fabs(r.change_percentage - 0.5f) < 0.05f,
              "expected ~0.5 change, got %f", r.change_percentage);

    // Same frames, threshold below the change -> motion.
    detector_reset(ctx);
    detect_motion(ctx, a.data(), kW, kH, kW, 0.25f, 15);
    r = detect_motion(ctx, b.data(), kW, kH, kW, 0.25f, 15);
    CHECK_MSG(r.motion_detected == 1,
              "~50%% change must trip a 25%% threshold");
    detector_destroy(ctx);
}

/// Runs `a` then `b` through a fresh context at `threshold` and returns the
/// result for `b`.
MotionResult motion_between(const std::vector<uint8_t>& a,
                            const std::vector<uint8_t>& b, float threshold,
                            int32_t dead_zone = 15) {
    DetectorContext* ctx = detector_create();
    detect_motion(ctx, a.data(), kW, kH, kW, threshold, dead_zone);
    const MotionResult r =
        detect_motion(ctx, b.data(), kW, kH, kW, threshold, dead_zone);
    detector_destroy(ctx);
    return r;
}

/// Threshold 0 reports any changed sample but never a still frame; the
/// comparison is strict, so 1.0 never reports motion, even for a frame in
/// which every sample changed.
void test_threshold_range_ends() {
    const auto still = flat_frame(10);
    auto one_row = flat_frame(10);
    std::memset(one_row.data(), 200, kW);
    const auto bright = flat_frame(200);

    MotionResult r = motion_between(still, still, 0.0f);
    CHECK_MSG(r.motion_detected == 0, "threshold 0 must not trip on a still frame");

    r = motion_between(still, one_row, 0.0f);
    CHECK_MSG(r.change_percentage > 0.0f && r.change_percentage < 0.02f,
              "one source row should change under 2%% of the grid, got %f",
              r.change_percentage);
    CHECK_MSG(r.motion_detected == 1, "threshold 0 must trip on any change");

    r = motion_between(still, bright, 1.0f);
    CHECK_MSG(r.change_percentage == 1.0f,
              "every sample changed, got %f", r.change_percentage);
    CHECK_MSG(r.motion_detected == 0, "threshold 1 must never trip");
}

/// Out-of-range thresholds are clamped to 0.0-1.0 and NaN falls back to
/// the 0.05 default, identically on the Y-plane and BGRA entry points.
void test_threshold_is_clamped() {
    CHECK(motion_threshold_clamp(-0.5f) == 0.0f);
    CHECK(motion_threshold_clamp(1.5f) == 1.0f);
    CHECK(motion_threshold_clamp(0.3f) == 0.3f);
    CHECK(motion_threshold_clamp(std::nanf("")) == kDefaultMotionThreshold);
    CHECK(motion_threshold_clamp(INFINITY) == 1.0f);
    CHECK(motion_threshold_clamp(-INFINITY) == 0.0f);

    const auto still = flat_frame(10);
    MotionResult r = motion_between(still, still, -0.5f);
    CHECK_MSG(r.motion_detected == 0,
              "a negative threshold must not trip on a still frame");

    auto half = flat_frame(10);
    std::memset(half.data(), 200, static_cast<size_t>(kW) * (kH / 2));
    r = motion_between(still, half, std::nanf(""));
    CHECK_MSG(r.motion_detected == 1,
              "NaN must act as 0.05, so ~50%% change trips it");
    r = motion_between(still, half, 7.0f);
    CHECK_MSG(r.motion_detected == 0, "a threshold above 1 must never trip");

    DetectorContext* ctx = detector_create();
    const auto dark = bgra_frame(10, 10, 10);
    const auto light = bgra_frame(200, 200, 200);
    float out[3] = {};
    detect_motion_bgra(ctx, dark.data(), kW, kH, kW * 4, std::nanf(""), 15,
                       out);
    detect_motion_bgra(ctx, light.data(), kW, kH, kW * 4, std::nanf(""), 15,
                       out);
    CHECK_MSG(out[1] == 1.0f, "BGRA path must apply the NaN default too");
    detect_motion_bgra(ctx, light.data(), kW, kH, kW * 4, -1.0f, 15, out);
    CHECK_MSG(out[1] == 0.0f,
              "BGRA path must clamp a negative threshold on a still frame");
    detector_destroy(ctx);
}

void test_reset_clears_previous_frame() {
    DetectorContext* ctx = detector_create();
    const auto dark = flat_frame(10);
    const auto bright = flat_frame(200);
    detect_motion(ctx, dark.data(), kW, kH, kW, 0.05f, 15);
    detector_reset(ctx);
    // After reset the next frame is a "first frame" again: no motion even
    // though it differs completely from what was stored before the reset.
    const MotionResult r =
        detect_motion(ctx, bright.data(), kW, kH, kW, 0.05f, 15);
    CHECK_MSG(r.motion_detected == 0, "reset must clear differencing state");
    detector_destroy(ctx);
}

void test_row_padding_does_not_skew_sampling() {
    // Same image content, one tightly packed and one with 64 bytes of row
    // padding filled with garbage. Downsampling must produce identical
    // grids, so diffing the two against the same predecessor must agree.
    const int32_t stride = kW + 64;
    auto packed = flat_frame(50);
    auto padded = flat_frame(50, kW, kH, stride);
    // Poison the padding to catch any read past width.
    for (int32_t y = 0; y < kH; ++y) {
        std::memset(padded.data() + static_cast<size_t>(y) * stride + kW,
                    0xEE, 64);
    }
    // Stamp the same bright square onto both at the same x/y.
    for (int32_t y = 40; y < 80; ++y) {
        std::memset(packed.data() + static_cast<size_t>(y) * kW + 100,
                    220, 60);
        std::memset(padded.data() + static_cast<size_t>(y) * stride + 100,
                    220, 60);
    }

    DetectorContext* a = detector_create();
    DetectorContext* b = detector_create();
    const auto base = flat_frame(50);
    detect_motion(a, base.data(), kW, kH, kW, 0.01f, 15);
    detect_motion(b, base.data(), kW, kH, kW, 0.01f, 15);
    const MotionResult ra =
        detect_motion(a, packed.data(), kW, kH, kW, 0.01f, 15);
    const MotionResult rb =
        detect_motion(b, padded.data(), kW, kH, stride, 0.01f, 15);
    CHECK_MSG(ra.change_percentage == rb.change_percentage,
              "padded stride changed the sampled grid: %f vs %f",
              ra.change_percentage, rb.change_percentage);
    CHECK(ra.motion_detected == rb.motion_detected);
    detector_destroy(a);
    detector_destroy(b);
}

void test_undersized_stride_is_clamped() {
    DetectorContext* ctx = detector_create();
    const auto f = flat_frame(128);
    // stride < width must be treated as width (not read garbage / crash).
    const MotionResult r =
        detect_motion(ctx, f.data(), kW, kH, /*row_stride=*/1, 0.05f, 15);
    CHECK(r.motion_detected == 0);
    detector_destroy(ctx);
}

void test_bgra_luma_and_avg() {
    DetectorContext* ctx = detector_create();
    // Pure white: luma = (299*255 + 587*255 + 114*255)/1000 = 255.
    const auto white = bgra_frame(255, 255, 255);
    float out[3] = {-1.0f, -1.0f, -1.0f};
    detect_motion_bgra(ctx, white.data(), kW, kH, kW * 4, 0.05f, 15, out);
    CHECK_MSG(out[1] == 0.0f, "first BGRA frame must not report motion");
    CHECK_MSG(out[2] > 0.99f, "white frame avg luma %f, expected ~1.0",
              out[2]);

    // Pure red: luma = 299*255/1000 = 76 -> 76/255 = 0.298...
    const auto red = bgra_frame(0, 0, 255);
    detect_motion_bgra(ctx, red.data(), kW, kH, kW * 4, 0.05f, 15, out);
    CHECK_MSG(std::fabs(out[2] - (76.0f / 255.0f)) < 0.01f,
              "red frame avg luma %f, expected ~0.298 (BT.601 R weight)",
              out[2]);
    // White -> red is a big luma change everywhere.
    CHECK_MSG(out[1] == 1.0f, "white->red must report motion");
    CHECK_MSG(out[0] > 0.99f, "white->red change pct %f", out[0]);
    detector_destroy(ctx);
}

void test_bgra_null_frame_zeroes_outputs() {
    DetectorContext* ctx = detector_create();
    float out[3] = {9.0f, 9.0f, 9.0f};
    detect_motion_bgra(ctx, nullptr, kW, kH, kW * 4, 0.05f, 15, out);
    CHECK(out[0] == 0.0f && out[1] == 0.0f && out[2] == 0.0f);
    // NULL out must not crash.
    const auto f = bgra_frame(1, 2, 3);
    detect_motion_bgra(ctx, f.data(), kW, kH, kW * 4, 0.05f, 15, nullptr);
    detector_destroy(ctx);
}

void test_bgra_matches_grayscale_pipeline() {
    // A gray BGRA frame (B=G=R=v) has luma v, so the BGRA entry point must
    // produce the same change percentage as the Y-plane entry point fed the
    // equivalent grayscale frames - the documented equivalence contract.
    DetectorContext* cy = detector_create();
    DetectorContext* cb = detector_create();
    const uint8_t v0 = 60, v1 = 180;
    const auto y0 = flat_frame(v0), y1 = flat_frame(v1);
    const auto b0 = bgra_frame(v0, v0, v0), b1 = bgra_frame(v1, v1, v1);

    detect_motion(cy, y0.data(), kW, kH, kW, 0.05f, 15);
    const MotionResult ry =
        detect_motion(cy, y1.data(), kW, kH, kW, 0.05f, 15);

    float out[3];
    detect_motion_bgra(cb, b0.data(), kW, kH, kW * 4, 0.05f, 15, out);
    detect_motion_bgra(cb, b1.data(), kW, kH, kW * 4, 0.05f, 15, out);

    CHECK_MSG(std::fabs(ry.change_percentage - out[0]) < 0.01f,
              "Y vs BGRA pipelines diverge: %f vs %f",
              ry.change_percentage, out[0]);
    CHECK(ry.motion_detected == (out[1] != 0.0f ? 1 : 0));
    detector_destroy(cy);
    detector_destroy(cb);
}

void test_human_detect_smoke() {
    DetectorContext* ctx = detector_create();
    // No motion diff -> no humans, and never a crash.
    const auto f = flat_frame(128);
    detect_motion(ctx, f.data(), kW, kH, kW, 0.05f, 15);
    const HumanResult r = detect_human(ctx, f.data(), kW, kH, kW);
    CHECK_MSG(r.human_detected == 0,
              "static flat frame must not contain humans");
    CHECK(r.confidence >= 0.0f && r.confidence <= 1.0f);
    // NULL context is safe.
    const HumanResult rn = detect_human(nullptr, f.data(), kW, kH, kW);
    CHECK(rn.human_detected == 0 && rn.detection_count == 0);
    detector_destroy(ctx);
}

void test_human_bgra_matches_gray() {
    // A tall bright figure appears on a colored background. The frame has
    // padded rows, and the gray copy is what callers used to build.
    const int32_t stride = kW * 4 + 64;
    auto scene = [&](bool figure) {
        std::vector<uint8_t> f(static_cast<size_t>(stride) * kH, 7);
        for (int32_t y = 0; y < kH; ++y) {
            for (int32_t x = 0; x < kW; ++x) {
                const bool in = figure && x > kW / 3 && x < kW / 2 && y > kH / 8;
                uint8_t* p = &f[static_cast<size_t>(y) * stride + x * 4];
                p[0] = in ? 220 : 30;
                p[1] = in ? static_cast<uint8_t>(150 + y % 40) : 60;
                p[2] = in ? 240 : 20;
                p[3] = 255;
            }
        }
        return f;
    };
    const auto empty = scene(false), person = scene(true);
    std::vector<uint8_t> gray(static_cast<size_t>(kW) * kH);
    for (int32_t y = 0; y < kH; ++y) {
        for (int32_t x = 0; x < kW; ++x) {
            const uint8_t* p = &person[static_cast<size_t>(y) * stride + x * 4];
            gray[static_cast<size_t>(y) * kW + x] =
                static_cast<uint8_t>((p[0] + 2 * p[1] + p[2]) >> 2);
        }
    }
    DetectorContext* ctx = detector_create();
    float out[3];
    detect_motion_bgra(ctx, empty.data(), kW, kH, stride, 0.05f, 15, out);
    CHECK(detect_human_bgra(nullptr, person.data(), kW, kH, stride)
              .human_detected == 0);
    detect_motion_bgra(ctx, person.data(), kW, kH, stride, 0.05f, 15, out);
    CHECK(out[1] == 1.0f);
    const HumanResult a = detect_human(ctx, gray.data(), kW, kH, kW);
    const HumanResult b = detect_human_bgra(ctx, person.data(), kW, kH, stride);
    CHECK_MSG(a.detection_count > 0, "the figure must score as a human");
    CHECK(a.detection_count == b.detection_count);
    CHECK_MSG(a.confidence == b.confidence, "gray %f and BGRA %f differ",
              a.confidence, b.confidence);
    detector_destroy(ctx);
}

void test_tflite_fallbacks_without_model() {
    // There is no runtime here, so the bridge must fail model loads with a
    // message and return zero detections.
    static int lookups = 0;
    detector_set_runtime_resolver([](const char*) -> const void* {
        ++lookups;
        return nullptr;
    });
    CHECK(detector_object_detection_available() == 0);
    CHECK_MSG(lookups > 0, "the resolver must be asked for the functions");
    DetectorContext* ctx = detector_create();
    CHECK(detector_load_model(ctx, "/nonexistent/model.tflite", 0, 0) == 0);
    CHECK(std::string(detector_delegate_name(ctx)) == "none");
    CHECK_MSG(!std::string(detector_last_error(ctx)).empty(),
              "failed load must leave a readable error message");
    CHECK(detector_load_model(nullptr, "x", 0, 0) == 0);
    // A thread cap is accepted (and ignored) on the no-TFLite path.
    CHECK(detector_load_model(ctx, "/nonexistent/model.tflite", 0, 2) == 0);

    const auto f = flat_frame(128);
    Detection out[4];
    CHECK(detect_objects(ctx, f.data(), kW, kH, kW, 0.5f, out, 4) == 0);
    const auto u = flat_frame(128, kW / 2, kH / 2);
    CHECK(detect_objects_yuv(ctx, f.data(), u.data(), u.data(), kW, kH,
                             kW, kW / 2, 1, 0.5f, out, 4) == 0);
    const auto b = bgra_frame(1, 2, 3);
    CHECK(detect_objects_bgra(ctx, b.data(), kW, kH, kW * 4, 0.5f,
                              out, 4) == 0);
    detector_destroy(ctx);
}

void test_tiny_and_odd_dimensions() {
    // 1x1, 2x2, and odd sizes must neither crash nor report motion on the
    // first frame; the downsampler upsamples tiny frames by repetition.
    DetectorContext* ctx = detector_create();
    const uint8_t px[4] = {200, 200, 200, 200};
    MotionResult r = detect_motion(ctx, px, 1, 1, 1, 0.05f, 15);
    CHECK(r.motion_detected == 0);
    r = detect_motion(ctx, px, 2, 2, 2, 0.05f, 15);
    CHECK(r.change_percentage == 0.0f);  // same value everywhere

    detector_reset(ctx);
    const auto odd = flat_frame(77, 321, 239);
    r = detect_motion(ctx, odd.data(), 321, 239, 321, 0.05f, 15);
    CHECK(r.motion_detected == 0);

    // Invalid dimensions are rejected outright.
    r = detect_motion(ctx, px, 0, 1, 1, 0.05f, 15);
    CHECK(r.motion_detected == 0 && r.change_percentage == 0.0f);
    r = detect_motion(ctx, px, 1, -1, 1, 0.05f, 15);
    CHECK(r.motion_detected == 0 && r.change_percentage == 0.0f);
    detector_destroy(ctx);
}

// ---------------------------------------------------------------------------
// Separable resampler (resample.h) - differential tests against the original
// 2D bilerp-per-pixel math, which is kept here verbatim as the reference.
// The separable decomposition (and NEON's vrshrn rounding) must match it
// byte-for-byte on every path.
// ---------------------------------------------------------------------------

namespace ref {

using gn_resample::AxisTap;
using gn_resample::Letterbox;
using gn_resample::TapTable;

inline int32_t bilerp(int32_t p00, int32_t p01, int32_t p10, int32_t p11,
                      int32_t fx, int32_t fy) {
    const int32_t top = (256 - fx) * p00 + fx * p01;
    const int32_t bot = (256 - fx) * p10 + fx * p11;
    return ((256 - fy) * top + fy * bot + (1 << 15)) >> 16;
}

inline uint8_t clamp_u8(int32_t v) {
    return static_cast<uint8_t>(v < 0 ? 0 : (v > 255 ? 255 : v));
}

void gray_to_rgb(const uint8_t* y_plane, int32_t row_stride,
                 const TapTable& tx, const TapTable& ty, const Letterbox& lb,
                 int32_t in_w, uint8_t* dst) {
    for (int32_t y = 0; y < lb.h; ++y) {
        const AxisTap tyt = ty.taps[y];
        const uint8_t* r0 = y_plane + tyt.i0 * row_stride;
        const uint8_t* r1 = y_plane + tyt.i1 * row_stride;
        uint8_t* out = dst + ((lb.y0 + y) * in_w + lb.x0) * 3;
        for (int32_t x = 0; x < lb.w; ++x) {
            const AxisTap txt = tx.taps[x];
            const uint8_t v = static_cast<uint8_t>(bilerp(
                r0[txt.i0], r0[txt.i1], r1[txt.i0], r1[txt.i1],
                txt.f, tyt.f));
            out[0] = v;
            out[1] = v;
            out[2] = v;
            out += 3;
        }
    }
}

void yuv_to_rgb(const uint8_t* y_plane, const uint8_t* u_plane,
                const uint8_t* v_plane, int32_t y_row_stride,
                int32_t uv_row_stride, const TapTable& tx, const TapTable& ty,
                const TapTable& tcx, const TapTable& tcy, const Letterbox& lb,
                int32_t in_w, uint8_t* dst) {
    for (int32_t y = 0; y < lb.h; ++y) {
        const AxisTap tyt = ty.taps[y];
        const AxisTap tct = tcy.taps[y];
        const uint8_t* y0r = y_plane + tyt.i0 * y_row_stride;
        const uint8_t* y1r = y_plane + tyt.i1 * y_row_stride;
        const uint8_t* u0r = u_plane + tct.i0 * uv_row_stride;
        const uint8_t* u1r = u_plane + tct.i1 * uv_row_stride;
        const uint8_t* v0r = v_plane + tct.i0 * uv_row_stride;
        const uint8_t* v1r = v_plane + tct.i1 * uv_row_stride;
        uint8_t* out = dst + ((lb.y0 + y) * in_w + lb.x0) * 3;
        for (int32_t x = 0; x < lb.w; ++x) {
            const AxisTap txt = tx.taps[x];
            const AxisTap tcxt = tcx.taps[x];
            const int32_t Y = bilerp(
                y0r[txt.i0], y0r[txt.i1], y1r[txt.i0], y1r[txt.i1],
                txt.f, tyt.f);
            const int32_t U = bilerp(
                u0r[tcxt.i0], u0r[tcxt.i1], u1r[tcxt.i0], u1r[tcxt.i1],
                tcxt.f, tct.f) - 128;
            const int32_t V = bilerp(
                v0r[tcxt.i0], v0r[tcxt.i1], v1r[tcxt.i0], v1r[tcxt.i1],
                tcxt.f, tct.f) - 128;
            out[0] = clamp_u8(Y + ((1436 * V) >> 10));
            out[1] = clamp_u8(Y - ((352 * U + 731 * V) >> 10));
            out[2] = clamp_u8(Y + ((1815 * U) >> 10));
            out += 3;
        }
    }
}

void bgra_to_rgb(const uint8_t* bgra, int32_t row_stride_bytes,
                 const TapTable& tx, const TapTable& ty, const Letterbox& lb,
                 int32_t in_w, uint8_t* dst) {
    for (int32_t y = 0; y < lb.h; ++y) {
        const AxisTap tyt = ty.taps[y];
        const uint8_t* r0 = bgra + tyt.i0 * row_stride_bytes;
        const uint8_t* r1 = bgra + tyt.i1 * row_stride_bytes;
        uint8_t* out = dst + ((lb.y0 + y) * in_w + lb.x0) * 3;
        for (int32_t x = 0; x < lb.w; ++x) {
            const AxisTap txt = tx.taps[x];
            out[0] = static_cast<uint8_t>(bilerp(
                r0[txt.i0 + 2], r0[txt.i1 + 2],
                r1[txt.i0 + 2], r1[txt.i1 + 2], txt.f, tyt.f));
            out[1] = static_cast<uint8_t>(bilerp(
                r0[txt.i0 + 1], r0[txt.i1 + 1],
                r1[txt.i0 + 1], r1[txt.i1 + 1], txt.f, tyt.f));
            out[2] = static_cast<uint8_t>(bilerp(
                r0[txt.i0], r0[txt.i1],
                r1[txt.i0], r1[txt.i1], txt.f, tyt.f));
            out += 3;
        }
    }
}

}  // namespace ref

/// Deterministic pseudo-random bytes (xorshift32) - reproducible failures.
struct Rng {
    uint32_t s = 0x9E3779B9u;
    uint8_t next() {
        s ^= s << 13;
        s ^= s >> 17;
        s ^= s << 5;
        return static_cast<uint8_t>(s >> 24);
    }
    std::vector<uint8_t> bytes(size_t n) {
        std::vector<uint8_t> v(n);
        for (auto& b : v) b = next();
        return v;
    }
};

struct ResampleCase {
    int32_t src_w, src_h, pad;  // pad = extra row-stride bytes
    int32_t in_w, in_h;
    int32_t uv_pixel_stride;    // YUV path only
};

void test_resample_differential() {
    const ResampleCase cases[] = {
        {1920, 1080, 64, 320, 320, 1},   // typical Android camera, planar
        {1920, 1080, 0, 320, 320, 2},    // semi-planar chroma
        {1280, 720, 16, 448, 448, 2},    // EfficientDet-Lite2 input
        {640, 480, 0, 320, 320, 1},      // 4:3
        {321, 239, 7, 320, 320, 2},      // odd dims, odd pad
        {1080, 1920, 32, 320, 320, 1},   // portrait
        {17, 11, 3, 320, 320, 1},        // tiny upscale
        {4032, 3024, 0, 33, 17, 2},      // big frame, weird tiny input
        {2, 2, 0, 320, 320, 1},          // borderline
    };

    Rng rng;
    for (const ResampleCase& c : cases) {
        using namespace gn_resample;
        const Letterbox lb = compute_letterbox(c.src_w, c.src_h, c.in_w, c.in_h);
        const size_t out_size = static_cast<size_t>(c.in_w) * c.in_h * 3;
        Scratch scratch;

        // --- gray path ---
        {
            const int32_t stride = c.src_w + c.pad;
            const auto src = rng.bytes(static_cast<size_t>(stride) * c.src_h);
            TapTable tx, ty;
            build_axis_taps(c.src_w, lb.w, 1, tx);
            build_axis_taps(c.src_h, lb.h, 1, ty);
            std::vector<uint8_t> got(out_size, 0xAB), want(out_size, 0xAB);
            fill_letterbox_margins(got.data(), c.in_w, c.in_h, lb);
            fill_letterbox_margins(want.data(), c.in_w, c.in_h, lb);
            resample_gray_to_rgb(src.data(), stride, tx, ty, lb, c.in_w,
                                 got.data(), scratch);
            ref::gray_to_rgb(src.data(), stride, tx, ty, lb, c.in_w,
                             want.data());
            CHECK_MSG(got == want,
                      "gray %dx%d(+%d) -> %dx%d diverges from reference",
                      c.src_w, c.src_h, c.pad, c.in_w, c.in_h);
        }

        // --- YUV path ---
        {
            const int32_t y_stride = c.src_w + c.pad;
            const int32_t chroma_w = std::max(1, c.src_w / 2);
            const int32_t chroma_h = std::max(1, c.src_h / 2);
            const int32_t uv_stride = chroma_w * c.uv_pixel_stride + c.pad;
            const auto ysrc = rng.bytes(static_cast<size_t>(y_stride) * c.src_h);
            const auto usrc = rng.bytes(static_cast<size_t>(uv_stride) * chroma_h);
            const auto vsrc = rng.bytes(static_cast<size_t>(uv_stride) * chroma_h);
            TapTable tx, ty, tcx, tcy;
            build_axis_taps(c.src_w, lb.w, 1, tx);
            build_axis_taps(c.src_h, lb.h, 1, ty);
            build_axis_taps(chroma_w, lb.w, c.uv_pixel_stride, tcx);
            build_axis_taps(chroma_h, lb.h, 1, tcy);
            std::vector<uint8_t> got(out_size, 0xAB), want(out_size, 0xAB);
            fill_letterbox_margins(got.data(), c.in_w, c.in_h, lb);
            fill_letterbox_margins(want.data(), c.in_w, c.in_h, lb);
            resample_yuv_to_rgb(ysrc.data(), usrc.data(), vsrc.data(),
                                y_stride, uv_stride, tx, ty, tcx, tcy, lb,
                                c.in_w, got.data(), scratch);
            ref::yuv_to_rgb(ysrc.data(), usrc.data(), vsrc.data(), y_stride,
                            uv_stride, tx, ty, tcx, tcy, lb, c.in_w,
                            want.data());
            CHECK_MSG(got == want,
                      "yuv %dx%d(+%d,ps%d) -> %dx%d diverges from reference",
                      c.src_w, c.src_h, c.pad, c.uv_pixel_stride, c.in_w,
                      c.in_h);
        }

        // --- BGRA path ---
        {
            const int32_t stride = c.src_w * 4 + c.pad;
            const auto src = rng.bytes(static_cast<size_t>(stride) * c.src_h);
            TapTable tx, ty;
            build_axis_taps(c.src_w, lb.w, 4, tx);
            build_axis_taps(c.src_h, lb.h, 1, ty);
            std::vector<uint8_t> got(out_size, 0xAB), want(out_size, 0xAB);
            fill_letterbox_margins(got.data(), c.in_w, c.in_h, lb);
            fill_letterbox_margins(want.data(), c.in_w, c.in_h, lb);
            resample_bgra_to_rgb(src.data(), stride, tx, ty, lb, c.in_w,
                                 got.data(), scratch);
            ref::bgra_to_rgb(src.data(), stride, tx, ty, lb, c.in_w,
                             want.data());
            CHECK_MSG(got == want,
                      "bgra %dx%d(+%d) -> %dx%d diverges from reference",
                      c.src_w, c.src_h, c.pad, c.in_w, c.in_h);
        }
    }
}

void test_letterbox_margins_only_touch_margins() {
    using namespace gn_resample;
    const int32_t in_w = 320, in_h = 320;
    const Letterbox lb = compute_letterbox(1920, 1080, in_w, in_h);
    std::vector<uint8_t> buf(static_cast<size_t>(in_w) * in_h * 3, 0x5A);
    fill_letterbox_margins(buf.data(), in_w, in_h, lb);
    int32_t wrong = 0;
    for (int32_t y = 0; y < in_h; ++y) {
        for (int32_t x = 0; x < in_w; ++x) {
            const bool margin = y < lb.y0 || y >= lb.y0 + lb.h ||
                                x < lb.x0 || x >= lb.x0 + lb.w;
            const uint8_t expect = margin ? kPadGray : 0x5A;
            for (int32_t ch = 0; ch < 3; ++ch) {
                if (buf[(static_cast<size_t>(y) * in_w + x) * 3 + ch] !=
                    expect) {
                    ++wrong;
                }
            }
        }
    }
    CHECK_MSG(wrong == 0, "margin fill touched %d wrong bytes", wrong);
}

/// --bench: times the separable resampler against the reference on the
/// realistic hot case (1080p YUV -> 320x320). Run via bench.sh (-O2, no
/// sanitizers) - sanitized timings are meaningless.
void run_bench() {
    using namespace gn_resample;
    using Clock = std::chrono::steady_clock;
    const int32_t src_w = 1920, src_h = 1080, in_w = 320, in_h = 320;
    const int32_t chroma_w = src_w / 2, chroma_h = src_h / 2;
    const int32_t uv_stride = chroma_w * 2;
    Rng rng;
    const auto y = rng.bytes(static_cast<size_t>(src_w) * src_h);
    const auto u = rng.bytes(static_cast<size_t>(uv_stride) * chroma_h);
    const auto v = rng.bytes(static_cast<size_t>(uv_stride) * chroma_h);
    const Letterbox lb = compute_letterbox(src_w, src_h, in_w, in_h);
    TapTable tx, ty, tcx, tcy;
    build_axis_taps(src_w, lb.w, 1, tx);
    build_axis_taps(src_h, lb.h, 1, ty);
    build_axis_taps(chroma_w, lb.w, 2, tcx);
    build_axis_taps(chroma_h, lb.h, 1, tcy);
    std::vector<uint8_t> dst(static_cast<size_t>(in_w) * in_h * 3, 0);
    Scratch scratch;

    constexpr int kIters = 300;
    auto t0 = Clock::now();
    for (int i = 0; i < kIters; ++i) {
        resample_yuv_to_rgb(y.data(), u.data(), v.data(), src_w, uv_stride,
                            tx, ty, tcx, tcy, lb, in_w, dst.data(), scratch);
    }
    auto t1 = Clock::now();
    for (int i = 0; i < kIters; ++i) {
        ref::yuv_to_rgb(y.data(), u.data(), v.data(), src_w, uv_stride, tx,
                        ty, tcx, tcy, lb, in_w, dst.data());
    }
    auto t2 = Clock::now();
    const double sep_us =
        std::chrono::duration<double, std::micro>(t1 - t0).count() / kIters;
    const double ref_us =
        std::chrono::duration<double, std::micro>(t2 - t1).count() / kIters;
    std::printf(
        "yuv 1080p->320: separable%s %.1f us/frame, reference 2D %.1f "
        "us/frame (%.2fx)\n",
        GN_RESAMPLE_NEON ? "+NEON" : " (scalar)", sep_us, ref_us,
        ref_us / sep_us);
}

}  // namespace

int main(int argc, char** argv) {
    if (argc > 1 && std::string(argv[1]) == "--bench") {
        run_bench();
        return 0;
    }
    test_model_output_accepts_every_float();
    test_rotation_turns_pictures_and_boxes();
    test_context_lifecycle();
    test_first_frame_reports_no_motion();
    test_identical_frames_report_no_motion();
    test_full_change_reports_motion();
    test_dead_zone_suppresses_small_deltas();
    test_threshold_gates_motion_flag();
    test_threshold_range_ends();
    test_threshold_is_clamped();
    test_reset_clears_previous_frame();
    test_row_padding_does_not_skew_sampling();
    test_undersized_stride_is_clamped();
    test_bgra_luma_and_avg();
    test_bgra_null_frame_zeroes_outputs();
    test_bgra_matches_grayscale_pipeline();
    test_human_detect_smoke();
    test_human_bgra_matches_gray();
    test_tflite_fallbacks_without_model();
    test_tiny_and_odd_dimensions();
    test_resample_differential();
    test_letterbox_margins_only_touch_margins();

    if (g_failures == 0) {
        std::printf("OK: %d checks passed\n", g_checks);
        return 0;
    }
    std::printf("FAILED: %d of %d checks\n", g_failures, g_checks);
    return 1;
}
