package ni.devotion.duet_media

import android.os.Handler
import kotlin.test.Test
import kotlin.test.assertEquals
import org.mockito.ArgumentCaptor
import org.mockito.ArgumentMatchers.eq
import org.mockito.Mockito.mock
import org.mockito.Mockito.times
import org.mockito.Mockito.verify
import org.mockito.Mockito.verifyNoInteractions

internal class AutoCaptureTest {
    private val handler = mock(Handler::class.java)
    private var isFree = true
    private var photos = 0
    private val capture = AutoCapture(handler, { isFree }, { photos++ })

    private fun frames(count: Int) = repeat(count) { capture.onFrame() }

    private fun everyFrames(count: Long) =
        ApiAutoCaptureConfig(type = ApiAutoCaptureType.FRAME_INTERVAL, frameCount = count)

    @Test
    fun `a photo every few frames`() {
        capture.start(everyFrames(3))
        frames(2)
        assertEquals(0, photos)
        frames(4)
        assertEquals(2, photos)
        verifyNoInteractions(handler)
    }

    @Test
    fun `a photo waits for the one in flight`() {
        capture.start(everyFrames(2))
        isFree = false
        frames(5)
        assertEquals(0, photos)
        isFree = true
        frames(1)
        assertEquals(1, photos)
    }

    @Test
    fun `frames do nothing when stopped`() {
        frames(100)
        capture.start(everyFrames(2))
        capture.stop()
        frames(100)
        assertEquals(0, photos)
    }

    @Test
    fun `a photo every interval until it stops`() {
        capture.start(ApiAutoCaptureConfig(type = ApiAutoCaptureType.TIMED, intervalMs = 500))
        val task = ArgumentCaptor.forClass(Runnable::class.java)
        verify(handler).postDelayed(task.capture(), eq(500L))
        task.value.run()
        assertEquals(1, photos)
        verify(handler, times(2)).postDelayed(task.value, 500L)
        capture.stop()
        verify(handler).removeCallbacks(task.value)
    }
}
