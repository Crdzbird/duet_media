package ni.devotion.duet_media

import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

internal class EventLaneTest {
    private val delivered = mutableListOf<String>()
    private val lane = EventLane { delivered += it.type }

    private fun drain() {
        val done = CountDownLatch(1)
        lane.run { done.countDown() }
        assertTrue(done.await(2, TimeUnit.SECONDS))
    }

    @Test
    fun `an event waits for slower work that was sent before it`() {
        val slow = CountDownLatch(1)
        lane.run { deliver ->
            slow.await(2, TimeUnit.SECONDS)
            deliver(ApiCaptureEvent(type = "videoFileReady"))
        }
        lane.send(ApiCaptureEvent(type = "stateChanged"))
        assertEquals(emptyList(), delivered)
        slow.countDown()
        drain()
        assertEquals(listOf("videoFileReady", "stateChanged"), delivered)
    }

    @Test
    fun `work that fails is reported and does not stop later events`() {
        lane.run { error("no space left") }
        lane.send(ApiCaptureEvent(type = "stateChanged"))
        drain()
        assertEquals(listOf("error", "stateChanged"), delivered)
    }
}
