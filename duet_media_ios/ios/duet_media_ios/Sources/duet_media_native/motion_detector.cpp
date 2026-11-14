#include "motion_detector.h"
#include <cmath>
#include <cstring>

/// Downsample a (possibly row-padded) Y-plane to kDownW x kDownH by
/// nearest-neighbor sampling. `row_stride` is the byte distance between the
/// start of consecutive source rows; it is >= src_w whenever the hardware
/// pads rows. Indexing by row_stride (not src_w) is what keeps the sample
/// columns aligned on devices that pad the Y-plane.
static void downsample(
    const uint8_t* src,
    int32_t src_w,
    int32_t src_h,
    int32_t row_stride,
    uint8_t* dst
) {
    const float step_x = static_cast<float>(src_w) / kDownW;
    const float step_y = static_cast<float>(src_h) / kDownH;

    for (int32_t y = 0; y < kDownH; ++y) {
        const int32_t src_y = static_cast<int32_t>(y * step_y);
        const int32_t src_row = src_y * row_stride;
        const int32_t dst_row = y * kDownW;
        for (int32_t x = 0; x < kDownW; ++x) {
            const int32_t src_x = static_cast<int32_t>(x * step_x);
            dst[dst_row + x] = src[src_row + src_x];
        }
    }
}

/// Downsample a (possibly row-padded) 32-bit BGRA frame to kDownW x kDownH
/// luma by nearest-neighbor sampling, converting each sampled pixel with the
/// integer BT.601 weights (299 R + 587 G + 114 B) / 1000 — the same channel
/// order detect_objects_bgra's swizzle reads (B=0, G=1, R=2, A=3).
/// `bytes_per_row` is the byte distance between source rows (>= src_w * 4).
/// Returns the sum of the sampled luma values so callers can derive the
/// average luminance without a second pass.
static int64_t downsample_bgra(
    const uint8_t* src,
    int32_t src_w,
    int32_t src_h,
    int32_t bytes_per_row,
    uint8_t* dst
) {
    const float step_x = static_cast<float>(src_w) / kDownW;
    const float step_y = static_cast<float>(src_h) / kDownH;

    int64_t luma_sum = 0;
    for (int32_t y = 0; y < kDownH; ++y) {
        const uint8_t* src_row =
            src + static_cast<int64_t>(static_cast<int32_t>(y * step_y)) *
                      bytes_per_row;
        const int32_t dst_row = y * kDownW;
        for (int32_t x = 0; x < kDownW; ++x) {
            const int32_t sx = static_cast<int32_t>(x * step_x) * 4;
            const int32_t luma = (299 * src_row[sx + 2] +
                                  587 * src_row[sx + 1] +
                                  114 * src_row[sx]) / 1000;
            dst[dst_row + x] = static_cast<uint8_t>(luma);
            luma_sum += luma;
        }
    }
    return luma_sum;
}

/// Shared frame-differencing core. Compares ctx->curr_frame (already filled
/// by one of the downsample passes above) against ctx->prev_frame, fills
/// ctx->diff_buffer (consumed by human_detect), and rotates current into
/// previous. Both motion_detect() and motion_detect_bgra() funnel here so
/// the two entry points stay byte-for-byte equivalent past the downsample.
/// Reads the IEEE-754 bits rather than calling std::isnan: the Apple
/// builds compile with -ffast-math, which lets the compiler assume that no
/// float is NaN or infinite and fold std::isnan and std::isinf to false.
float motion_threshold_clamp(float threshold) {
    uint32_t bits = 0;
    std::memcpy(&bits, &threshold, sizeof(bits));
    if ((bits & 0x7F800000u) == 0x7F800000u) {
        if ((bits & 0x007FFFFFu) != 0u) {
            return kDefaultMotionThreshold;
        }
        return (bits & 0x80000000u) != 0u ? 0.0f : 1.0f;
    }
    if (threshold < 0.0f) {
        return 0.0f;
    }
    if (threshold > 1.0f) {
        return 1.0f;
    }
    return threshold;
}

static MotionResult diff_against_previous(
    DetectorContext* ctx,
    float threshold,
    int32_t dead_zone
) {
    MotionResult result{};

    if (!ctx->has_previous) {
        // First frame — store and return no motion.
        std::memcpy(ctx->prev_frame, ctx->curr_frame, kDownSize);
        std::memset(ctx->diff_buffer, 0, kDownSize);
        ctx->has_previous = true;
        return result;
    }

    // Compute absolute differences and count changed pixels.
    int32_t changed = 0;
    for (int32_t i = 0; i < kDownSize; ++i) {
        const int32_t diff = std::abs(
            static_cast<int32_t>(ctx->curr_frame[i]) -
            static_cast<int32_t>(ctx->prev_frame[i])
        );
        ctx->diff_buffer[i] = static_cast<uint8_t>(diff > 255 ? 255 : diff);
        if (diff > dead_zone) {
            ++changed;
        }
    }

    result.change_percentage =
        static_cast<float>(changed) / static_cast<float>(kDownSize);
    result.motion_detected =
        (result.change_percentage > motion_threshold_clamp(threshold)) ? 1 : 0;

    // Store current as previous for next call.
    std::memcpy(ctx->prev_frame, ctx->curr_frame, kDownSize);

    return result;
}

MotionResult motion_detect(
    DetectorContext* ctx,
    const uint8_t* y_plane,
    int32_t width,
    int32_t height,
    int32_t row_stride,
    float threshold,
    int32_t dead_zone
) {
    if (ctx == nullptr || y_plane == nullptr || width <= 0 || height <= 0) {
        return MotionResult{};
    }
    // A stride smaller than the width would read garbage; clamp up to width.
    if (row_stride < width) {
        row_stride = width;
    }

    // Downsample current frame into this context's scratch buffer.
    downsample(y_plane, width, height, row_stride, ctx->curr_frame);

    return diff_against_previous(ctx, threshold, dead_zone);
}

MotionResult motion_detect_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t bytes_per_row,
    float threshold,
    int32_t dead_zone,
    float* out_avg_luma
) {
    if (out_avg_luma != nullptr) {
        *out_avg_luma = 0.0f;
    }
    if (ctx == nullptr || bgra == nullptr || width <= 0 || height <= 0) {
        return MotionResult{};
    }
    // A stride smaller than a packed row would read garbage; clamp up.
    if (bytes_per_row < width * 4) {
        bytes_per_row = width * 4;
    }

    // Downsample with BGRA -> luma conversion into the scratch buffer; the
    // luma sum of the sampled grid falls out of the same pass for free.
    const int64_t luma_sum =
        downsample_bgra(bgra, width, height, bytes_per_row, ctx->curr_frame);
    if (out_avg_luma != nullptr) {
        *out_avg_luma = static_cast<float>(luma_sum) /
                        (static_cast<float>(kDownSize) * 255.0f);
    }

    return diff_against_previous(ctx, threshold, dead_zone);
}

void motion_reset(DetectorContext* ctx) {
    if (ctx == nullptr) {
        return;
    }
    std::memset(ctx->prev_frame, 0, kDownSize);
    std::memset(ctx->curr_frame, 0, kDownSize);
    std::memset(ctx->diff_buffer, 0, kDownSize);
    ctx->has_previous = false;
}
