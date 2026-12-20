package ni.devotion.duet_media

import android.view.Surface
import io.flutter.view.TextureRegistry
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import org.mockito.Mockito.mock

class SurfaceProducerReleaseTest {
    @Test
    fun aSurfaceTextureProducerThatWasNeverUsedIsReleased() {
        val producer = FakeProducer(isSurfaceTexture = true)
        EngineSafeRelease.releaseProducer(engineAttached = true, producer)
        assertEquals(listOf("getSurface", "release"), producer.calls)
    }

    @Test
    fun aUsedSurfaceTextureProducerIsReleased() {
        val producer = FakeProducer(isSurfaceTexture = true)
        producer.surface
        EngineSafeRelease.releaseProducer(engineAttached = true, producer)
        assertEquals("release", producer.calls.last())
    }

    @Test
    fun anImageReaderProducerGetsNoSurfaceJustToBeReleased() {
        val producer = FakeProducer(isSurfaceTexture = false)
        EngineSafeRelease.releaseProducer(engineAttached = true, producer)
        assertEquals(listOf("release"), producer.calls)
    }

    @Test
    fun aFailedReleaseStillPropagatesWhileAttached() {
        val producer = FakeProducer(isSurfaceTexture = true, failure = IllegalStateException())
        assertFailsWith<IllegalStateException> {
            EngineSafeRelease.releaseProducer(engineAttached = true, producer)
        }
    }

    @Test
    fun aFailedReleaseIsDroppedAfterDetach() {
        val producer = FakeProducer(isSurfaceTexture = true, failure = IllegalStateException())
        assertFalse(EngineSafeRelease.releaseProducer(engineAttached = false, producer))
    }

    /**
     * Releases the way Flutter does: the SurfaceTexture producer uses its
     * surface without checking that there is one.
     */
    private class FakeProducer(
        private val isSurfaceTexture: Boolean,
        private val failure: RuntimeException? = null,
    ) : TextureRegistry.SurfaceProducer {
        val calls = mutableListOf<String>()
        private var created: Surface? = null

        override fun getSurface(): Surface {
            calls += "getSurface"
            return created ?: mock(Surface::class.java).also { created = it }
        }

        override fun release() {
            calls += "release"
            failure?.let { throw it }
            if (isSurfaceTexture && created == null) throw NullPointerException("surface")
            created = null
        }

        override fun handlesCropAndRotation() = isSurfaceTexture

        override fun getForcedNewSurface(): Surface = getSurface()

        override fun id() = 0L

        override fun setSize(width: Int, height: Int) = Unit

        override fun getWidth() = 0

        override fun getHeight() = 0

        override fun setCallback(callback: TextureRegistry.SurfaceProducer.Callback?) = Unit

        override fun scheduleFrame() = Unit
    }
}
