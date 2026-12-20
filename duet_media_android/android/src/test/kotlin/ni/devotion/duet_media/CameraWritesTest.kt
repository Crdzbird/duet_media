package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class CameraWritesTest {
    private val log = mutableListOf<String>()
    private val writes = CameraWrites(
        post = { log += "post"; it() },
        arm = { log += "arm" },
        disarm = { log += "disarm" },
    )

    @Test
    fun aQuietCameraDoesNotWait() {
        writes.whenEnded { log += "run" }
        assertEquals(listOf("run"), log)
    }

    @Test
    fun aWritingCameraRunsItAfterTheLastFrame() {
        writes.began()
        writes.whenEnded { log += "run" }
        assertEquals(listOf("arm"), log)
        writes.ended()
        assertEquals(listOf("arm", "disarm", "post", "run"), log)
    }

    @Test
    fun aPauseBeforeTheCommandDoesNotCount() {
        writes.began()
        writes.paused()
        writes.whenEnded { log += "run" }
        assertEquals(listOf("arm"), log)
        writes.paused()
        assertEquals("run", log.last())
    }

    @Test
    fun aCommandRunsOnce() {
        writes.began()
        writes.whenEnded { log += "run" }
        writes.ended()
        writes.began()
        writes.ended()
        assertEquals(1, log.count { it == "run" })
    }

    @Test
    fun anEndThatNobodyWaitsForIsSilent() {
        writes.began()
        writes.ended()
        assertTrue(log.isEmpty())
    }
}
