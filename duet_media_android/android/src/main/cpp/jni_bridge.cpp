/**
 * JNI bridge for duet_media_native (Android only).
 *
 * Exposes the C detection functions to Kotlin/Java via JNI, using
 * RegisterNatives in JNI_OnLoad to avoid fragile naming conventions.
 *
 * A detector context is created per stream and passed back across the JNI
 * boundary as an opaque jlong handle, so concurrent (dual-camera) streams
 * each keep their own frame-differencing state.
 *
 * Results are returned as float arrays to keep the bridge simple:
 *   nDetectMotion -> [changePercentage, motionDetected (0/1)]
 *   nDetectHuman  -> [humanDetected (0/1), detectionCount, confidence]
 *
 * Defensive contract: every plane array's length is validated against the
 * geometry the caller claims for it before the pointer reaches native code.
 * A mismatched stride/height (the classic Image.Plane mix-up) throws
 * IllegalArgumentException on the Java side instead of reading past the end
 * of the heap array - silent garbage detections are worse than a crash, and
 * a crash in the resample loop is worse than a typed exception.
 *
 * This file is conditionally compiled - it is a no-op on non-Android
 * platforms where <jni.h> is unavailable.
 */

#ifdef __ANDROID__

#include <jni.h>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include "bridge.h"

// ---------------------------------------------------------------------------
// Handle conversion helpers
// ---------------------------------------------------------------------------

static inline DetectorContext* asContext(jlong handle) {
    return reinterpret_cast<DetectorContext*>(handle);
}

// ---------------------------------------------------------------------------
// Validation helpers
// ---------------------------------------------------------------------------

/// Minimum byte length a plane array must have for `rows` rows of
/// `row_stride` bytes where only `last_row_bytes` of the final row are read
/// (camera HALs commonly do not pad the last row).
static inline jlong requiredPlaneBytes(
    jint rows, jint row_stride, jint last_row_bytes) {
    return static_cast<jlong>(rows - 1) * row_stride + last_row_bytes;
}

/// Throws IllegalArgumentException (pending on return to Java) and returns
/// false when `arr` is null or shorter than `required` bytes.
static bool checkPlane(
    JNIEnv* env, jbyteArray arr, jlong required, const char* what) {
    if (arr == nullptr) {
        char msg[96];
        std::snprintf(msg, sizeof(msg), "%s plane is null", what);
        env->ThrowNew(env->FindClass("java/lang/IllegalArgumentException"),
                      msg);
        return false;
    }
    const jsize len = env->GetArrayLength(arr);
    if (static_cast<jlong>(len) < required) {
        char msg[128];
        std::snprintf(msg, sizeof(msg),
                      "%s plane too small: %d bytes, geometry needs %lld",
                      what, static_cast<int>(len),
                      static_cast<long long>(required));
        env->ThrowNew(env->FindClass("java/lang/IllegalArgumentException"),
                      msg);
        return false;
    }
    return true;
}

/// Copies `text` as it is. The string functions of JNI use a UTF-8 of their own,
/// in which an emoji has other bytes, and a cut off character ends the app.
static jbyteArray utf8Bytes(JNIEnv* env, const char* text) {
    const auto length = static_cast<jsize>(std::strlen(text));
    jbyteArray bytes = env->NewByteArray(length);
    if (bytes != nullptr) {
        env->SetByteArrayRegion(bytes, 0, length,
                                reinterpret_cast<const jbyte*>(text));
    }
    return bytes;
}

/// Validates basic frame geometry (positive dims, stride >= width).
static bool checkGeometry(
    JNIEnv* env, jint width, jint height, jint row_stride) {
    if (width <= 0 || height <= 0 || row_stride < width) {
        env->ThrowNew(env->FindClass("java/lang/IllegalArgumentException"),
                      "invalid frame geometry");
        return false;
    }
    return true;
}

