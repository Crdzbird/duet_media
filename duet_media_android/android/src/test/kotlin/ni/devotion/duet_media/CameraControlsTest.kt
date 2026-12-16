package ni.devotion.duet_media

import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CaptureRequest
import android.os.Handler
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.mockito.ArgumentCaptor
import org.mockito.ArgumentMatchers.any
import org.mockito.ArgumentMatchers.anyLong
import org.mockito.Mockito.atLeastOnce
import org.mockito.Mockito.mock
import org.mockito.Mockito.never
import org.mockito.Mockito.times
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`

internal class CameraControlsTest {
    private val handler = mock(Handler::class.java)
    private val state = mock(CameraControlState::class.java)
    private val request = mock(CaptureRequest.Builder::class.java)
    private val session = mock(CameraCaptureSession::class.java)
    private var running: CameraCaptureSession? = session

    private val controls = CameraControls(
        cameraId = "0",
        handler = handler,
        displayRotation = { 0 },
        session = { running },
        frameCallback = null,
        newState = { state },
    )

    private fun requestsSent(count: Int) =
        verify(session, times(count)).setRepeatingRequest(any(), any(), any())

    private fun nextStep(): Runnable {
        val step = ArgumentCaptor.forClass(Runnable::class.java)
        verify(handler, atLeastOnce()).postDelayed(step.capture(), anyLong())
        return step.value
    }

    @Test
    fun `a change is applied and sent at once`() {
        controls.repeat(session, request)
        assertTrue(controls.setExposureOffset(1.0).isSuccess)
        verify(state).setExposureOffset(1.0)
        verify(state, times(2)).applyTo(request)
        requestsSent(2)
    }

    @Test
    fun `without a session a change is kept for the next one`() {
        running = null
        assertTrue(controls.setExposureOffset(1.0).isSuccess)
        verify(state).setExposureOffset(1.0)
        requestsSent(0)
    }

    @Test
    fun `a request of a closed session is not sent again`() {
        controls.repeat(session, request)
        controls.forgetRequest()
        controls.setExposureMode("locked")
        requestsSent(1)
    }

    @Test
    fun `a camera without a flash refuses the torch`() {
        `when`(state.hasFlashUnit).thenReturn(false)
        val error = controls.setTorch(true).exceptionOrNull() as FlutterError
        assertEquals("torch_unavailable", error.code)
        verify(state, never()).torchEnabled = true
    }

    @Test
    fun `a ramp goes on until it ends`() {
        `when`(state.currentZoom).thenReturn(1f)
        controls.setZoom(2.0, rampDurationMs = 2 * ZOOM_STEP_MS)
        verify(state).setZoom(1.5)
        nextStep().run()
        verify(state).setZoom(2.0)
        verify(handler, times(1)).postDelayed(any(), anyLong())
    }

    @Test
    fun `a new zoom ends a ramp`() {
        `when`(state.currentZoom).thenReturn(1f)
        controls.setZoom(3.0, rampDurationMs = 2 * ZOOM_STEP_MS)
        val step = nextStep()
        controls.setZoom(1.0, rampDurationMs = null)
        step.run()
        verify(state, never()).setZoom(3.0)
    }

    @Test
    fun `a ramp ends on its target`() {
        assertEquals(listOf(2.0), zoomRamp(1.0, 2.0, 1))
        assertEquals(5.0, zoomRamp(1.0, 5.0, 60_000).last())
        assertEquals(120, zoomRamp(1.0, 5.0, 60_000).size)
    }
}
