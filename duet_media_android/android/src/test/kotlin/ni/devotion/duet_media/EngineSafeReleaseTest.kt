package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class EngineSafeReleaseTest {
    private val detachedMessage =
        "Cannot execute operation because FlutterJNI is not attached to native."

    @Test
    fun releaseRunsWhileTheEngineIsAttached() {
        var released = 0
        assertTrue(EngineSafeRelease.run(engineAttached = true) { released++ })
        assertEquals(1, released)
    }

    @Test
    fun aFailureWhileAttachedStillPropagates() {
        assertFailsWith<RuntimeException> {
            EngineSafeRelease.run(engineAttached = true) {
                throw RuntimeException(detachedMessage)
            }
        }
    }

    @Test
    fun theDetachedEngineFailureIsDroppedAfterDetach() {
        var readersClosed = false
        val ok = EngineSafeRelease.run(engineAttached = false) {
            readersClosed = true
            throw RuntimeException(detachedMessage)
        }
        assertFalse(ok)
        assertTrue(readersClosed)
    }

    @Test
    fun aCleanReleaseAfterDetachReportsSuccess() {
        assertTrue(EngineSafeRelease.run(engineAttached = false) {})
    }

    @Test
    fun errorsThatAreNotRuntimeExceptionsAreNeverSwallowed() {
        assertFailsWith<IllegalAccessError> {
            EngineSafeRelease.run(engineAttached = false) {
                throw IllegalAccessError("not a texture failure")
            }
        }
    }
}
