package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

internal class RecordingAutoStopTest {
    private var clock = 1_000L
    private var armed: Long? = null
    private val autoStop = RecordingAutoStop(
        now = { clock },
        arm = { armed = it },
        disarm = { armed = null },
    )

    @Test
    fun `a manual limit is armed as given`() {
        autoStop.schedule(5_000)
        assertEquals(5_000, armed)
        assertFalse(autoStop.isDetectionRecording)
    }

    @Test
    fun `no limit arms nothing and cancels an older timer`() {
        autoStop.schedule(5_000)
        autoStop.schedule(null)
        assertNull(armed)
    }

    @Test
    fun `each detection moves the stop, up to the cap`() {
        autoStop.beginDetectionRecording()
        autoStop.extendDetectionRecording(windowMs = 3_000, capMs = 5_000)
        assertEquals(3_000, armed)
        clock += 2_500
        autoStop.extendDetectionRecording(windowMs = 3_000, capMs = 5_000)
        assertEquals(2_500, armed)
    }

    @Test
    fun `a detection after the cap stops at once`() {
        autoStop.beginDetectionRecording()
        clock += 9_000
        autoStop.extendDetectionRecording(windowMs = 3_000, capMs = 5_000)
        assertEquals(0, armed)
    }

    @Test
    fun `a pause freezes the time that is left`() {
        autoStop.schedule(5_000)
        clock += 2_000
        autoStop.pause()
        assertNull(armed)
        clock += 60_000
        autoStop.resume()
        assertEquals(3_000, armed)
    }

    @Test
    fun `the cap does not count paused time`() {
        autoStop.beginDetectionRecording()
        autoStop.extendDetectionRecording(windowMs = null, capMs = 5_000)
        clock += 1_000
        autoStop.pause()
        clock += 60_000
        autoStop.resume()
        autoStop.extendDetectionRecording(windowMs = 10_000, capMs = 5_000)
        assertEquals(4_000, armed)
    }

    @Test
    fun `a detection during a pause does not arm the timer until the resume`() {
        autoStop.beginDetectionRecording()
        autoStop.extendDetectionRecording(windowMs = 3_000, capMs = null)
        autoStop.pause()
        clock += 10_000
        autoStop.extendDetectionRecording(windowMs = 3_000, capMs = null)
        assertNull(armed)
        autoStop.resume()
        assertEquals(3_000, armed)
    }

    @Test
    fun `reset after a failed start lets the next detection start again`() {
        autoStop.beginDetectionRecording()
        autoStop.extendDetectionRecording(windowMs = 3_000, capMs = null)
        assertTrue(autoStop.isDetectionRecording)
        autoStop.reset()
        assertFalse(autoStop.isDetectionRecording)
        assertNull(armed)
    }

    @Test
    fun `reset during a pause does not hold back the next recording`() {
        autoStop.schedule(5_000)
        autoStop.pause()
        autoStop.reset()
        autoStop.schedule(2_000)
        assertEquals(2_000, armed)
    }
}
