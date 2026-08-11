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

# LITERT_DIR is the unpacked LiteRT AAR (headers/ + jni/), supplied by the
# `unpackLiteRt` Gradle task — see build.gradle. Nothing TFLite-shaped is
# vendored into this repo any more (roadmap P2.1).
if(NOT DEFINED LITERT_DIR)
    message(FATAL_ERROR
        "LITERT_DIR not set: build through Gradle so the LiteRT AAR is unpacked first")
endif()

target_include_directories(duet_media_native PRIVATE
    src/main/cpp
    ${LITERT_DIR}/headers
)
target_compile_options(duet_media_native PRIVATE -O2 -ffast-math -std=c++17)
set_target_properties(duet_media_native PROPERTIES
    CXX_STANDARD 17
    CXX_STANDARD_REQUIRED ON
)

# TensorFlow Lite C API. The symbols live in libtensorflowlite_jni.so, which
# the LiteRT Maven artifact both packages into the consuming APK (via the
# `implementation` dependency) and provides here for link-time resolution —
# this IMPORTED target only links, it never packages, so the APK carries one
# copy. GUARD_NEST_TFLITE gates the TFLite code paths — the define keeps its
# original name so the C++ sources stay byte-identical with their
# guard_nest_native origin.
#
# The runtime is deliberately NOT linked (roadmap D4): a DT_NEEDED on
# libtensorflowlite_jni.so is what would force every app to ship it.
# tflite_runtime.cpp resolves the same symbols with dlopen/dlsym at
# model-load time, so this library loads with or without the runtime and
# an app opts in by depending on the package that packages it. The AAR's
# HEADERS are still needed here — they are a build-time concern.
target_compile_definitions(duet_media_native PRIVATE GUARD_NEST_TFLITE=1)

# Link against the Android log library (required for JNI)
find_library(log-lib log)
target_link_libraries(duet_media_native ${log-lib})

# 16KB page size alignment for Android 15+ (API 35)
target_link_options(duet_media_native PRIVATE
    "-Wl,-z,max-page-size=16384"
)
