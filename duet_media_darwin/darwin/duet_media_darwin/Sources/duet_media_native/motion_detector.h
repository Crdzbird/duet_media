#pragma once

#include "bridge.h"
#include "detector_context.h"

/// Motion threshold used when the caller's value is not a number.
constexpr float kDefaultMotionThreshold = 0.05f;

/// Maps a caller's motion threshold onto the range in which it has a
/// meaning: NaN becomes kDefaultMotionThreshold, values below 0 become 0
/// and values above 1 become 1. Both motion_detect() and
/// motion_detect_bgra() apply it, so every platform shares the same rule.
float motion_threshold_clamp(float threshold);

/// Detect motion by comparing the current Y-plane frame against the previous
/// frame stored in `ctx`. Returns change_percentage (0-1) and motion flag.
/// change_percentage is the fraction of the kDownW x kDownH luma grid whose
/// absolute change exceeds `dead_zone`; the flag is set when it is strictly
/// greater than motion_threshold_clamp(threshold).
/// `row_stride` is the byte stride between rows of `y_plane` (>= width).
MotionResult motion_detect(
    DetectorContext* ctx,
    const uint8_t* y_plane,
    int32_t width,
    int32_t height,
    int32_t row_stride,
    float threshold,
    int32_t dead_zone
);

/// Detect motion directly from a 32-bit BGRA frame: luma is computed per
/// sampled pixel during the downsample, then diffed through the same shared
/// core as motion_detect(). Also writes the average luminance (0-1) of the
/// sampled grid to `*out_avg_luma` (NULL is allowed and skipped).
/// `bytes_per_row` is the byte stride between rows (>= width * 4).
MotionResult motion_detect_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t bytes_per_row,
    float threshold,
    int32_t dead_zone,
    float* out_avg_luma
);

/// Clear `ctx`'s stored previous frame so the next call starts fresh.
void motion_reset(DetectorContext* ctx);
