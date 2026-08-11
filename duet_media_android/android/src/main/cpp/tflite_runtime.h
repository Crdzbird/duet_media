#ifndef DUET_MEDIA_TFLITE_RUNTIME_H
#define DUET_MEDIA_TFLITE_RUNTIME_H

// Runtime binding for the TFLite C API on Android (roadmap D4).
//
// Linking libtensorflowlite_jni.so puts a DT_NEEDED on it, which is what
// forces every app to ship the ~4.3 MB runtime whether or not it runs a
// model. Resolving the same functions with dlopen/dlsym at model-load
// time removes that dependency: libduet_media_native.so then loads with
// or without the runtime present, and an app opts in by depending on the
// package that packages it.
//
// The call sites in object_detector.cpp are NOT rewritten. Each TFLite
// name is #defined to a wrapper below, so the source stays
// byte-identical across the Android/iOS/macOS copies (tools/
// check_native_sync.sh) and Apple keeps calling the statically linked
// TensorFlowLiteC framework directly — there is nothing to resolve at
// runtime there.
//
// Include AFTER the TFLite headers: the wrappers use their types.

#if defined(__ANDROID__) && defined(GUARD_NEST_TFLITE)

#include <cstddef>
#include <cstdint>

namespace duet_tfl {

/// Loads libtensorflowlite_jni.so and resolves the API on first call.
/// Returns false when the runtime is absent — the caller then reports
/// the same "TFLite is not linked" state a detection-free build has.
/// Idempotent and safe to call from any thread; resolution happens once
/// under a local static.
bool available();

// Wrappers mirroring the C API one-for-one. Each forwards through the
// resolved pointer; calling one before available() returns true is a
// programming error, so they assume resolution succeeded.
TfLiteModel* ModelCreateFromFile(const char* path);
void ModelDelete(TfLiteModel* model);

TfLiteInterpreterOptions* InterpreterOptionsCreate();
void InterpreterOptionsDelete(TfLiteInterpreterOptions* options);
void InterpreterOptionsSetNumThreads(TfLiteInterpreterOptions* options,
                                     int32_t num_threads);
void InterpreterOptionsAddDelegate(TfLiteInterpreterOptions* options,
                                   TfLiteDelegate* delegate);

TfLiteInterpreter* InterpreterCreate(const TfLiteModel* model,
                                     const TfLiteInterpreterOptions* options);
void InterpreterDelete(TfLiteInterpreter* interpreter);
TfLiteStatus InterpreterAllocateTensors(TfLiteInterpreter* interpreter);
TfLiteStatus InterpreterInvoke(TfLiteInterpreter* interpreter);
TfLiteTensor* InterpreterGetInputTensor(const TfLiteInterpreter* interpreter,
                                        int32_t input_index);
const TfLiteTensor* InterpreterGetOutputTensor(
    const TfLiteInterpreter* interpreter, int32_t output_index);
int32_t InterpreterGetOutputTensorCount(const TfLiteInterpreter* interpreter);

TfLiteStatus TensorCopyFromBuffer(TfLiteTensor* tensor, const void* input_data,
                                  size_t input_data_size);
void* TensorData(const TfLiteTensor* tensor);
int32_t TensorDim(const TfLiteTensor* tensor, int32_t dim_index);
int32_t TensorNumDims(const TfLiteTensor* tensor);
TfLiteType TensorType(const TfLiteTensor* tensor);

// NNAPI delegate (opt-in only; measured ~10x slower than XNNPACK on
// Tensor G2). Wrapped for the same reason as the rest: a direct call
// would re-introduce the link-time dependency this layer exists to
// remove.
TfLiteNnapiDelegateOptions NnapiDelegateOptionsDefault();
TfLiteDelegate* NnapiDelegateCreate(const TfLiteNnapiDelegateOptions* options);
void NnapiDelegateDelete(TfLiteDelegate* delegate);

}  // namespace duet_tfl

// Redirect the C API names at the call sites. Defined after the real
// declarations have been seen, so the headers themselves are unaffected.
#define TfLiteModelCreateFromFile ::duet_tfl::ModelCreateFromFile
#define TfLiteModelDelete ::duet_tfl::ModelDelete
#define TfLiteInterpreterOptionsCreate ::duet_tfl::InterpreterOptionsCreate
#define TfLiteInterpreterOptionsDelete ::duet_tfl::InterpreterOptionsDelete
#define TfLiteInterpreterOptionsSetNumThreads \
  ::duet_tfl::InterpreterOptionsSetNumThreads
#define TfLiteInterpreterOptionsAddDelegate \
  ::duet_tfl::InterpreterOptionsAddDelegate
#define TfLiteInterpreterCreate ::duet_tfl::InterpreterCreate
#define TfLiteInterpreterDelete ::duet_tfl::InterpreterDelete
#define TfLiteInterpreterAllocateTensors ::duet_tfl::InterpreterAllocateTensors
#define TfLiteInterpreterInvoke ::duet_tfl::InterpreterInvoke
#define TfLiteInterpreterGetInputTensor ::duet_tfl::InterpreterGetInputTensor
#define TfLiteInterpreterGetOutputTensor ::duet_tfl::InterpreterGetOutputTensor
#define TfLiteInterpreterGetOutputTensorCount \
  ::duet_tfl::InterpreterGetOutputTensorCount
#define TfLiteTensorCopyFromBuffer ::duet_tfl::TensorCopyFromBuffer
#define TfLiteTensorData ::duet_tfl::TensorData
#define TfLiteTensorDim ::duet_tfl::TensorDim
#define TfLiteTensorNumDims ::duet_tfl::TensorNumDims
#define TfLiteTensorType ::duet_tfl::TensorType
#define TfLiteNnapiDelegateOptionsDefault ::duet_tfl::NnapiDelegateOptionsDefault
#define TfLiteNnapiDelegateCreate ::duet_tfl::NnapiDelegateCreate
#define TfLiteNnapiDelegateDelete ::duet_tfl::NnapiDelegateDelete

#endif  // __ANDROID__ && GUARD_NEST_TFLITE

#endif  // DUET_MEDIA_TFLITE_RUNTIME_H
