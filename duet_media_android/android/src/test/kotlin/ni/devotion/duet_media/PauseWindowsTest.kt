package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class PauseWindowsTest {

    @Test
    fun soundBeforeAnyPauseKeepsItsTime() {
        val pauses = PauseWindows()
        pauses.pause(5_000)
        pauses.resume(7_000)
        assertEquals(0L, pauses.pausedBefore(4_999))
    }

    @Test
    fun soundCapturedWhilePausedIsDropped() {
        val pauses = PauseWindows()
        pauses.pause(5_000)
        assertNull(pauses.pausedBefore(6_000), "inside an open pause")
        pauses.resume(7_000)
        assertNull(pauses.pausedBefore(5_000), "at the pause start")
        assertNull(pauses.pausedBefore(6_999), "inside a closed pause")
    }

    @Test
    fun soundAfterPausesShiftsByEveryEarlierPause() {
        val pauses = PauseWindows()
        pauses.pause(5_000)
        pauses.resume(7_000)
        pauses.pause(10_000)
        pauses.resume(10_500)
        assertEquals(2_000L, pauses.pausedBefore(7_000))
        assertEquals(2_000L, pauses.pausedBefore(9_999))
        assertEquals(2_500L, pauses.pausedBefore(12_000))
    }

    @Test
    fun soundArrivingLateIsJudgedByCaptureTime() {
        val pauses = PauseWindows()
        pauses.pause(5_000)
        pauses.resume(7_000)
        pauses.pause(20_000)
        assertEquals(2_000L, pauses.pausedBefore(8_000), "captured before the second pause")
        assertNull(pauses.pausedBefore(21_000))
    }

    @Test
    fun repeatedPauseAndResumeAreIgnored() {
        val pauses = PauseWindows()
        pauses.resume(1_000)
        pauses.pause(5_000)
        pauses.pause(6_000)
        pauses.resume(7_000)
        pauses.resume(9_000)
        assertEquals(2_000L, pauses.pausedBefore(10_000))
    }
}
