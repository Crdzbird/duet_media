#import "include/duet_media_detection/DuetMediaDetectionPlugin.h"

/// Google publishes no CocoaPods runtime for macOS, and its Swift package has none
/// for the simulator on an Intel Mac. Those apps still build, and report that
/// object detection is not available.
#if TARGET_OS_OSX && defined(COCOAPODS)
#define DUET_HAS_RUNTIME 0
#elif TARGET_OS_SIMULATOR && defined(__x86_64__) && !defined(COCOAPODS)
#define DUET_HAS_RUNTIME 0
#else
#define DUET_HAS_RUNTIME 1
#endif

#if DUET_HAS_RUNTIME
/// Only the addresses are needed here, so the functions are declared without
/// their real parameters. That way this file compiles the same with the
/// CocoaPods and the Swift Package Manager builds of the runtime, which have
/// different headers. duet_media calls them with the right types.
extern void TfLiteModelCreateFromFile(void);
extern void TfLiteModelDelete(void);
extern void TfLiteInterpreterOptionsCreate(void);
extern void TfLiteInterpreterOptionsDelete(void);
extern void TfLiteInterpreterOptionsSetNumThreads(void);
extern void TfLiteInterpreterOptionsAddDelegate(void);
extern void TfLiteInterpreterCreate(void);
extern void TfLiteInterpreterDelete(void);
extern void TfLiteInterpreterAllocateTensors(void);
extern void TfLiteInterpreterInvoke(void);
extern void TfLiteInterpreterGetInputTensor(void);
extern void TfLiteInterpreterGetOutputTensor(void);
extern void TfLiteInterpreterGetOutputTensorCount(void);
extern void TfLiteTensorCopyFromBuffer(void);
extern void TfLiteTensorData(void);
extern void TfLiteTensorDim(void);
extern void TfLiteTensorNumDims(void);
extern void TfLiteTensorType(void);
extern void TfLiteXNNPackDelegateOptionsDefault(void);
extern void TfLiteXNNPackDelegateCreate(void);
extern void TfLiteXNNPackDelegateDelete(void);

#define DUET_FUNCTION(name) @#name : [NSValue valueWithPointer:(const void *)&name]
#endif

@implementation DuetMediaDetectionPlugin

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
}

+ (nullable NSValue *)runtimeFunctionNamed:(NSString *)name {
#if DUET_HAS_RUNTIME
  static NSDictionary<NSString *, NSValue *> *functions;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    functions = @{
      DUET_FUNCTION(TfLiteModelCreateFromFile),
      DUET_FUNCTION(TfLiteModelDelete),
      DUET_FUNCTION(TfLiteInterpreterOptionsCreate),
      DUET_FUNCTION(TfLiteInterpreterOptionsDelete),
      DUET_FUNCTION(TfLiteInterpreterOptionsSetNumThreads),
      DUET_FUNCTION(TfLiteInterpreterOptionsAddDelegate),
      DUET_FUNCTION(TfLiteInterpreterCreate),
      DUET_FUNCTION(TfLiteInterpreterDelete),
      DUET_FUNCTION(TfLiteInterpreterAllocateTensors),
      DUET_FUNCTION(TfLiteInterpreterInvoke),
      DUET_FUNCTION(TfLiteInterpreterGetInputTensor),
      DUET_FUNCTION(TfLiteInterpreterGetOutputTensor),
      DUET_FUNCTION(TfLiteInterpreterGetOutputTensorCount),
      DUET_FUNCTION(TfLiteTensorCopyFromBuffer),
      DUET_FUNCTION(TfLiteTensorData),
      DUET_FUNCTION(TfLiteTensorDim),
      DUET_FUNCTION(TfLiteTensorNumDims),
      DUET_FUNCTION(TfLiteTensorType),
      DUET_FUNCTION(TfLiteXNNPackDelegateOptionsDefault),
      DUET_FUNCTION(TfLiteXNNPackDelegateCreate),
      DUET_FUNCTION(TfLiteXNNPackDelegateDelete),
    };
  });
  return functions[name];
#else
  return nil;
#endif
}

@end
