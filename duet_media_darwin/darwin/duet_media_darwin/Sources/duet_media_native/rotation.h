#ifndef DUET_MEDIA_ROTATION_H_
#define DUET_MEDIA_ROTATION_H_

#include <cstddef>
#include <cstdint>

/// Camera frames arrive the way the sensor is built in, so a phone that is held
/// upright delivers them lying on their side, and models find much less in such
/// a picture. These functions turn the model input upright and the boxes back.
/// Angles are clockwise and in degrees.
namespace rotation {

/// `degrees` as 0, 90, 180 or 270. Anything else counts as 0.
inline int32_t quarter(int32_t degrees) {
    const int32_t turned = ((degrees % 360) + 360) % 360;
    return turned % 90 == 0 ? turned : 0;
}

/// Turns the `width` x `height` RGB picture `src` into `dst`, which is `height`
/// x `width` after 90 or 270 degrees.
inline void turn_rgb(const uint8_t* src, int32_t width, int32_t height,
                     int32_t degrees, uint8_t* dst) {
    ptrdiff_t first = 0;
    ptrdiff_t step_x = 3;
    ptrdiff_t step_y = static_cast<ptrdiff_t>(width) * 3;
    const ptrdiff_t row = step_y;
    int32_t columns = width;
    int32_t rows = height;
    if (degrees == 90) {
        first = row * (height - 1);
        step_x = -row;
        step_y = 3;
    } else if (degrees == 180) {
        first = row * height - 3;
        step_x = -3;
        step_y = -row;
    } else if (degrees == 270) {
        first = row - 3;
        step_x = row;
        step_y = -3;
    }
    if (degrees == 90 || degrees == 270) {
        columns = height;
        rows = width;
    }
    for (int32_t y = 0; y < rows; ++y) {
        const uint8_t* from = src + first + step_y * y;
        for (int32_t x = 0; x < columns; ++x) {
            dst[0] = from[0];
            dst[1] = from[1];
            dst[2] = from[2];
            dst += 3;
            from += step_x;
        }
    }
}

/// A box with sides from 0 to 1.
struct Box {
    float ymin;
    float xmin;
    float ymax;
    float xmax;
};

/// Where a box in a picture turned by `degrees` lies in the original picture.
inline Box turn_back(const Box& box, int32_t degrees) {
    switch (degrees) {
        case 90:
            return {1 - box.xmax, box.ymin, 1 - box.xmin, box.ymax};
        case 180:
            return {1 - box.ymax, 1 - box.xmax, 1 - box.ymin, 1 - box.xmin};
        case 270:
            return {box.xmin, 1 - box.ymax, box.xmax, 1 - box.ymin};
        default:
            return box;
    }
}

}  // namespace rotation

#endif  // DUET_MEDIA_ROTATION_H_
