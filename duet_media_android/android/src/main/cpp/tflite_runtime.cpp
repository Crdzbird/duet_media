#if defined(__ANDROID__) && defined(GUARD_NEST_TFLITE)

// LiteRT moved the headers from tensorflow/lite/ to tflite/; probe both,
// exactly as object_detector.cpp does.
#if defined(__has_include) && __has_include("tflite/core/c/c_api.h")
#include "tflite/core/c/c_api.h"
#else
#include "tensorflow/lite/core/c/c_api.h"
#endif

// The wrapper declarations #define the C API names, so this file must
// see the real ones first (above) and the redirects after — otherwise
// the definitions below would recurse into themselves.
#include "tflite_runtime.h"

#include <dlfcn.h>

#include <android/log.h>

#include <initializer_list>

namespace duet_tfl {
namespace {

// The start of TfLiteXNNPackDelegateOptions, which is the same in LiteRT 1.4 and
// 2.x. The app chooses the runtime version, and the runtime returns this struct
// by value, so `reserved` makes it larger than the real one ever was: a longer
// struct in a newer runtime then cannot write past the end of ours.
struct XnnpackOptions {
    int32_t num_threads;
    uint32_t runtime_flags;
    uint32_t flags;
    alignas(8) unsigned char reserved[496];
};

// TFLITE_XNNPACK_DELEGATE_FLAG_QS8 and _QU8: take over quantized operations.
constexpr uint32_t kXnnpackQuantized = 0x1 | 0x2;

// Every entry point resolved from the LiteRT library. Populated
// once by resolve(); all null when the runtime is absent.
struct Api {
    TfLiteModel* (*model_create_from_file)(const char*) = nullptr;
    void (*model_delete)(TfLiteModel*) = nullptr;
    TfLiteInterpreterOptions* (*options_create)() = nullptr;
    void (*options_delete)(TfLiteInterpreterOptions*) = nullptr;
    void (*options_set_num_threads)(TfLiteInterpreterOptions*, int32_t) = nullptr;
    void (*options_add_delegate)(TfLiteInterpreterOptions*, TfLiteDelegate*) = nullptr;
    TfLiteInterpreter* (*interpreter_create)(
        const TfLiteModel*, const TfLiteInterpreterOptions*) = nullptr;
    void (*interpreter_delete)(TfLiteInterpreter*) = nullptr;
    TfLiteStatus (*allocate_tensors)(TfLiteInterpreter*) = nullptr;
    TfLiteStatus (*invoke)(TfLiteInterpreter*) = nullptr;
    TfLiteTensor* (*get_input_tensor)(const TfLiteInterpreter*, int32_t) = nullptr;
    const TfLiteTensor* (*get_output_tensor)(const TfLiteInterpreter*, int32_t) = nullptr;
    int32_t (*get_output_tensor_count)(const TfLiteInterpreter*) = nullptr;
    TfLiteStatus (*tensor_copy_from_buffer)(TfLiteTensor*, const void*, size_t) = nullptr;
    void* (*tensor_data)(const TfLiteTensor*) = nullptr;
    int32_t (*tensor_dim)(const TfLiteTensor*, int32_t) = nullptr;
    int32_t (*tensor_num_dims)(const TfLiteTensor*) = nullptr;
    TfLiteType (*tensor_type)(const TfLiteTensor*) = nullptr;

    XnnpackOptions (*xnnpack_options_default)() = nullptr;
    TfLiteDelegate* (*xnnpack_create)(const XnnpackOptions*) = nullptr;
    void (*xnnpack_delete)(TfLiteDelegate*) = nullptr;

