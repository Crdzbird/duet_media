cmake_minimum_required(VERSION 3.18)
project(duet_media_native LANGUAGES CXX)

add_library(duet_media_native SHARED
    src/main/cpp/bridge.cpp
    src/main/cpp/motion_detector.cpp
    src/main/cpp/human_detector.cpp
    src/main/cpp/object_detector.cpp
    src/main/cpp/tflite_runtime.cpp
    src/main/cpp/jni_bridge.cpp
)

target_include_directories(duet_media_native PRIVATE src/main/cpp)
# LiteRT C headers, unmodified. SYSTEM keeps their warnings out of our build.
target_include_directories(duet_media_native SYSTEM PRIVATE
    src/main/cpp/third_party/litert
)
target_compile_options(duet_media_native PRIVATE -O2 -std=c++17)
set_target_properties(duet_media_native PROPERTIES
    CXX_STANDARD 17
    CXX_STANDARD_REQUIRED ON
    CXX_VISIBILITY_PRESET hidden
    VISIBILITY_INLINES_HIDDEN ON
)

# The LiteRT library is not linked: that would force every app to ship it.
# tflite_runtime.cpp resolves it with dlopen when a model loads.
# GUARD_NEST_TFLITE gates the TFLite code paths. It keeps its original name so
# the C++ sources stay identical on every platform.
target_compile_definitions(duet_media_native PRIVATE GUARD_NEST_TFLITE=1)

# Link against the Android log library (required for JNI)
find_library(log-lib log)
target_link_libraries(duet_media_native ${log-lib})

# 16KB page size alignment for Android 15+ (API 35)
target_link_options(duet_media_native PRIVATE
    "-Wl,-z,max-page-size=16384"
)
