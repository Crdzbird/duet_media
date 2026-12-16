#pragma once

// Separable letterboxed bilinear resampler for the detection preprocessor.
//
// Header-only and free of any TFLite dependency, so the host test harness
// (tools/native_tests) can differential-test it - including the NEON path,
// which host arm64 exercises natively - without linking the interpreter.
//
// Math contract: bit-exact with the original 2D bilerp-per-pixel loops.
// Both decompose the same way - a Q8 horizontal blend producing
// (256-fx)*p0 + fx*p1 (<= 65280, fits u16), then a Q8 vertical blend
// ((256-fy)*top + fy*bot + 2^15) >> 16 - the separable form just computes
// each horizontal row once (cached across the 1-2 destination rows that
// consume it) instead of twice per output pixel, and the vertical blend
// runs over contiguous u16 rows, which NEON eats 8 lanes at a time
// (vmull/vmlal + vrshrn - the rounding shift matches the scalar +2^15>>16
// exactly).
//
// Consumed by object_detector.cpp; keep the Android and iOS copies of this
// file identical (tools/check_native_sync.sh guards it).

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <vector>

#if defined(__ARM_NEON) || defined(__ARM_NEON__)
#include <arm_neon.h>
#define GN_RESAMPLE_NEON 1
#else
#define GN_RESAMPLE_NEON 0
#endif

