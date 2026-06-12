#include "human_detector.h"
#include "motion_detector.h"
#include <cmath>
#include <cstring>

// Grid used for shape analysis.
static constexpr int32_t kGridCols = 8;
static constexpr int32_t kGridRows = 8;

// Downsampled dimensions (kDownW / kDownH) come from detector_context.h.

/// Compute vertical edge strength at a pixel in the downsampled buffer.
static inline int32_t vert_edge(const uint8_t* buf, int32_t x, int32_t y) {
    if (y <= 0 || y >= kDownH - 1) return 0;
    return std::abs(
        static_cast<int32_t>(buf[(y + 1) * kDownW + x]) -
        static_cast<int32_t>(buf[(y - 1) * kDownW + x])
    );
}

/// Compute horizontal edge strength at a pixel in the downsampled buffer.
static inline int32_t horiz_edge(const uint8_t* buf, int32_t x, int32_t y) {
    if (x <= 0 || x >= kDownW - 1) return 0;
    return std::abs(
        static_cast<int32_t>(buf[y * kDownW + (x + 1)]) -
        static_cast<int32_t>(buf[y * kDownW + (x - 1)])
    );
}

/// Downsample the (possibly row-padded) grayscale input to kDownW x kDownH.
/// `row_stride` is the byte stride between source rows (>= w).
static void downsample(
    const uint8_t* src, int32_t w, int32_t h, int32_t row_stride, uint8_t* dst
) {
    const float sx = static_cast<float>(w) / kDownW;
    const float sy = static_cast<float>(h) / kDownH;
    for (int32_t y = 0; y < kDownH; ++y) {
        const int32_t ry = static_cast<int32_t>(y * sy);
        for (int32_t x = 0; x < kDownW; ++x) {
            const int32_t rx = static_cast<int32_t>(x * sx);
            dst[y * kDownW + x] = src[ry * row_stride + rx];
        }
    }
}

HumanResult human_detect(
    DetectorContext* ctx,
    const uint8_t* grayscale,
    int32_t width,
    int32_t height,
    int32_t row_stride
) {
    HumanResult result{};
    result.human_detected = 0;
    result.detection_count = 0;
    result.confidence = 0.0f;

    if (ctx == nullptr || grayscale == nullptr || width <= 0 || height <= 0) {
        return result;
    }
    if (row_stride < width) {
        row_stride = width;
    }

    // We need motion diff data; if no previous frame exists, skip.
    if (!ctx->has_previous) {
        return result;
    }

    const uint8_t* diff = ctx->diff_buffer;

    // Downsample the grayscale frame into this context's scratch buffer.
    uint8_t* gray_down = ctx->gray_down;
    downsample(grayscale, width, height, row_stride, gray_down);

    const int32_t cell_w = kDownW / kGridCols;
    const int32_t cell_h = kDownH / kGridRows;

    // Per-cell: change count, vertical edge sum, horizontal edge sum.
    float cell_change[kGridRows][kGridCols];
    float cell_vedge[kGridRows][kGridCols];
    float cell_hedge[kGridRows][kGridCols];
    std::memset(cell_change, 0, sizeof(cell_change));
    std::memset(cell_vedge, 0, sizeof(cell_vedge));
    std::memset(cell_hedge, 0, sizeof(cell_hedge));

    static constexpr int32_t kDiffThreshold = 15;

    for (int32_t gy = 0; gy < kGridRows; ++gy) {
        for (int32_t gx = 0; gx < kGridCols; ++gx) {
            const int32_t x0 = gx * cell_w;
            const int32_t y0 = gy * cell_h;
            int32_t changed = 0;
            int32_t ve_sum = 0;
            int32_t he_sum = 0;
            for (int32_t cy = 0; cy < cell_h; ++cy) {
                for (int32_t cx = 0; cx < cell_w; ++cx) {
                    const int32_t px = x0 + cx;
                    const int32_t py = y0 + cy;
                    if (diff[py * kDownW + px] > kDiffThreshold) {
                        ++changed;
                    }
                    ve_sum += vert_edge(gray_down, px, py);
                    he_sum += horiz_edge(gray_down, px, py);
                }
            }
            const float pixels = static_cast<float>(cell_w * cell_h);
            cell_change[gy][gx] = static_cast<float>(changed) / pixels;
            cell_vedge[gy][gx] = static_cast<float>(ve_sum) / pixels;
            cell_hedge[gy][gx] = static_cast<float>(he_sum) / pixels;
        }
    }

    // Find columns with significant change and analyze vertical extent.
    int32_t detections = 0;
    float best_conf = 0.0f;

    // Slide a 2-column-wide window across the grid.
    for (int32_t col = 0; col < kGridCols - 1; ++col) {
        int32_t top_row = -1;
        int32_t bot_row = -1;
        float total_vedge = 0.0f;
        float total_hedge = 0.0f;
        float change_sum = 0.0f;

        for (int32_t row = 0; row < kGridRows; ++row) {
            const float ch =
                (cell_change[row][col] + cell_change[row][col + 1]) * 0.5f;
            if (ch > 0.05f) {
                if (top_row < 0) top_row = row;
                bot_row = row;
            }
            total_vedge += cell_vedge[row][col] + cell_vedge[row][col + 1];
            total_hedge += cell_hedge[row][col] + cell_hedge[row][col + 1];
            change_sum += ch;
        }

        if (top_row < 0) continue;

        const int32_t span = bot_row - top_row + 1;
        const float vert_extent =
            static_cast<float>(span) / static_cast<float>(kGridRows);

        // Width/height ratio of the changed region.
        const float region_w = 2.0f / kGridCols;
        const float region_h = vert_extent;
        const float ratio =
            (region_h > 0.001f) ? (region_w / region_h) : 0.0f;

        // Scoring.
        float score = 0.0f;

        // Vertical extent: human should span >40% of frame height.
        if (vert_extent > 0.4f) {
            score += 0.35f * std::fmin(vert_extent / 0.8f, 1.0f);
        }

        // Width/height ratio in human range (0.3 - 0.7).
        if (ratio >= 0.3f && ratio <= 0.7f) {
            score += 0.25f;
        } else if (ratio > 0.15f && ratio < 1.0f) {
            score += 0.10f;
        }

        // Vertical edges dominate horizontal (upright posture).
        if (total_hedge > 0.001f) {
            const float edge_ratio = total_vedge / (total_vedge + total_hedge);
            if (edge_ratio > 0.5f) {
                score += 0.25f * std::fmin((edge_ratio - 0.5f) * 4.0f, 1.0f);
            }
        }

        // Significant change mass.
        if (change_sum > 0.5f) {
            score += 0.15f * std::fmin(change_sum / 2.0f, 1.0f);
        }

        if (score > 0.5f) {
            ++detections;
            if (score > best_conf) {
                best_conf = score;
            }
        }
    }

    result.detection_count = detections;
    result.confidence = best_conf;
    result.human_detected = (detections > 0) ? 1 : 0;

    return result;
}
