package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertSame

class CodedResultTest {
    @Test
    fun anExceptionGetsTheCodeAndKeepsItsMessage() {
        val error = Result.failure<Unit>(IllegalStateException("too late"))
            .coded("photo").exceptionOrNull() as FlutterError
        assertEquals("photo", error.code)
        assertEquals("too late", error.message)
    }

    @Test
    fun anErrorWithACodeAndASuccessStay() {
        val error = FlutterError("no_camera", "gone")
        assertSame(error, Result.failure<Unit>(error).coded("photo").exceptionOrNull())
        assertEquals(1, Result.success(1).coded("photo").getOrNull())
    }
}
