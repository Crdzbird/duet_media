package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

internal class PhotoSlotTest {
    private class Photo(val timestamp: Long) {
        var isClosed = false
    }

    private val slot = PhotoSlot<Photo>({ it.timestamp }, { it.isClosed = true })
    private val request = request("back")

    private fun request(cameraId: String) = PhotoSlot.Request(cameraId, "/photo.jpg") {}

    @Test
    fun `an image that follows its exposure is the photo`() {
        assertTrue(slot.begin(request))
        assertNull(slot.started(request, 7))
        val image = Photo(7)
        assertSame(image, slot.arrived("back", image))
        assertFalse(image.isClosed)
    }

    @Test
    fun `an image that comes before its exposure waits for it`() {
        slot.begin(request)
        val image = Photo(7)
        assertNull(slot.arrived("back", image))
        assertFalse(image.isClosed)
        assertSame(image, slot.started(request, 7))
    }

    @Test
    fun `an image of an earlier photo is closed`() {
        slot.begin(request)
        slot.started(request, 7)
        val late = Photo(3)
        assertNull(slot.arrived("back", late))
        assertTrue(late.isClosed)
        assertTrue(slot.isBusy)
    }

    @Test
    fun `a waiting image of an earlier photo is closed`() {
        slot.begin(request)
        val late = Photo(3)
        slot.arrived("back", late)
        assertNull(slot.started(request, 7))
        assertTrue(late.isClosed)
    }

    @Test
    fun `only the newest image waits`() {
        slot.begin(request)
        val first = Photo(3)
        val second = Photo(7)
        slot.arrived("back", first)
        slot.arrived("back", second)
        assertTrue(first.isClosed)
        assertSame(second, slot.started(request, 7))
    }

    @Test
    fun `an image of the other camera or of no photo is closed`() {
        val unexpected = Photo(1)
        assertNull(slot.arrived("back", unexpected))
        assertTrue(unexpected.isClosed)
        slot.begin(request)
        val other = Photo(2)
        assertNull(slot.arrived("front", other))
        assertTrue(other.isClosed)
    }

    @Test
    fun `one photo at a time`() {
        val next = request("front")
        assertTrue(slot.begin(request))
        assertFalse(slot.begin(next))
        assertFalse(slot.end(next))
        assertTrue(slot.end(request))
        assertTrue(slot.begin(next))
    }

    @Test
    fun `a photo that ends drops its waiting image`() {
        slot.begin(request)
        val image = Photo(7)
        slot.arrived("back", image)
        assertEquals(request, slot.take())
        assertTrue(image.isClosed)
        assertNull(slot.take())
        assertNull(slot.started(request, 7))
    }
}
