package ni.devotion.duet_media

import android.hardware.camera2.CaptureRequest
import android.view.Surface
import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.mockito.Mockito.mock
import org.mockito.Mockito.times
import org.mockito.Mockito.verify
import org.mockito.Mockito.verifyNoInteractions

internal class AnalysisTargetTest {
    private val builder = mock(CaptureRequest.Builder::class.java)
    private val surface = mock(Surface::class.java)

    @Test
    fun `the surface follows whether frames are wanted`() {
        val target = AnalysisTarget(builder, surface)
        assertTrue(target.update(wanted = true))
        assertTrue(target.update(wanted = false))
        verify(builder).addTarget(surface)
        verify(builder).removeTarget(surface)
    }

    @Test
    fun `nothing is sent again when nothing changed`() {
        val target = AnalysisTarget(builder, surface)
        assertFalse(target.update(wanted = false))
        assertTrue(target.update(wanted = true))
        assertFalse(target.update(wanted = true))
        verify(builder, times(1)).addTarget(surface)
    }

    @Test
    fun `an only target stays even when nobody reads it`() {
        val target = AnalysisTarget(builder, surface, required = true)
        assertTrue(target.update(wanted = false))
        assertFalse(target.update(wanted = true))
        verify(builder).addTarget(surface)
    }

    @Test
    fun `a session without analysis is left alone`() {
        assertFalse(AnalysisTarget(builder, null).update(wanted = true))
        verifyNoInteractions(builder)
    }
}