    bool ok = false;
};

template <typename Fn>
bool bind(void* handle, Fn& slot, const char* name) {
    slot = reinterpret_cast<Fn>(dlsym(handle, name));
    if (slot == nullptr) {
        __android_log_print(ANDROID_LOG_WARN, "DuetMedia",
                            "TFLite symbol missing: %s", name);
        return false;
    }
    return true;
}

const Api& api() {
    // Resolved once, on the first model load. Function-local static
    // initialization is thread-safe, which is what makes available()
    // callable from any thread without its own lock.
    static const Api resolved = [] {
        Api a;
        // LiteRT 2.x ships libLiteRt.so. The 1.x name stays as a fallback for
        // an app that already packages a 1.x runtime for another plugin: only
        // the opaque C API is used, and it is the same in both.
        void* handle = nullptr;
        for (const char* name : {"libLiteRt.so", "libtensorflowlite_jni.so"}) {
            handle = dlopen(name, RTLD_NOW);
            if (handle != nullptr) break;
        }
        if (handle == nullptr) {
            __android_log_print(ANDROID_LOG_INFO, "DuetMedia",
                                "TFLite runtime not present: %s", dlerror());
            return a;
        }
        a.ok =
            bind(handle, a.model_create_from_file, "TfLiteModelCreateFromFile") &&
            bind(handle, a.model_delete, "TfLiteModelDelete") &&
            bind(handle, a.options_create, "TfLiteInterpreterOptionsCreate") &&
            bind(handle, a.options_delete, "TfLiteInterpreterOptionsDelete") &&
            bind(handle, a.options_set_num_threads,
                 "TfLiteInterpreterOptionsSetNumThreads") &&
            bind(handle, a.options_add_delegate,
                 "TfLiteInterpreterOptionsAddDelegate") &&
            bind(handle, a.interpreter_create, "TfLiteInterpreterCreate") &&
            bind(handle, a.interpreter_delete, "TfLiteInterpreterDelete") &&
            bind(handle, a.allocate_tensors, "TfLiteInterpreterAllocateTensors") &&
            bind(handle, a.invoke, "TfLiteInterpreterInvoke") &&
            bind(handle, a.get_input_tensor, "TfLiteInterpreterGetInputTensor") &&
            bind(handle, a.get_output_tensor, "TfLiteInterpreterGetOutputTensor") &&
            bind(handle, a.get_output_tensor_count,
                 "TfLiteInterpreterGetOutputTensorCount") &&
            bind(handle, a.tensor_copy_from_buffer, "TfLiteTensorCopyFromBuffer") &&
            bind(handle, a.tensor_data, "TfLiteTensorData") &&
            bind(handle, a.tensor_dim, "TfLiteTensorDim") &&
            bind(handle, a.tensor_num_dims, "TfLiteTensorNumDims") &&
            bind(handle, a.tensor_type, "TfLiteTensorType");
        // Not part of `ok`: without XNNPACK the model runs on the plain CPU.
        bind(handle, a.xnnpack_options_default, "TfLiteXNNPackDelegateOptionsDefault");
        bind(handle, a.xnnpack_create, "TfLiteXNNPackDelegateCreate");
        bind(handle, a.xnnpack_delete, "TfLiteXNNPackDelegateDelete");
        // The handle is deliberately never dlclose()d: the interpreter
        // outlives any single load, and unloading under it would be
        // fatal. One leaked handle for the process lifetime.
        __android_log_print(ANDROID_LOG_INFO, "DuetMedia",
                            "TFLite runtime bound: %s", a.ok ? "yes" : "partial");
        return a;
    }();
    return resolved;
}

}  // namespace

bool available() { return api().ok; }

TfLiteModel* ModelCreateFromFile(const char* path) {
    return api().model_create_from_file(path);
}
void ModelDelete(TfLiteModel* model) { api().model_delete(model); }

TfLiteInterpreterOptions* InterpreterOptionsCreate() {
    return api().options_create();
}
void InterpreterOptionsDelete(TfLiteInterpreterOptions* options) {
    api().options_delete(options);
}
void InterpreterOptionsSetNumThreads(TfLiteInterpreterOptions* options,
                                     int32_t num_threads) {
    api().options_set_num_threads(options, num_threads);
}
void InterpreterOptionsAddDelegate(TfLiteInterpreterOptions* options,
                                   TfLiteDelegate* delegate) {
    api().options_add_delegate(options, delegate);
}

TfLiteInterpreter* InterpreterCreate(const TfLiteModel* model,
                                     const TfLiteInterpreterOptions* options) {
    return api().interpreter_create(model, options);
}
void InterpreterDelete(TfLiteInterpreter* interpreter) {
    api().interpreter_delete(interpreter);
}
TfLiteStatus InterpreterAllocateTensors(TfLiteInterpreter* interpreter) {
    return api().allocate_tensors(interpreter);
}
TfLiteStatus InterpreterInvoke(TfLiteInterpreter* interpreter) {
    return api().invoke(interpreter);
}
TfLiteTensor* InterpreterGetInputTensor(const TfLiteInterpreter* interpreter,
                                        int32_t input_index) {
    return api().get_input_tensor(interpreter, input_index);
}
const TfLiteTensor* InterpreterGetOutputTensor(
    const TfLiteInterpreter* interpreter, int32_t output_index) {
    return api().get_output_tensor(interpreter, output_index);
}
int32_t InterpreterGetOutputTensorCount(const TfLiteInterpreter* interpreter) {
    return api().get_output_tensor_count(interpreter);
}

TfLiteStatus TensorCopyFromBuffer(TfLiteTensor* tensor, const void* input_data,
                                  size_t input_data_size) {
    return api().tensor_copy_from_buffer(tensor, input_data, input_data_size);
}
void* TensorData(const TfLiteTensor* tensor) { return api().tensor_data(tensor); }
int32_t TensorDim(const TfLiteTensor* tensor, int32_t dim_index) {
    return api().tensor_dim(tensor, dim_index);
}
int32_t TensorNumDims(const TfLiteTensor* tensor) {
    return api().tensor_num_dims(tensor);
}
TfLiteType TensorType(const TfLiteTensor* tensor) {
    return api().tensor_type(tensor);
}

TfLiteDelegate* XnnpackDelegateCreate(int32_t num_threads) {
    const auto& a = api();
    if (a.xnnpack_options_default == nullptr || a.xnnpack_create == nullptr ||
        a.xnnpack_delete == nullptr) {
        return nullptr;
    }
    XnnpackOptions options = a.xnnpack_options_default();
    options.num_threads = num_threads;
    options.flags |= kXnnpackQuantized;
    return a.xnnpack_create(&options);
}
void XnnpackDelegateDelete(TfLiteDelegate* delegate) {
    api().xnnpack_delete(delegate);
}

}  // namespace duet_tfl

#endif  // __ANDROID__ && GUARD_NEST_TFLITE
