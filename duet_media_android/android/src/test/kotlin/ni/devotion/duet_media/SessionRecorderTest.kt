package ni.devotion.duet_media

import android.media.MediaRecorder
import android.view.Surface
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import org.mockito.Mockito.inOrder
import org.mockito.Mockito.mock
import org.mockito.Mockito.never
import org.mockito.Mockito.times
import org.mockito.Mockito.verify
import org.mockito.Mockito.verifyNoInteractions
import org.mockito.Mockito.verifyNoMoreInteractions

internal class SessionRecorderTest {
    private class Engine(
        private val playable: Boolean = true,
        override val failure: String? = null,
    ) : RecordingEngine {
        val calls = mutableListOf<String>()
        override val surface: Surface = mock(Surface::class.java)
        override fun start() {
            calls += "start"
        }
        override fun pause() {
            calls += "pause"
        }
        override fun resume() {
            calls += "resume"
        }
        override fun stopAndRelease(): Boolean {
            calls += "stop"
            return playable
        }
        override fun abandonAndRelease() {
            calls += "abandon"
        }
    }

    private val folder = createTempDirectory().toFile()
    private val events = mock(CameraSessionManager::class.java)
    private val recorder = SessionRecorder(events, RecordingAutoStop({ 0 }, {}, {}))

    private fun file(name: String) = File(folder, name).apply { writeText(name) }

    private fun prepare(vararg engines: Engine): List<File> {
        assertTrue(recorder.reserve())
        val takes = engines.mapIndexed { i, engine ->
            ActiveRecording.Take(engine, file("$i.mp4"), "$i")
        }
        recorder.prepared(ActiveRecording(takes, emptyMap()))
        return takes.map { it.file }
    }

    @Test
    fun `a recording runs, pauses and announces its file`() {
        val engine = Engine()
        val (file) = prepare(engine)
        recorder.start()
        recorder.start()
        recorder.pause()
        assertTrue(recorder.isRunning)
        recorder.resume()
        assertTrue(recorder.stop())
        assertEquals(listOf("start", "pause", "resume", "stop"), engine.calls)
        verify(events).sendVideoFileReady(file.path, "0")
        verify(events).onRecordingEnded()
        assertFalse(recorder.isBusy)
        assertNull(recorder.current)
    }

    @Test
    fun `one encoder that needs a quiet camera is enough`() {
        fun recording(vararg engines: RecordingEngine) = ActiveRecording(
            engines.map { ActiveRecording.Take(it, file("x.mp4"), "0") }, emptyMap(),
        )
        val platform = MediaRecorderEngine(mock(MediaRecorder::class.java))
        assertFalse(recording(platform, platform).needsQuietCamera)
        assertTrue(recording(platform, Engine()).needsQuietCamera)
    }

    @Test
    fun `a second recording has to wait`() {
        prepare(Engine())
        assertFalse(recorder.reserve())
        recorder.start()
        assertFalse(recorder.reserve())
        recorder.stop()
        assertTrue(recorder.reserve())
    }

    @Test
    fun `a stop during the start cancels it`() {
        val engine = Engine()
        val (file) = prepare(engine)
        assertFalse(recorder.stop(forApp = true))
        assertTrue(recorder.isCancelled)
        recorder.abandonStart()
        assertEquals(listOf("abandon"), engine.calls)
        assertFalse(file.exists())
        assertFalse(recorder.isBusy)
        verify(events).onRecordingEnded()
        val message = "The recording was stopped before it started"
        verify(events).sendError("recording_failed", message)
    }

    @Test
    fun `a start the app did not stop ends without an error`() {
        prepare(Engine())
        recorder.abandonStart()
        prepare(Engine())
        recorder.stop()
        recorder.abandonStart()
        verify(events, times(2)).onRecordingEnded()
        verifyNoMoreInteractions(events)
    }

    @Test
    fun `an awaited file does not carry over to the next recording`() {
        prepare(Engine())
        recorder.stop(forApp = true)
        recorder.abandonStart()
        prepare(Engine())
        recorder.stop()
        recorder.abandonStart()
        val message = "The recording was stopped before it started"
        verify(events, times(1)).sendError("recording_failed", message)
    }

    @Test
    fun `a file without content is deleted and not announced`() {
        val (good, broken) = prepare(Engine(), Engine(playable = false))
        recorder.start()
        recorder.stop()
        verify(events).sendVideoFileReady(good.path, "0")
        verify(events, never()).sendVideoFileReady(broken.path, "1")
        assertTrue(good.exists())
        assertFalse(broken.exists())
    }

    @Test
    fun `an error announces what was filmed before it`() {
        val (file) = prepare(Engine())
        recorder.start()
        recorder.fail("session_error", "gone", "0")
        val order = inOrder(events)
        order.verify(events).sendVideoFileReady(file.path, "0")
        order.verify(events).sendError("session_error", "gone", "0")
        order.verify(events).onRecordingEnded()
    }

    @Test
    fun `an error during the start leaves no file`() {
        val engine = Engine()
        val (file) = prepare(engine)
        recorder.fail("session_error", "gone")
        assertEquals(listOf("abandon"), engine.calls)
        assertFalse(file.exists())
        verify(events).sendError("session_error", "gone")
    }

    @Test
    fun `only a start can be abandoned and only an idle session refuses`() {
        recorder.abandonStart()
        verifyNoInteractions(events)
        recorder.refused()
        verify(events, times(1)).onRecordingEnded()
        val engine = Engine()
        prepare(engine)
        recorder.refused()
        recorder.start()
        recorder.abandonStart()
        assertTrue(recorder.isRunning)
        assertEquals(listOf("start"), engine.calls)
        verify(events, times(1)).onRecordingEnded()
    }

    @Test
    fun `a cut short recording is announced, then its failure`() {
        val (file) = prepare(Engine(failure = "No space left"))
        recorder.start()
        recorder.stop()
        val order = inOrder(events)
        order.verify(events).sendVideoFileReady(file.path, "0")
        order.verify(events).sendError("recording_failed", "No space left", "0")
    }

    @Test
    fun `a recording without a file is a failure`() {
        prepare(Engine(playable = false), Engine())
        recorder.start()
        recorder.stop()
        val message = "The recording has no video that can be played"
        verify(events).sendError("recording_failed", message, "0")
        verify(events, never()).sendError("recording_failed", message, "1")
    }
}