namespace gn_resample {

/// Conventional letterbox pad gray.
constexpr uint8_t kPadGray = 114;

/// One destination sample's source taps: two (pixel-stride-baked) source
/// indices and the Q8 weight of i1; (256 - f) is the weight of i0.
struct AxisTap {
    int32_t i0;
    int32_t i1;
    int32_t f;
};

/// Cached tap table. Rebuilt only when (src, dst, pixel_stride) change -
/// camera dimensions are fixed for a session, so this runs once, not per
/// frame. The pixel stride is baked into the tap indices, which is why it
/// is part of the cache key (a stale table would double-multiply it).
struct TapTable {
    std::vector<AxisTap> taps;
    int32_t src = -1;
    int32_t dst = -1;
    int32_t pixel_stride = -1;
};

/// Letterbox geometry: the source frame is scaled by
/// min(in_w/src_w, in_h/src_h), centered on the model input, and the
/// margins are filled with kPadGray.
struct Letterbox {
    int32_t x0 = 0;  // left padding, input pixels
    int32_t y0 = 0;  // top padding, input pixels
    int32_t w = 0;   // scaled content width, input pixels
    int32_t h = 0;   // scaled content height, input pixels
};

inline Letterbox compute_letterbox(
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

/// Precomputes one axis of the resample using the center-aligned mapping
/// src = (dst + 0.5) * src_size / dst_size - 0.5 (clamped at the borders).
/// No-op when `table` already holds this (src, dst, pixel_stride) key.
inline void build_axis_taps(int32_t src_size, int32_t dst_size,
                            int32_t pixel_stride, TapTable& table) {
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
/// The content region is fully overwritten by the resample every frame, so
/// filling it here would be wasted work.
inline void fill_letterbox_margins(
    uint8_t* dst, int32_t in_w, int32_t in_h, const Letterbox& lb) {
    std::memset(dst, kPadGray, static_cast<size_t>(lb.y0) * in_w * 3);
    const int32_t bottom = lb.y0 + lb.h;
    std::memset(dst + static_cast<size_t>(bottom) * in_w * 3, kPadGray,
                static_cast<size_t>(in_h - bottom) * in_w * 3);
    const int32_t right = lb.x0 + lb.w;
    for (int32_t y = lb.y0; y < bottom; ++y) {
        uint8_t* row = dst + static_cast<size_t>(y) * in_w * 3;
        std::memset(row, kPadGray, static_cast<size_t>(lb.x0) * 3);
        std::memset(row + static_cast<size_t>(right) * 3, kPadGray,
                    static_cast<size_t>(in_w - right) * 3);
    }
}

// ---------------------------------------------------------------------------
// Separable engine internals
// ---------------------------------------------------------------------------

/// Horizontal pass: one channel of one source row into dst_w Q8-blended u16
/// samples. `channel_offset` selects the byte within a pixel (0 for planar
/// data; 0/1/2 for BGRA whose 4-byte stride is baked into the taps).
inline void hpass_u16(const uint8_t* src_row, const AxisTap* taps,
                      int32_t dst_w, int32_t channel_offset, uint16_t* out) {
    for (int32_t x = 0; x < dst_w; ++x) {
        const AxisTap t = taps[x];
        out[x] = static_cast<uint16_t>(
            (256 - t.f) * src_row[t.i0 + channel_offset] +
            t.f * src_row[t.i1 + channel_offset]);
    }
}

/// Vertical blend of two horizontal-pass rows into u8:
/// ((256-fy)*top + fy*bot + 2^15) >> 16. The NEON vrshrn (rounding narrow
/// shift) is exactly the scalar +2^15 >> 16.
inline void vblend_u8(const uint16_t* top, const uint16_t* bot, int32_t fy,
                      int32_t n, uint8_t* out) {
    const int32_t wt = 256 - fy;
    int32_t x = 0;
#if GN_RESAMPLE_NEON
    const uint16_t wt16 = static_cast<uint16_t>(wt);
    const uint16_t wb16 = static_cast<uint16_t>(fy);
    for (; x + 8 <= n; x += 8) {
        const uint16x8_t t = vld1q_u16(top + x);
        const uint16x8_t b = vld1q_u16(bot + x);
        uint32x4_t lo = vmull_n_u16(vget_low_u16(t), wt16);
        uint32x4_t hi = vmull_n_u16(vget_high_u16(t), wt16);
        lo = vmlal_n_u16(lo, vget_low_u16(b), wb16);
        hi = vmlal_n_u16(hi, vget_high_u16(b), wb16);
        const uint16x4_t rlo = vrshrn_n_u32(lo, 16);
        const uint16x4_t rhi = vrshrn_n_u32(hi, 16);
        vst1_u8(out + x, vmovn_u16(vcombine_u16(rlo, rhi)));
    }
#endif
    for (; x < n; ++x) {
        out[x] = static_cast<uint8_t>(
            (wt * top[x] + fy * bot[x] + (1 << 15)) >> 16);
    }
}

/// Two-slot cache of horizontal-pass rows for one channel. Destination rows
/// are walked top-down, so their (i0, i1) source-row pairs advance
/// monotonically and each source row's horizontal pass runs once.
struct RowCache {
    std::vector<uint16_t> row[2];
    int32_t src_index[2] = {-1, -1};

    void invalidate(int32_t dst_w) {
        if (static_cast<int32_t>(row[0].size()) != dst_w) {
            row[0].assign(static_cast<size_t>(dst_w), 0);
            row[1].assign(static_cast<size_t>(dst_w), 0);
        }
        src_index[0] = -1;
        src_index[1] = -1;
    }

    /// Returns horizontal-pass rows for source rows `a` and `b` (b may equal
    /// a at the borders), computing misses via `compute(src_row_index, out)`.
    /// Both pointers stay valid until the next get2 - the second fill can
    /// never evict the first's slot.
    template <typename ComputeFn>
    void get2(int32_t a, int32_t b, ComputeFn&& compute,
              const uint16_t** top, const uint16_t** bot) {
        int sa = find(a);
        if (sa < 0) {
            const int sb_existing = find(b);
            sa = sb_existing == 0 ? 1 : 0;  // never evict b's slot
            compute(a, row[sa].data());
            src_index[sa] = a;
        }
        int sb = find(b);
        if (sb < 0) {
            sb = 1 - sa;
            compute(b, row[sb].data());
            src_index[sb] = b;
        }
        *top = row[sa].data();
        *bot = row[sb].data();
    }

private:
    int find(int32_t idx) const {
        if (src_index[0] == idx) return 0;
        if (src_index[1] == idx) return 1;
        return -1;
    }
};

/// Per-stream scratch: row caches for up to three channels plus blended u8
/// lines. Owned by the caller (one per detector context) so concurrent
/// streams never share buffers; every vector is grow-only and reused across
/// frames.
struct Scratch {
    RowCache c0, c1, c2;
    std::vector<uint8_t> line0, line1, line2;

    void prepare(int32_t dst_w) {
        c0.invalidate(dst_w);
        c1.invalidate(dst_w);
        c2.invalidate(dst_w);
        if (static_cast<int32_t>(line0.size()) != dst_w) {
            line0.assign(static_cast<size_t>(dst_w), 0);
            line1.assign(static_cast<size_t>(dst_w), 0);
            line2.assign(static_cast<size_t>(dst_w), 0);
        }
    }
};

inline uint8_t clamp_u8(int32_t v) {
    return static_cast<uint8_t>(v < 0 ? 0 : (v > 255 ? 255 : v));
}

// ---------------------------------------------------------------------------
// Entry points - resample the frame into the letterbox content region of an
// in_w x in_h x3 RGB buffer (margins are the caller's, via
// fill_letterbox_margins).
// ---------------------------------------------------------------------------

/// Grayscale Y-plane, expanded to R=G=B.
/// `tx` baked with pixel stride 1 over width, `ty` over height.
inline void resample_gray_to_rgb(
    const uint8_t* y_plane, int32_t row_stride,
    const TapTable& tx, const TapTable& ty, const Letterbox& lb,
    int32_t in_w, uint8_t* dst, Scratch& scratch) {
    scratch.prepare(lb.w);
    const AxisTap* xt = tx.taps.data();
    for (int32_t y = 0; y < lb.h; ++y) {
        const AxisTap tyt = ty.taps[y];
        const uint16_t* top;
        const uint16_t* bot;
        scratch.c0.get2(
            tyt.i0, tyt.i1,
            [&](int32_t r, uint16_t* out) {
                hpass_u16(y_plane + static_cast<size_t>(r) * row_stride,
                          xt, lb.w, 0, out);
            },
            &top, &bot);
        uint8_t* line = scratch.line0.data();
        vblend_u8(top, bot, tyt.f, lb.w, line);

        uint8_t* out = dst + (static_cast<size_t>(lb.y0 + y) * in_w + lb.x0) * 3;
        int32_t x = 0;
#if GN_RESAMPLE_NEON
        for (; x + 8 <= lb.w; x += 8) {
            const uint8x8_t v = vld1_u8(line + x);
            const uint8x8x3_t rgb = {{v, v, v}};
            vst3_u8(out + static_cast<size_t>(x) * 3, rgb);
        }
#endif
        for (; x < lb.w; ++x) {
            const uint8_t v = line[x];
            out[x * 3 + 0] = v;
            out[x * 3 + 1] = v;
            out[x * 3 + 2] = v;
        }
    }
}

/// Full YUV 4:2:0 with BT.601 (full-range) conversion during the resample.
/// `tx`/`ty` are the luma tables; `tcx` is baked with the chroma pixel
/// stride, `tcy` maps destination rows onto the half-res chroma plane.
inline void resample_yuv_to_rgb(
    const uint8_t* y_plane, const uint8_t* u_plane, const uint8_t* v_plane,
    int32_t y_row_stride, int32_t uv_row_stride,
    const TapTable& tx, const TapTable& ty,
    const TapTable& tcx, const TapTable& tcy, const Letterbox& lb,
    int32_t in_w, uint8_t* dst, Scratch& scratch) {
    scratch.prepare(lb.w);
    const AxisTap* xt = tx.taps.data();
    const AxisTap* cxt = tcx.taps.data();
    for (int32_t y = 0; y < lb.h; ++y) {
        const AxisTap tyt = ty.taps[y];
        const AxisTap tct = tcy.taps[y];
        const uint16_t* ytop;
        const uint16_t* ybot;
        const uint16_t* utop;
        const uint16_t* ubot;
        const uint16_t* vtop;
        const uint16_t* vbot;
        scratch.c0.get2(
            tyt.i0, tyt.i1,
            [&](int32_t r, uint16_t* out) {
                hpass_u16(y_plane + static_cast<size_t>(r) * y_row_stride,
                          xt, lb.w, 0, out);
            },
            &ytop, &ybot);
        scratch.c1.get2(
            tct.i0, tct.i1,
            [&](int32_t r, uint16_t* out) {
                hpass_u16(u_plane + static_cast<size_t>(r) * uv_row_stride,
                          cxt, lb.w, 0, out);
            },
            &utop, &ubot);
        scratch.c2.get2(
            tct.i0, tct.i1,
            [&](int32_t r, uint16_t* out) {
                hpass_u16(v_plane + static_cast<size_t>(r) * uv_row_stride,
                          cxt, lb.w, 0, out);
            },
            &vtop, &vbot);

        uint8_t* yl = scratch.line0.data();
        uint8_t* ul = scratch.line1.data();
        uint8_t* vl = scratch.line2.data();
        vblend_u8(ytop, ybot, tyt.f, lb.w, yl);
        vblend_u8(utop, ubot, tct.f, lb.w, ul);
        vblend_u8(vtop, vbot, tct.f, lb.w, vl);

        uint8_t* out = dst + (static_cast<size_t>(lb.y0 + y) * in_w + lb.x0) * 3;
        int32_t x = 0;
#if GN_RESAMPLE_NEON
        // Full-range BT.601, 8 pixels per iteration. Bit-exact with the
        // scalar tail: vshrq_n_s32 is an arithmetic shift (matching C++ >>
        // on negative values) and vqmovun_s16 saturates to [0,255] exactly
        // like clamp_u8. Intermediates fit comfortably: |1436*V| <= 184k
        // in i32, and the shifted terms keep R/G/B within [-436, 691] in
        // i16 before the final unsigned saturation.
        for (; x + 8 <= lb.w; x += 8) {
            const int16x8_t Y16 = vreinterpretq_s16_u16(vmovl_u8(vld1_u8(yl + x)));
            const int16x8_t U16 = vsubq_s16(
                vreinterpretq_s16_u16(vmovl_u8(vld1_u8(ul + x))),
                vdupq_n_s16(128));
            const int16x8_t V16 = vsubq_s16(
                vreinterpretq_s16_u16(vmovl_u8(vld1_u8(vl + x))),
                vdupq_n_s16(128));

            // Per-term i32 products, >>10, back to i16.
            const int32x4_t v_lo = vmovl_s16(vget_low_s16(V16));
            const int32x4_t v_hi = vmovl_s16(vget_high_s16(V16));
            const int32x4_t u_lo = vmovl_s16(vget_low_s16(U16));
            const int32x4_t u_hi = vmovl_s16(vget_high_s16(U16));

            const int16x8_t rterm = vcombine_s16(
                vmovn_s32(vshrq_n_s32(vmulq_n_s32(v_lo, 1436), 10)),
                vmovn_s32(vshrq_n_s32(vmulq_n_s32(v_hi, 1436), 10)));
            const int16x8_t gterm = vcombine_s16(
                vmovn_s32(vshrq_n_s32(
                    vmlaq_n_s32(vmulq_n_s32(u_lo, 352), v_lo, 731), 10)),
                vmovn_s32(vshrq_n_s32(
                    vmlaq_n_s32(vmulq_n_s32(u_hi, 352), v_hi, 731), 10)));
            const int16x8_t bterm = vcombine_s16(
                vmovn_s32(vshrq_n_s32(vmulq_n_s32(u_lo, 1815), 10)),
                vmovn_s32(vshrq_n_s32(vmulq_n_s32(u_hi, 1815), 10)));

            const uint8x8x3_t rgb = {{
                vqmovun_s16(vaddq_s16(Y16, rterm)),
                vqmovun_s16(vsubq_s16(Y16, gterm)),
                vqmovun_s16(vaddq_s16(Y16, bterm)),
            }};
            vst3_u8(out + static_cast<size_t>(x) * 3, rgb);
        }
#endif
        for (; x < lb.w; ++x) {
            const int32_t Y = yl[x];
            const int32_t U = ul[x] - 128;
            const int32_t V = vl[x] - 128;
            // Full-range BT.601 integer approximation (x1024 fixed point).
            out[x * 3 + 0] = clamp_u8(Y + ((1436 * V) >> 10));
            out[x * 3 + 1] = clamp_u8(Y - ((352 * U + 731 * V) >> 10));
            out[x * 3 + 2] = clamp_u8(Y + ((1815 * U) >> 10));
        }
    }
}

/// 32-bit BGRA, swizzled to RGB. `tx` baked with pixel stride 4.
inline void resample_bgra_to_rgb(
    const uint8_t* bgra, int32_t row_stride_bytes,
    const TapTable& tx, const TapTable& ty, const Letterbox& lb,
    int32_t in_w, uint8_t* dst, Scratch& scratch) {
    scratch.prepare(lb.w);
    const AxisTap* xt = tx.taps.data();
    for (int32_t y = 0; y < lb.h; ++y) {
        const AxisTap tyt = ty.taps[y];
        // Three channels over the same source rows: each cache computes its
        // own channel (R=2, G=1, B=0 within the BGRA pixel).
        const uint16_t* rtop;
        const uint16_t* rbot;
        const uint16_t* gtop;
        const uint16_t* gbot;
        const uint16_t* btop;
        const uint16_t* bbot;
        scratch.c0.get2(
            tyt.i0, tyt.i1,
            [&](int32_t r, uint16_t* out) {
                hpass_u16(bgra + static_cast<size_t>(r) * row_stride_bytes,
                          xt, lb.w, 2, out);
            },
            &rtop, &rbot);
        scratch.c1.get2(
            tyt.i0, tyt.i1,
            [&](int32_t r, uint16_t* out) {
                hpass_u16(bgra + static_cast<size_t>(r) * row_stride_bytes,
                          xt, lb.w, 1, out);
            },
            &gtop, &gbot);
        scratch.c2.get2(
            tyt.i0, tyt.i1,
            [&](int32_t r, uint16_t* out) {
                hpass_u16(bgra + static_cast<size_t>(r) * row_stride_bytes,
                          xt, lb.w, 0, out);
            },
            &btop, &bbot);

        uint8_t* rl = scratch.line0.data();
        uint8_t* gl = scratch.line1.data();
        uint8_t* bl = scratch.line2.data();
        vblend_u8(rtop, rbot, tyt.f, lb.w, rl);
        vblend_u8(gtop, gbot, tyt.f, lb.w, gl);
        vblend_u8(btop, bbot, tyt.f, lb.w, bl);

        uint8_t* out = dst + (static_cast<size_t>(lb.y0 + y) * in_w + lb.x0) * 3;
        int32_t x = 0;
#if GN_RESAMPLE_NEON
        for (; x + 8 <= lb.w; x += 8) {
            const uint8x8x3_t rgb = {{vld1_u8(rl + x), vld1_u8(gl + x),
                                      vld1_u8(bl + x)}};
            vst3_u8(out + static_cast<size_t>(x) * 3, rgb);
        }
#endif
        for (; x < lb.w; ++x) {
            out[x * 3 + 0] = rl[x];
            out[x * 3 + 1] = gl[x];
            out[x * 3 + 2] = bl[x];
        }
    }
}

}  // namespace gn_resample
