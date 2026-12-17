#pragma once

#include <cstdint>

// Downsampled analysis resolution. All detectors operate on a fixed
// 160x120 luminance buffer regardless of the source frame size, so the
// per-pixel work is constant and independent of capture resolution.
constexpr int32_t kDownW = 160;
constexpr int32_t kDownH = 120;
constexpr int32_t kDownSize = kDownW * kDownH;

/// Per-stream detector state.
///
/// Each concurrent camera stream (e.g. the front and back cameras of a
/// dual-camera session) MUST own a distinct context. Frame-differencing
/// state lives here - sharing one context across two interleaved streams
/// would diff the front frame against the back camera's previous frame.
///
/// Created with `detector_create()` and released with `detector_destroy()`.
struct DetectorContext {
    // Downsampled previous / current luminance frames (motion).
    uint8_t prev_frame[kDownSize];
    uint8_t curr_frame[kDownSize];
    // Absolute per-pixel difference of the last comparison; consumed by
    // human detection so it does not recompute the diff.
    uint8_t diff_buffer[kDownSize];
    // Downsampled grayscale scratch buffer for human edge analysis.
    uint8_t gray_down[kDownSize];
    // Whether prev_frame holds a valid frame to diff against.
    bool has_previous;
    // Opaque TFLite object-detector state (owned by object_detector.cpp).
    // void* so this header stays free of TFLite headers. nullptr when no model is loaded.
    void* object_detector = nullptr;
    // Clockwise turn that makes the frames upright: 0, 90, 180 or 270.
    int32_t rotation = 0;
    // Human-readable message for the most recent failure on this context
    // (empty string when the last operation succeeded). Exposed via
    // detector_last_error(); read it from the same thread that made the
    // failing call - the buffer is not synchronized.
    char last_error[256];
};
