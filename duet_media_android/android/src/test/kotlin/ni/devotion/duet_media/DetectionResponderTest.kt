package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import org.mockito.Mockito.mock
import org.mockito.Mockito.times
import org.mockito.Mockito.verify

internal class DetectionResponderTest {
    private var now = 0L
    private var canRecord = true
    private var recordings = 0
    private var armedMs: Long? = null
    private val photos = mutableListOf<String?>()
    private val feed = mock(FrameFeed::class.java)
    private val autoStop = RecordingAutoStop({ now }, { armedMs = it }, { armedMs = null })
    private val responder = DetectionResponder(
        autoStop = autoStop,
        now = { now },
        canRecord = { canRecord },
        record = { recordings++ },
    )

    private fun configure(
        actions: ApiDetectionActionConfig?,
        perClass: Map<Long, ApiDetectionActionConfig> = emptyMap(),
        photoIntervalMs: Long = 0,
    ) = responder.configure(
        ApiFrameAnalysisConfig(
            actions = actions,
            classActions = perClass.map { (id, value) -> ApiClassActionOverride(id, value) },
        ),
        photoIntervalMs,
    )

    private fun detect(classId: Long = 0, atMs: Long = now) {
        now = atMs
        responder.onDetection(classId, feed) { photos += it.folder }
    }

    @Test
    fun `photos keep their interval`() {
        configure(ApiDetectionActionConfig(takePhoto = true, photoIntervalMs = 100))
        listOf(0L, 50L, 100L, 199L, 200L).forEach { detect(atMs = it) }
        assertEquals(3, photos.size)
    }

    @Test
    fun `actions without an interval use the one of the session`() {
        configure(ApiDetectionActionConfig(takePhoto = true), photoIntervalMs = 100)
        listOf(0L, 50L, 100L).forEach { detect(atMs = it) }
        assertEquals(2, photos.size)
    }

    @Test
    fun `a class with its own actions does not use the default ones`() {
        configure(
            actions = ApiDetectionActionConfig(takePhoto = true, photoOutputDirectory = "all"),
            perClass = mapOf(
                5L to ApiDetectionActionConfig(takePhoto = true, photoOutputDirectory = "five"),
                6L to ApiDetectionActionConfig(startStreaming = true),
            ),
        )
        detect(classId = 5)
        detect(classId = 6)
        detect(classId = 7)
        assertEquals(listOf<String?>("five", "all"), photos)
        verify(feed, times(1)).streamForDetection(null)
    }

    @Test
    fun `every detection extends the recording it started`() {
        configure(
            ApiDetectionActionConfig(startRecording = true, recordingDurationMs = 1000),
        )
        detect(atMs = 0)
        assertEquals(1000L, armedMs)
        assertTrue(responder.ownsRecording)
        canRecord = false
        detect(atMs = 600)
        assertEquals(1, recordings)
        assertEquals(1000L, armedMs)
    }

    @Test
    fun `a recording of the user is left alone`() {
        configure(
            ApiDetectionActionConfig(startRecording = true, recordingDurationMs = 1000),
        )
        canRecord = false
        detect()
        assertEquals(0, recordings)
        assertEquals(null, armedMs)
        assertFalse(responder.ownsRecording)
    }

    @Test
    fun `nothing happens once it is cleared`() {
        configure(ApiDetectionActionConfig(takePhoto = true, startStreaming = true))
        responder.clear()
        detect()
        assertTrue(photos.isEmpty())
    }
}
