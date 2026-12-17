#ifndef DUET_MEDIA_MODEL_OUTPUT_H_
#define DUET_MEDIA_MODEL_OUTPUT_H_

#include <cstdint>

/// A detection model returns whole numbers as floats. A broken model or a
/// failed conversion can return anything, and turning NaN or a huge float into
/// an int is undefined. These functions accept every float.
namespace model_output {

/// How many of `capacity` slots are filled. 0 when `reported` is not a count.
inline int32_t slot_count(float reported, int32_t capacity) {
    if (!(reported >= 0.0f)) {
        return 0;
    }
    if (reported >= static_cast<float>(capacity)) {
        return capacity;
    }
    return static_cast<int32_t>(reported);
}

/// The class id in `reported`, or -1 when it is none.
inline int32_t class_id(float reported) {
    constexpr float kLimit = 1000000.0f;
    if (!(reported >= 0.0f && reported < kLimit)) {
        return -1;
    }
    return static_cast<int32_t>(reported);
}

/// Limits a coordinate to the frame. NaN becomes 0.
inline float clamp01(float value) {
    if (!(value > 0.0f)) {
        return 0.0f;
    }
    return value > 1.0f ? 1.0f : value;
}

}  // namespace model_output

#endif  // DUET_MEDIA_MODEL_OUTPUT_H_
