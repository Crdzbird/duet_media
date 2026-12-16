package com.example.duet_media.example

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // The camera probe (see CameraTopologyProbe) is only in the example, so the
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
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "duet_media_example/recording_sound",
        ).setMethodCallHandler { call, result ->
            val main = Handler(Looper.getMainLooper())
            Thread {
                val reply = runCatching {
                    when (call.method) {
                        "inspect" -> RecordingSoundProbe.inspect(
                            call.argument<String>("path")!!,
                        )
                        "concurrentMicrophone" ->
                            RecordingSoundProbe.concurrentMicrophone(
                                applicationContext,
                                call.argument<Int>("durationMs")!!.toLong(),
                            )
                        else -> null
                    }
                }
                main.post {
                    reply.fold(
                        onSuccess = { value ->
                            if (value == null) {
                                result.notImplemented()
                            } else {
                                result.success(value)
                            }
                        },
                        onFailure = { error ->
                            result.error("probe_failed", error.toString(), null)
                        },
                    )
                }
            }.start()
        }
    }
}
