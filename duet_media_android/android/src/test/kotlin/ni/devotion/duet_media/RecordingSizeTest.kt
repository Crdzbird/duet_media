package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals

class RecordingSizeTest {
    private val uhd = PixelSize(3840, 2160)
    private val fhd = PixelSize(1920, 1080)
    private val hd = PixelSize(1280, 720)
    private val vga = PixelSize(640, 480)

    @Test
    fun aSizeTheDeviceHasIsKept() {
        assertEquals(fhd, closestSize(fhd, listOf(uhd, fhd, hd, vga)))
    }

    @Test
    fun theNextSmallerPresetComesBeforeLargerOddSizes() {
        val odd = PixelSize(1440, 1080)
        assertEquals(hd, closestSize(fhd, listOf(uhd, odd, hd, vga)))
        assertEquals(fhd, closestSize(uhd, listOf(PixelSize(4096, 2160), fhd, hd)))
    }

    @Test
    fun aSmallCameraGivesItsLargestSize() {
        val small = listOf(vga, PixelSize(352, 288), PixelSize(176, 144))
        assertEquals(vga, closestSize(fhd, small))
        assertEquals(PixelSize(352, 288), closestSize(vga, small.drop(1)))
    }

    @Test
    fun aCameraWithoutASmallEnoughSizeGivesItsSmallest() {
        assertEquals(hd, closestSize(vga, listOf(fhd, hd)))
    }

    @Test
    fun nothingToChooseFromKeepsTheRequest() {
        assertEquals(fhd, closestSize(fhd, emptyList()))
    }

    @Test
    fun sizesAreRoundedUpToTheAlignmentOfTheEncoder() {
        assertEquals(1088, roundUp(1080, 16))
        assertEquals(1080, roundUp(1080, 2))
    }
}
