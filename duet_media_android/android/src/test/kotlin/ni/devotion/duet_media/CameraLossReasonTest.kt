package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class CameraLossReasonTest {
    @Test
    fun stateCallbackErrorsMapToTypedReasons() {
        assertEquals("inUse", CameraLossReason.fromStateError(1))
        assertEquals("maxCamerasInUse", CameraLossReason.fromStateError(2))
        assertEquals("disabled", CameraLossReason.fromStateError(3))
        assertEquals("deviceError", CameraLossReason.fromStateError(4))
        assertEquals("serviceError", CameraLossReason.fromStateError(5))
        assertEquals("unknown", CameraLossReason.fromStateError(99))
    }

    @Test
    fun accessExceptionReasonsMapToTypedReasons() {
        assertEquals("disabled", CameraLossReason.fromAccessReason(1))
        assertEquals("disconnected", CameraLossReason.fromAccessReason(2))
        assertEquals("deviceError", CameraLossReason.fromAccessReason(3))
        assertEquals("inUse", CameraLossReason.fromAccessReason(4))
        assertEquals("maxCamerasInUse", CameraLossReason.fromAccessReason(5))
        assertEquals("unknown", CameraLossReason.fromAccessReason(1000))
    }

    @Test
    fun openFailuresOtherThanRefusalsAreNotTyped() {
        assertEquals(
            "permissionDenied",
            CameraLossReason.fromOpenFailure(SecurityException("no camera permission")),
        )
        assertNull(CameraLossReason.fromOpenFailure(IllegalArgumentException("bad id")))
    }

    @Test
    fun errorCodesStayTheEstablishedOnes() {
        assertEquals("camera_disconnected", CameraLossReason.errorCode("disconnected"))
        assertEquals("camera_error", CameraLossReason.errorCode("inUse"))
        assertEquals("camera_error", CameraLossReason.errorCode("disabled"))
        assertEquals("camera_error", CameraLossReason.errorCode("deviceError"))
    }

    @Test
    fun onlyAnotherClientHoldingTheCameraIsContention() {
        assertTrue(CameraLossReason.isContention("disconnected"))
        assertTrue(CameraLossReason.isContention("inUse"))
        assertTrue(CameraLossReason.isContention("maxCamerasInUse"))
        assertFalse(CameraLossReason.isContention("disabled"))
        assertFalse(CameraLossReason.isContention("deviceError"))
        assertFalse(CameraLossReason.isContention(null))
    }

    @Test
    fun policyRefusalIsDescribedForTheUser() {
        assertTrue(CameraLossReason.describe("disabled").startsWith("disabled by policy"))
        assertEquals("unknown error", CameraLossReason.describe("something new"))
    }
}
