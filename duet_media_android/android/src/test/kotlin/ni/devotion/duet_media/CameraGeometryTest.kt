package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

internal class CameraGeometryTest {
    @Test
    fun `a back camera turns against the display and a front camera with it`() {
        val display = listOf(0, 90, 180, 270)
        assertEquals(listOf(90, 0, 270, 180), display.map { uprightRotation(90, it, front = false) })
        assertEquals(listOf(270, 0, 90, 180), display.map { uprightRotation(270, it, front = true) })
    }

    @Test
    fun `a dual session gets smaller step by step`() {
        val steps = generateSequence(PixelSize(3840, 2160), ::nextSmaller).map { it.width }.toList()
        assertEquals(listOf(3840, 1920, 1280, 640), steps)
        assertEquals(PixelSize(640, 480), nextSmaller(PixelSize(1024, 768)))
        assertNull(nextSmaller(PixelSize(640, 480)))
    }

    @Test
    fun `a bitrate stays in the range an encoder takes`() {
        assertEquals(6_000_000, videoBitrate(null, default = 6_000_000))
        assertEquals(100_000, videoBitrate(1, default = 6_000_000))
        assertEquals(Int.MAX_VALUE, videoBitrate(Long.MAX_VALUE, default = 6_000_000))
    }
}
