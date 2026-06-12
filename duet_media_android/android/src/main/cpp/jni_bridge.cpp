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
 *   nDetectMotion → [changePercentage, motionDetected (0/1)]
 *   nDetectHuman  → [humanDetected (0/1), detectionCount, confidence]
 *
 * This file is conditionally compiled — it is a no-op on non-Android
 * platforms where <jni.h> is unavailable.
 */

#ifdef __ANDROID__

#include <jni.h>
#include <vector>
#include "bridge.h"

// ---------------------------------------------------------------------------
// Handle conversion helpers
// ---------------------------------------------------------------------------

static inline DetectorContext* asContext(jlong handle) {
    return reinterpret_cast<DetectorContext*>(handle);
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
// the same thread that made the failing call — the buffer is per-context and
// not synchronized.
static jstring nativeLastError(JNIEnv* env, jclass /*cls*/, jlong handle) {
    return env->NewStringUTF(detector_last_error(asContext(handle)));
}

static jboolean nativeLoadModel(
    JNIEnv* env, jclass /*cls*/, jlong handle, jstring path
) {
    const char* p = env->GetStringUTFChars(path, nullptr);
    if (p == nullptr) return JNI_FALSE;
    const int32_t ok = detector_load_model(asContext(handle), p);
    env->ReleaseStringUTFChars(path, p);
    return ok ? JNI_TRUE : JNI_FALSE;
}

// Returns a flat float[] of n*6: [classId, score, ymin, xmin, ymax, xmax] per
// detection (empty if none).
static jfloatArray nativeDetectObjects(
    JNIEnv* env, jclass /*cls*/,
    jlong handle, jbyteArray yPlane,
    jint width, jint height, jint rowStride, jfloat threshold
) {
    jbyte* bytes = env->GetByteArrayElements(yPlane, nullptr);
    if (!bytes) return env->NewFloatArray(0);

    constexpr int32_t kMax = 16;
    Detection dets[kMax];
    const int32_t n = detect_objects(
        asContext(handle),
        reinterpret_cast<const uint8_t*>(bytes),
        width, height, rowStride, threshold, dets, kMax
    );
    env->ReleaseByteArrayElements(yPlane, bytes, JNI_ABORT);

    jfloatArray arr = env->NewFloatArray(n * 6);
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

static jfloatArray nativeDetectMotion(
    JNIEnv* env, jclass /*cls*/,
    jlong handle, jbyteArray yPlane,
    jint width, jint height, jint rowStride,
    jfloat threshold, jint deadZone
) {
    jbyte* bytes = env->GetByteArrayElements(yPlane, nullptr);
    if (!bytes) return nullptr;

    MotionResult result = detect_motion(
        asContext(handle),
        reinterpret_cast<const uint8_t*>(bytes),
        width, height, rowStride, threshold, deadZone
    );
    env->ReleaseByteArrayElements(yPlane, bytes, JNI_ABORT);

    jfloatArray arr = env->NewFloatArray(2);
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
    jbyte* bytes = env->GetByteArrayElements(grayscale, nullptr);
    if (!bytes) return nullptr;

    HumanResult result = detect_human(
        asContext(handle),
        reinterpret_cast<const uint8_t*>(bytes),
        width, height, rowStride
    );
    env->ReleaseByteArrayElements(grayscale, bytes, JNI_ABORT);

    jfloatArray arr = env->NewFloatArray(3);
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
    jfloat threshold
) {
    jbyte* yBytes = env->GetByteArrayElements(yPlane, nullptr);
    jbyte* uBytes = env->GetByteArrayElements(uPlane, nullptr);
    jbyte* vBytes = env->GetByteArrayElements(vPlane, nullptr);

    int32_t n = 0;
    constexpr int32_t kMax = 16;
    Detection dets[kMax];
    if (yBytes && uBytes && vBytes) {
        n = detect_objects_yuv(
            asContext(handle),
            reinterpret_cast<const uint8_t*>(yBytes),
            reinterpret_cast<const uint8_t*>(uBytes),
            reinterpret_cast<const uint8_t*>(vBytes),
            width, height, yRowStride, uvRowStride, uvPixelStride,
            threshold, dets, kMax
        );
    }
    if (yBytes) env->ReleaseByteArrayElements(yPlane, yBytes, JNI_ABORT);
    if (uBytes) env->ReleaseByteArrayElements(uPlane, uBytes, JNI_ABORT);
    if (vBytes) env->ReleaseByteArrayElements(vPlane, vBytes, JNI_ABORT);

    jfloatArray arr = env->NewFloatArray(n * 6);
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
// JNI_OnLoad — register native methods with the VM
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
        "(J)Ljava/lang/String;",
        reinterpret_cast<void*>(nativeLastError)
    },
    {
        "nLoadModel",
        "(JLjava/lang/String;)Z",
        reinterpret_cast<void*>(nativeLoadModel)
    },
    {
        "nDetectObjects",
        "(J[BIIIF)[F",
        reinterpret_cast<void*>(nativeDetectObjects)
    },
    {
        "nDetectObjectsYuv",
        "(J[B[B[BIIIIIF)[F",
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
        // Class not found — this is OK if the Kotlin class isn't used
        // (e.g. only Dart FFI is used). Clear the exception and continue.
        env->ExceptionClear();
        return JNI_VERSION_1_6;
    }

    env->RegisterNatives(cls, gMethods,
        sizeof(gMethods) / sizeof(gMethods[0]));

    return JNI_VERSION_1_6;
}

#endif // __ANDROID__