/// Flattens detections into the float[] wire format
/// [classId, score, ymin, xmin, ymax, xmax] per detection. Returns nullptr
/// (with the VM's OutOfMemoryError pending) when allocation fails.
static jfloatArray detectionsToArray(
    JNIEnv* env, const Detection* dets, int32_t n) {
    jfloatArray arr = env->NewFloatArray(n * 6);
    if (arr == nullptr) return nullptr;  // OOM pending
    if (n > 0) {
        std::vector<float> flat(static_cast<size_t>(n) * 6);
        for (int32_t i = 0; i < n; ++i) {
            flat[i * 6 + 0] = static_cast<float>(dets[i].class_id);
            flat[i * 6 + 1] = dets[i].score;
            flat[i * 6 + 2] = dets[i].ymin;
            flat[i * 6 + 3] = dets[i].xmin;
            flat[i * 6 + 4] = dets[i].ymax;
            flat[i * 6 + 5] = dets[i].xmax;
        }
        env->SetFloatArrayRegion(arr, 0, n * 6, flat.data());
    }
    return arr;
}

// ---------------------------------------------------------------------------
// JNI method implementations
// ---------------------------------------------------------------------------

static jlong nativeCreate(JNIEnv* /*env*/, jclass /*cls*/) {
    return reinterpret_cast<jlong>(detector_create());
}

static void nativeDestroy(JNIEnv* /*env*/, jclass /*cls*/, jlong handle) {
    detector_destroy(asContext(handle));
}

static void nativeResetMotion(JNIEnv* /*env*/, jclass /*cls*/, jlong handle) {
    detector_reset(asContext(handle));
}

// Returns the message for the most recent native failure on this context
// (empty string when the last fallible call succeeded). Must be called from
// the same thread that made the failing call - the buffer is per-context and
// not synchronized.
static jbyteArray nativeLastError(JNIEnv* env, jclass /*cls*/, jlong handle) {
    return utf8Bytes(env, detector_last_error(asContext(handle)));
}

static jbyteArray nativeDelegateName(JNIEnv* env, jclass /*cls*/,
                                     jlong handle) {
    return utf8Bytes(env, detector_delegate_name(asContext(handle)));
}

static void nativeSetRotation(JNIEnv* /*env*/, jclass /*cls*/, jlong handle,
                              jint degrees) {
    detector_set_rotation(asContext(handle), degrees);
}

// Handle-free by design: whether the TFLite runtime is packaged in this app
// is a property of the process, not of any one stream, so capability queries
// can ask it without first creating a detector context.
static jboolean nativeObjectDetectionAvailable(JNIEnv* /*env*/,
                                               jclass /*cls*/) {
    return detector_object_detection_available() ? JNI_TRUE : JNI_FALSE;
}

static jboolean nativeLoadModel(
    JNIEnv* env, jclass /*cls*/, jlong handle, jbyteArray path,
    jint delegatePreference, jint numThreads
) {
    if (path == nullptr) return JNI_FALSE;
    std::string utf8(static_cast<size_t>(env->GetArrayLength(path)), '\0');
    env->GetByteArrayRegion(path, 0, static_cast<jsize>(utf8.size()),
                            reinterpret_cast<jbyte*>(&utf8[0]));
    const int32_t ok = detector_load_model(
        asContext(handle), utf8.c_str(), delegatePreference, numThreads);
    return ok ? JNI_TRUE : JNI_FALSE;
}

// Returns a flat float[] of n*6: [classId, score, ymin, xmin, ymax, xmax] per
// detection (empty if none).
static jfloatArray nativeDetectObjects(
    JNIEnv* env, jclass /*cls*/,
    jlong handle, jbyteArray yPlane,
    jint width, jint height, jint rowStride, jfloat threshold,
    jint maxDetections
) {
    if (!checkGeometry(env, width, height, rowStride) ||
        !checkPlane(env, yPlane,
                    requiredPlaneBytes(height, rowStride, width), "Y")) {
        return nullptr;
    }
    jbyte* bytes = env->GetByteArrayElements(yPlane, nullptr);
    if (bytes == nullptr) return nullptr;  // OOM pending

    // maxDetections is clamped to the fixed stack buffer.
    constexpr int32_t kCap = 64;
    Detection dets[kCap];
    const int32_t maxOut =
        maxDetections < 1 ? 1 : (maxDetections > kCap ? kCap : maxDetections);
    const int32_t n = detect_objects(
        asContext(handle),
        reinterpret_cast<const uint8_t*>(bytes),
        width, height, rowStride, threshold, dets, maxOut
    );
    env->ReleaseByteArrayElements(yPlane, bytes, JNI_ABORT);
    return detectionsToArray(env, dets, n);
}

