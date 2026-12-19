#ifndef DUET_MEDIA_TFLITE_RUNTIME_H
#define DUET_MEDIA_TFLITE_RUNTIME_H

// Calls the TensorFlow Lite C API through pointers that are looked up when the
// first model loads, so this library never needs the runtime to be linked. An app
// gets detection by adding the package that brings the runtime, and nothing here
// is compiled differently without it.
//
// The call sites in object_detector.cpp use the normal names: each one is
// #defined to a wrapper below. Include this file after the TFLite header, because
// the wrappers use its types.

#include "bridge.h"
#include "tflite/core/c/c_api.h"

#include <cstddef>
#include <cstdint>

namespace duet_tfl {

/// Where available() looks on Apple platforms, see
/// detector_set_runtime_resolver().
void set_resolver(DetectorRuntimeResolver resolver);

/// Finds the runtime on the first call. False when the app has none. Safe from
/// any thread.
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

/// Creates an XNNPACK delegate that uses `num_threads` threads, or returns null
/// when the runtime has none. Its options carry the thread count: the one set on
/// the interpreter does not reach the operations XNNPACK takes over.
TfLiteDelegate* XnnpackDelegateCreate(int32_t num_threads);
void XnnpackDelegateDelete(TfLiteDelegate* delegate);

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


#endif  // DUET_MEDIA_TFLITE_RUNTIME_H
