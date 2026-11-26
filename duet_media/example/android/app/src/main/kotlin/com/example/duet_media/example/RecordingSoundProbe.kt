package com.example.duet_media.example

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaRecorder
import android.os.Build
import java.io.File
import java.nio.ByteBuffer

/**
 * Example-only checks behind `integration_test/recording_sound_test.dart`.
 *
 * [inspect] reads a recorded file with [MediaExtractor], apart from the
 * plugin, so the test does not trust the plugin's own `hasAudio` report
 * to prove that report. [concurrentMicrophone] answers whether two
 * [MediaRecorder]s of one app both receive the microphone at the same
 * time, which is what dual camera recording does on Android, on any
 * device, including one that cannot run two cameras.
 */
object RecordingSoundProbe {

    /**
     * Track facts of the file at [path]: every track's mime type, the
     * audio track's sample count and the audio and video durations.
     */
    fun inspect(path: String): Map<String, Any> {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(path)
            val mimes = mutableListOf<String>()
            var audioSamples = 0L
            var audioDurationUs = 0L
            var videoDurationUs = 0L
            for (index in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(index)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: "unknown"
                mimes.add(mime)
                val duration = durationOf(format)
                if (mime.startsWith("video/")) videoDurationUs = duration
                if (mime.startsWith("audio/")) {
                    audioDurationUs = duration
                    audioSamples = countSamples(extractor, index)
                }
            }
            return mapOf(
                "mimes" to mimes,
                "audioSamples" to audioSamples,
                "audioDurationMs" to audioDurationUs / 1000L,
                "videoDurationMs" to videoDurationUs / 1000L,
            )
        } finally {
            extractor.release()
        }
    }

    /**
     * Records [durationMs] of microphone sound into two files with two
     * [MediaRecorder]s running at once, then reports each file's
     * [inspect] facts and, on API 29 and later, whether the system
     * silenced either recorder while both ran.
     */
    fun concurrentMicrophone(context: Context, durationMs: Long): Map<String, Any> {
        val dir = context.cacheDir
        val first = File(dir, "probe_mic_first.m4a")
        val second = File(dir, "probe_mic_second.m4a")
        val recorders = listOf(audioRecorder(context, first), audioRecorder(context, second))
        val silenced = mutableListOf<Boolean>()
        try {
            recorders.forEach { it.start() }
            Thread.sleep(durationMs / 2)
            recorders.forEach { silenced.add(isSilenced(it)) }
            Thread.sleep(durationMs - durationMs / 2)
        } finally {
            recorders.forEach { recorder ->
                runCatching { recorder.stop() }
                recorder.release()
            }
        }
        return mapOf(
            "silencedKnown" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q),
            "silenced" to silenced,
            "files" to listOf(inspect(first.absolutePath), inspect(second.absolutePath)),
        )
    }

    private fun isSilenced(recorder: MediaRecorder): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        return recorder.activeRecordingConfiguration?.isClientSilenced ?: true
    }

    private fun audioRecorder(context: Context, file: File): MediaRecorder {
        val recorder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            MediaRecorder(context)
        } else {
            @Suppress("DEPRECATION")
            MediaRecorder()
        }
        recorder.setAudioSource(MediaRecorder.AudioSource.MIC)
        recorder.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
        recorder.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
        recorder.setAudioEncodingBitRate(128_000)
        recorder.setAudioSamplingRate(44_100)
        recorder.setOutputFile(file.absolutePath)
        recorder.prepare()
        return recorder
    }

    private fun durationOf(format: MediaFormat): Long =
        if (format.containsKey(MediaFormat.KEY_DURATION)) {
            format.getLong(MediaFormat.KEY_DURATION)
        } else {
            0L
        }

    private fun countSamples(extractor: MediaExtractor, track: Int): Long {
        extractor.selectTrack(track)
        val buffer = ByteBuffer.allocate(1 shl 20)
        var count = 0L
        while (extractor.readSampleData(buffer, 0) >= 0) {
            count++
            extractor.advance()
        }
        extractor.unselectTrack(track)
        return count
    }
}
