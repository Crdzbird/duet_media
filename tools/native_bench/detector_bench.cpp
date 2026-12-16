#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <fstream>
#include <iterator>
#include <thread>
#include <vector>

#include "bridge.h"

/// CPU time of the whole process, all threads together, in milliseconds.
static double cpu_ms() {
    timespec t{};
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &t);
    return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

/// Runs the plugin's detector on one fixed BGRA image and prints the time per
/// inference, the CPU time per frame and every detection. With pace_ms above 0
/// a frame starts every pace_ms, as it does behind a camera.
///
/// Usage: detector_bench model image.bgra width height delegate threads runs
///        pace_ms
int main(int argc, char** argv) {
    if (argc != 9) {
        std::fprintf(stderr, "usage: %s model image w h delegate threads runs "
                     "pace_ms\n", argv[0]);
        return 2;
    }
    const int32_t width = std::atoi(argv[3]);
    const int32_t height = std::atoi(argv[4]);
    const int32_t delegate = std::atoi(argv[5]);
    const int32_t threads = std::atoi(argv[6]);
    const int32_t runs = std::max(1, std::atoi(argv[7]));
    const std::chrono::milliseconds pace(std::max(0, std::atoi(argv[8])));

    std::ifstream file(argv[2], std::ios::binary);
    std::vector<uint8_t> image((std::istreambuf_iterator<char>(file)),
                               std::istreambuf_iterator<char>());
    if (image.size() != static_cast<size_t>(width) * height * 4) {
        std::fprintf(stderr, "image is %zu bytes, expected %d\n", image.size(),
                     width * height * 4);
        return 2;
    }

    DetectorContext* ctx = detector_create();
    if (detector_load_model(ctx, argv[1], delegate, threads) != 1) {
        std::fprintf(stderr, "load failed: %s\n", detector_last_error(ctx));
        return 1;
    }

    Detection found[16];
    int32_t count = 0;
    std::vector<double> ms;
    const int32_t warmup = std::min(10, runs);
    double cpu_start = 0;
    for (int32_t i = 0; i < warmup + runs; ++i) {
        if (i == warmup) cpu_start = cpu_ms();
        const auto t0 = std::chrono::steady_clock::now();
        count = detect_objects_bgra(ctx, image.data(), width, height, width * 4,
                                    0.3f, found, 16);
        const auto t1 = std::chrono::steady_clock::now();
        if (i >= warmup) {
            ms.push_back(
                std::chrono::duration<double, std::milli>(t1 - t0).count());
        }
        std::this_thread::sleep_until(t0 + pace);
    }
    const double cpu_per_frame = (cpu_ms() - cpu_start) / runs;
    std::sort(ms.begin(), ms.end());
    std::printf("delegate=%s threads=%d median_ms=%.2f p10=%.2f p90=%.2f "
                "cpu_ms=%.2f\n",
                detector_delegate_name(ctx), threads, ms[ms.size() / 2],
                ms[ms.size() / 10], ms[ms.size() * 9 / 10],
                cpu_per_frame);
    for (int32_t i = 0; i < count; ++i) {
        const Detection& d = found[i];
        std::printf("  class=%d score=%.4f box=%.4f,%.4f,%.4f,%.4f\n",
                    d.class_id, d.score, d.ymin, d.xmin, d.ymax, d.xmax);
    }
    detector_destroy(ctx);
    return 0;
}