static jfloatArray nativeDetectMotion(
    JNIEnv* env, jclass /*cls*/,
    jlong handle, jbyteArray yPlane,
    jint width, jint height, jint rowStride,
    jfloat threshold, jint deadZone
) {
    if (!checkGeometry(env, width, height, rowStride) ||
        !checkPlane(env, yPlane,
                    requiredPlaneBytes(height, rowStride, width), "Y")) {
        return nullptr;
    }
    jbyte* bytes = env->GetByteArrayElements(yPlane, nullptr);
    if (bytes == nullptr) return nullptr;  // OOM pending

    MotionResult result = detect_motion(
        asContext(handle),
        reinterpret_cast<const uint8_t*>(bytes),
        width, height, rowStride, threshold, deadZone
    );
    env->ReleaseByteArrayElements(yPlane, bytes, JNI_ABORT);

    jfloatArray arr = env->NewFloatArray(2);
    if (arr == nullptr) return nullptr;  // OOM pending
    float values[2] = {
        result.change_percentage,
        static_cast<float>(result.motion_detected)
    };
    env->SetFloatArrayRegion(arr, 0, 2, values);
    return arr;
}

static jfloatArray nativeDetectHuman(
    JNIEnv* env, jclass /*cls*/,
    jlong handle, jbyteArray grayscale,
    jint width, jint height, jint rowStride
) {
    if (!checkGeometry(env, width, height, rowStride) ||
        !checkPlane(env, grayscale,
                    requiredPlaneBytes(height, rowStride, width), "gray")) {
        return nullptr;
    }
    jbyte* bytes = env->GetByteArrayElements(grayscale, nullptr);
    if (bytes == nullptr) return nullptr;  // OOM pending

    HumanResult result = detect_human(
        asContext(handle),
        reinterpret_cast<const uint8_t*>(bytes),
        width, height, rowStride
    );
    env->ReleaseByteArrayElements(grayscale, bytes, JNI_ABORT);

    jfloatArray arr = env->NewFloatArray(3);
    if (arr == nullptr) return nullptr;  // OOM pending
    float values[3] = {
        static_cast<float>(result.human_detected),
        static_cast<float>(result.detection_count),
        result.confidence
    };
    env->SetFloatArrayRegion(arr, 0, 3, values);
    return arr;
}

// Returns a flat float[] of n*6: [classId, score, ymin, xmin, ymax, xmax] per
// detection (empty if none). Full-color variant: takes all three YUV planes.
static jfloatArray nativeDetectObjectsYuv(
    JNIEnv* env, jclass /*cls*/,
    jlong handle, jbyteArray yPlane, jbyteArray uPlane, jbyteArray vPlane,
    jint width, jint height,
    jint yRowStride, jint uvRowStride, jint uvPixelStride,
    jfloat threshold, jint maxDetections
) {
    if (!checkGeometry(env, width, height, yRowStride)) return nullptr;
    const jint chromaW = width / 2 > 0 ? width / 2 : 1;
    const jint chromaH = height / 2 > 0 ? height / 2 : 1;
    const jint pixelStride = uvPixelStride > 0 ? uvPixelStride : 1;
    // Last chroma row: (chromaW-1)*pixelStride + 1 bytes reach its last
    // sample (matches the clamped tap indices in the resample).
    const jlong chromaRequired = requiredPlaneBytes(
        chromaH, uvRowStride, (chromaW - 1) * pixelStride + 1);
    if (uvRowStride < chromaW * pixelStride) {
        env->ThrowNew(env->FindClass("java/lang/IllegalArgumentException"),
                      "invalid chroma stride");
        return nullptr;
    }
    if (!checkPlane(env, yPlane,
                    requiredPlaneBytes(height, yRowStride, width), "Y") ||
        !checkPlane(env, uPlane, chromaRequired, "U") ||
        !checkPlane(env, vPlane, chromaRequired, "V")) {
        return nullptr;
    }

    jbyte* yBytes = env->GetByteArrayElements(yPlane, nullptr);
    jbyte* uBytes = yBytes ? env->GetByteArrayElements(uPlane, nullptr)
                           : nullptr;
    jbyte* vBytes = uBytes ? env->GetByteArrayElements(vPlane, nullptr)
                           : nullptr;

    int32_t n = 0;
    // maxDetections is clamped to the fixed stack buffer.
    constexpr int32_t kCap = 64;
    Detection dets[kCap];
    const int32_t maxOut =
        maxDetections < 1 ? 1 : (maxDetections > kCap ? kCap : maxDetections);
    if (yBytes && uBytes && vBytes) {
        n = detect_objects_yuv(
            asContext(handle),
            reinterpret_cast<const uint8_t*>(yBytes),
            reinterpret_cast<const uint8_t*>(uBytes),
            reinterpret_cast<const uint8_t*>(vBytes),
            width, height, yRowStride, uvRowStride, uvPixelStride,
            threshold, dets, maxOut
        );
    }
    if (vBytes) env->ReleaseByteArrayElements(vPlane, vBytes, JNI_ABORT);
    if (uBytes) env->ReleaseByteArrayElements(uPlane, uBytes, JNI_ABORT);
    if (yBytes) env->ReleaseByteArrayElements(yPlane, yBytes, JNI_ABORT);
    if (!yBytes || !uBytes || !vBytes) return nullptr;  // OOM pending

    return detectionsToArray(env, dets, n);
}

