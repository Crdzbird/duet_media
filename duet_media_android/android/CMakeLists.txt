cmake_minimum_required(VERSION 3.18)
project(duet_media_native LANGUAGES CXX)

add_library(duet_media_native SHARED
    src/main/cpp/bridge.cpp
    src/main/cpp/motion_detector.cpp
    src/main/cpp/human_detector.cpp
    src/main/cpp/object_detector.cpp
    src/main/cpp/jni_bridge.cpp
)

target_include_directories(duet_media_native PRIVATE
    src/main/cpp
    src/main/cpp/third_party/tflite/include
)
target_compile_options(duet_media_native PRIVATE -O2 -ffast-math -std=c++17)
set_target_properties(duet_media_native PROPERTIES
    CXX_STANDARD 17
    CXX_STANDARD_REQUIRED ON
)

# TensorFlow Lite C API. The symbols live in the prebuilt libtensorflowlite_jni.so
# (vendored under jniLibs per ABI); Gradle packages it into the APK and we link
# against the matching ABI here. GUARD_NEST_TFLITE gates the TFLite code paths —
# the define keeps its original name so the C++ sources stay byte-identical
# with their guard_nest_native origin.
target_compile_definitions(duet_media_native PRIVATE GUARD_NEST_TFLITE=1)
add_library(tensorflowlite SHARED IMPORTED)
set_target_properties(tensorflowlite PROPERTIES
    IMPORTED_LOCATION
    ${CMAKE_CURRENT_SOURCE_DIR}/src/main/jniLibs/${ANDROID_ABI}/libtensorflowlite_jni.so
)

# Link against the Android log library (required for JNI)
find_library(log-lib log)
target_link_libraries(duet_media_native ${log-lib} tensorflowlite)

# 16KB page size alignment for Android 15+ (API 35)
target_link_options(duet_media_native PRIVATE
    "-Wl,-z,max-page-size=16384"
)
