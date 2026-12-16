#import <TargetConditionals.h>

#if TARGET_OS_OSX
#import <FlutterMacOS/FlutterMacOS.h>
#else
#import <Flutter/Flutter.h>
#endif

NS_ASSUME_NONNULL_BEGIN

/// Brings the TensorFlow Lite runtime into an app and tells duet_media where its
/// functions are. It has no channel of its own.
@interface DuetMediaDetectionPlugin : NSObject <FlutterPlugin>

/// The address of one function of the TensorFlow Lite C API, or nil when
/// duet_media does not use it. duet_media_darwin finds this method at run time,
/// so neither package depends on the other.
+ (nullable NSValue *)runtimeFunctionNamed:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
