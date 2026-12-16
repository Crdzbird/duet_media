# duet_media_android consumer ProGuard/R8 rules.
#
# The C++ side resolves ni.devotion.duet_media.NativeDetector by name
# (FindClass + RegisterNatives in jni_bridge.cpp JNI_OnLoad), so neither the
# class name nor its `external` (native) member names may be renamed or
# stripped by the consuming app's minification.
#
# This must be a full -keep, not -keepclasseswithmembernames: the latter
# only prevents renaming and still lets R8 REMOVE a native method that no
# Kotlin code calls. RegisterNatives registers the whole table in one call
# and fails if a single method is missing, which makes JNI_OnLoad return
# JNI_ERR and stops the library loading. tools/release_jni_check.sh asserts
# this against a release APK.
-keep class ni.devotion.duet_media.NativeDetector { *; }
-keep class ni.devotion.duet_media.NativeDetector$Companion { *; }

# Keep native-method names everywhere in this package - RegisterNatives
# matches the Kotlin companion-object externals by exact name/signature.
-keepclasseswithmembernames,includedescriptorclasses class ni.devotion.duet_media.** {
    native <methods>;
}
