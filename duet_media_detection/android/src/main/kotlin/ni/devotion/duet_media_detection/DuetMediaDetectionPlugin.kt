package ni.devotion.duet_media_detection

import io.flutter.embedding.engine.plugins.FlutterPlugin

/**
 * Registers nothing.
 *
 * Flutter requires a plugin class for a package that declares an Android
 * platform, but this package has no behaviour: it exists so that its
 * Gradle `implementation` dependency pulls the TFLite runtime into the
 * APK. All camera and detection logic lives in duet_media_android, which
 * resolves the runtime's symbols with dlopen at model-load time.
 */
class DuetMediaDetectionPlugin : FlutterPlugin {
    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) = Unit
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) = Unit
}
