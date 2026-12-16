#pragma once

#include "bridge.h"
#include "detector_context.h"

/// Detect human-shaped regions using vertical edge density analysis on
/// `ctx`'s motion diff buffer and the current grayscale frame. Must be
/// called after motion_detect() on the same context and frame.
/// `row_stride` is the byte stride between rows of `grayscale` (>= width).
HumanResult human_detect(
    DetectorContext* ctx,
    const uint8_t* grayscale,
    int32_t width,
    int32_t height,
    int32_t row_stride
);

/// human_detect() on a BGRA frame, after motion_detect_bgra(). The gray value of
/// a sample is (R + 2G + B) / 4.
HumanResult human_detect_bgra(
    DetectorContext* ctx,
    const uint8_t* bgra,
    int32_t width,
    int32_t height,
    int32_t bytes_per_row
);
