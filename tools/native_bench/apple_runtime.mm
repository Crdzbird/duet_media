#import "include/duet_media_detection/DuetMediaDetectionPlugin.h"

#include "bridge.h"

/// Connects the detector before main() runs, as the plugin does in an app.
__attribute__((constructor)) static void connect_runtime() {
    detector_set_runtime_resolver([](const char* name) -> const void* {
        return [DuetMediaDetectionPlugin runtimeFunctionNamed:@(name)].pointerValue;
    });
}
