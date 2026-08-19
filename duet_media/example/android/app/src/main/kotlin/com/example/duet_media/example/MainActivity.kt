package com.example.duet_media.example

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Roadmap N1 probe (see CameraTopologyProbe): example-only, so the
    // measurement that gates Part 4 can be taken without adding capability
    // fields to the plugin's public API first.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "duet_media_example/camera_topology",
        ).setMethodCallHandler { call, result ->
            if (call.method == "probe") {
                result.success(CameraTopologyProbe.probe(applicationContext))
            } else {
                result.notImplemented()
            }
        }
    }
}
