package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class CameraWatchListTest {
    @Test
    fun aLostCameraIsReadyOnceNothingHoldsACamera() {
        val list = CameraWatchList()
        assertTrue(list.arm("1"))
        assertFalse(list.arm("1"))
        list.markUnavailable("1")
        assertEquals(emptyList(), list.takeReady())
        list.markAvailable("1")
        assertEquals(listOf("1"), list.takeReady())
        assertEquals(emptyList(), list.takeReady())
        assertTrue(list.isEmpty)
    }

    @Test
    fun anEvictedCameraWaitsWhileAConflictingCameraIsHeld() {
        val list = CameraWatchList()
        list.arm("0")
        list.markAvailable("0")
        list.markUnavailable("1")
        assertEquals(emptyList(), list.takeReady())
        list.markAvailable("1")
        assertEquals(listOf("0"), list.takeReady())
    }

    @Test
    fun everyLostCameraIsReportedWhenTheyAllComeBack() {
        val list = CameraWatchList()
        list.arm("0")
        list.arm("1")
        assertEquals(setOf("0", "1"), list.takeReady().toSet())
    }

    @Test
    fun resetForgetsAvailabilityButKeepsTheWatch() {
        val list = CameraWatchList()
        list.arm("0")
        list.markUnavailable("1")
        list.resetAvailability()
        assertEquals(listOf("0"), list.takeReady())
    }

    @Test
    fun clearStopsEveryWatch() {
        val list = CameraWatchList()
        list.arm("0")
        list.arm("1")
        list.clear()
        assertTrue(list.isEmpty)
        assertEquals(emptyList(), list.takeReady())
    }
}
