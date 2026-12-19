#include "tflite/core/c/c_api.h"

#include "tflite_runtime.h"

#include <atomic>

#if defined(__ANDROID__)
#include <android/log.h>
#include <dlfcn.h>

#include <initializer_list>
#endif

namespace duet_tfl {
namespace {

// TfLiteXNNPackDelegateOptions, of which only the first field is in the same
// place in every runtime: `flags` moved between TensorFlow Lite 2.17 and LiteRT
// 1.4. The app chooses the runtime, and the runtime returns this struct by
// value, so `reserved` makes it larger than the real one ever was: a longer
// struct in a newer runtime then cannot write past the end of ours.
struct XnnpackOptions {
    int32_t num_threads;
    alignas(8) unsigned char reserved[504];
};

// Every function that is used. All null when there is no runtime.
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

std::atomic<DetectorRuntimeResolver> g_resolver{nullptr};

#if defined(__ANDROID__)
// LiteRT 2.x ships libLiteRt.so. The 1.x name stays as a fallback for an app that
// already packages a 1.x runtime for another plugin: only the opaque C API is
// used, and it is the same in both. The library is never closed, because an
// interpreter can outlive any one model.
const void* find(const char* name) {
    static void* const library = [] {
        void* handle = nullptr;
        for (const char* file : {"libLiteRt.so", "libtensorflowlite_jni.so"}) {
            handle = dlopen(file, RTLD_NOW);
            if (handle != nullptr) return handle;
        }
        __android_log_print(ANDROID_LOG_INFO, "DuetMedia",
                            "no TFLite runtime: %s", dlerror());
        return handle;
    }();
    return library == nullptr ? nullptr : dlsym(library, name);
}
#else
const void* find(const char* name) {
    const DetectorRuntimeResolver resolver = g_resolver.load();
    return resolver == nullptr ? nullptr : resolver(name);
}
#endif

template <typename Fn>
bool bind(Fn& slot, const char* name) {
    slot = reinterpret_cast<Fn>(const_cast<void*>(find(name)));
    return slot != nullptr;
}

const Api& api() {
    // A local static is initialized once and thread-safely.
    static const Api resolved = [] {
        Api a;
        a.ok =
            bind(a.model_create_from_file, "TfLiteModelCreateFromFile") &&
            bind(a.model_delete, "TfLiteModelDelete") &&
            bind(a.options_create, "TfLiteInterpreterOptionsCreate") &&
            bind(a.options_delete, "TfLiteInterpreterOptionsDelete") &&
            bind(a.options_set_num_threads,
                 "TfLiteInterpreterOptionsSetNumThreads") &&
            bind(a.options_add_delegate,
                 "TfLiteInterpreterOptionsAddDelegate") &&
            bind(a.interpreter_create, "TfLiteInterpreterCreate") &&
            bind(a.interpreter_delete, "TfLiteInterpreterDelete") &&
            bind(a.allocate_tensors, "TfLiteInterpreterAllocateTensors") &&
            bind(a.invoke, "TfLiteInterpreterInvoke") &&
            bind(a.get_input_tensor, "TfLiteInterpreterGetInputTensor") &&
            bind(a.get_output_tensor, "TfLiteInterpreterGetOutputTensor") &&
            bind(a.get_output_tensor_count,
                 "TfLiteInterpreterGetOutputTensorCount") &&
            bind(a.tensor_copy_from_buffer, "TfLiteTensorCopyFromBuffer") &&
            bind(a.tensor_data, "TfLiteTensorData") &&
            bind(a.tensor_dim, "TfLiteTensorDim") &&
            bind(a.tensor_num_dims, "TfLiteTensorNumDims") &&
            bind(a.tensor_type, "TfLiteTensorType");
        // Not part of `ok`: without XNNPACK the model runs on the plain CPU.
        bind(a.xnnpack_options_default, "TfLiteXNNPackDelegateOptionsDefault");
        bind(a.xnnpack_create, "TfLiteXNNPackDelegateCreate");
        bind(a.xnnpack_delete, "TfLiteXNNPackDelegateDelete");
        return a;
    }();
    return resolved;
}

}  // namespace

void set_resolver(DetectorRuntimeResolver resolver) { g_resolver = resolver; }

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
    return a.xnnpack_create(&options);
}
void XnnpackDelegateDelete(TfLiteDelegate* delegate) {
    api().xnnpack_delete(delegate);
}

}  // namespace duet_tfl

