# duet_media_android consumer ProGuard/R8 rules.
#
# The C++ side resolves ni.devotion.duet_media.NativeDetector by name
# (FindClass + RegisterNatives in jni_bridge.cpp JNI_OnLoad), so neither the
# class name nor its `external` (native) member names may be renamed or
# stripped by the consuming app's minification.
-keepclasseswithmembernames class ni.devotion.duet_media.NativeDetector { *; }

# Keep native-method names everywhere in this package — RegisterNatives
# matches the Kotlin companion-object externals by exact name/signature.
-keepclasseswithmembernames,includedescriptorclasses class ni.devotion.duet_media.** {
    native <methods>;
}