// ---------------------------------------------------------------------------
// JNI_OnLoad - register native methods with the VM
// ---------------------------------------------------------------------------

static const JNINativeMethod gMethods[] = {
    {
        "nCreate",
        "()J",
        reinterpret_cast<void*>(nativeCreate)
    },
    {
        "nDestroy",
        "(J)V",
        reinterpret_cast<void*>(nativeDestroy)
    },
    {
        "nResetMotion",
        "(J)V",
        reinterpret_cast<void*>(nativeResetMotion)
    },
    {
        "nDetectMotion",
        "(J[BIIIFI)[F",
        reinterpret_cast<void*>(nativeDetectMotion)
    },
    {
        "nDetectHuman",
        "(J[BIII)[F",
        reinterpret_cast<void*>(nativeDetectHuman)
    },
    {
        "nLastError",
        "(J)[B",
        reinterpret_cast<void*>(nativeLastError)
    },
    {
        "nLoadModel",
        "(J[BII)Z",
        reinterpret_cast<void*>(nativeLoadModel)
    },
    {
        "nSetRotation",
        "(JI)V",
        reinterpret_cast<void*>(nativeSetRotation)
    },
    {
        "nDelegateName",
        "(J)[B",
        reinterpret_cast<void*>(nativeDelegateName)
    },
    {
        "nObjectDetectionAvailable",
        "()Z",
        reinterpret_cast<void*>(nativeObjectDetectionAvailable)
    },
    {
        "nDetectObjects",
        "(J[BIIIFI)[F",
        reinterpret_cast<void*>(nativeDetectObjects)
    },
    {
        "nDetectObjectsYuv",
        "(J[B[B[BIIIIIFI)[F",
        reinterpret_cast<void*>(nativeDetectObjectsYuv)
    },
};

extern "C" JNIEXPORT jint JNI_OnLoad(JavaVM* vm, void* /*reserved*/) {
    JNIEnv* env = nullptr;
    if (vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) != JNI_OK) {
        return JNI_ERR;
    }

    jclass cls = env->FindClass(
        "ni/devotion/duet_media/NativeDetector"
    );
    if (cls == nullptr) {
        // Class not found - this is OK if the Kotlin class isn't used
        // (e.g. only Dart FFI is used). Clear the exception and continue.
        env->ExceptionClear();
        return JNI_VERSION_1_6;
    }

    // A signature drift between gMethods and the Kotlin externs must fail
    // library load loudly, not surface later as a NoSuchMethodError at the
    // first (possibly rarely-hit) call site.
    if (env->RegisterNatives(cls, gMethods,
            sizeof(gMethods) / sizeof(gMethods[0])) != JNI_OK) {
        return JNI_ERR;
    }

    return JNI_VERSION_1_6;
}

#endif // __ANDROID__
