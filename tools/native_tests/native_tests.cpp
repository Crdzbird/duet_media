// Host-compiled unit tests for the duet_media native detection core.
//
// Compiles the C++ sources from duet_media_android/android/src/main/cpp
// WITHOUT GUARD_NEST_TFLITE, so the motion/human detectors, the context
// lifecycle, and the bridge's TFLite-unavailable fallbacks are exercised on
// the host toolchain. The TFLite object-detector path needs a device build
// and is covered by the plugin's integration tests instead.
//
// Build & run: tools/native_tests/run_tests.sh
//
// Plain assert-style harness — no gtest dependency, so the suite runs
// anywhere a C++17 compiler exists (CI ubuntu/macos runners included).

#include "bridge.h"
#include "detector_context.h"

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
    // equivalent grayscale frames — the documented equivalence contract.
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

void test_tflite_fallbacks_without_model() {
    // This binary is built WITHOUT GUARD_NEST_TFLITE, so the bridge must
    // fail model loads with a message and return zero detections.
    DetectorContext* ctx = detector_create();
    CHECK(detector_load_model(ctx, "/nonexistent/model.tflite") == 0);
    CHECK_MSG(!std::string(detector_last_error(ctx)).empty(),
              "failed load must leave a readable error message");
    CHECK(detector_load_model(nullptr, "x") == 0);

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

}  // namespace

int main() {
    test_context_lifecycle();
    test_first_frame_reports_no_motion();
    test_identical_frames_report_no_motion();
    test_full_change_reports_motion();
    test_dead_zone_suppresses_small_deltas();
    test_threshold_gates_motion_flag();
    test_reset_clears_previous_frame();
    test_row_padding_does_not_skew_sampling();
    test_undersized_stride_is_clamped();
    test_bgra_luma_and_avg();
    test_bgra_null_frame_zeroes_outputs();
    test_bgra_matches_grayscale_pipeline();
    test_human_detect_smoke();
    test_tflite_fallbacks_without_model();
    test_tiny_and_odd_dimensions();

    if (g_failures == 0) {
        std::printf("OK: %d checks passed\n", g_checks);
        return 0;
    }
    std::printf("FAILED: %d of %d checks\n", g_failures, g_checks);
    return 1;
}
