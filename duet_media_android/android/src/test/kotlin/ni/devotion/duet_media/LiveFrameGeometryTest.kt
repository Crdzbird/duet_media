package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class LiveFrameGeometryTest {
    private val sensor43 = PixelSize(1280, 960)

    private fun request(
        longEdge: Int? = null,
        width: Int? = null,
        height: Int? = null,
        ratio: Double? = null,
    ) = LiveFrameRequest(longEdge, width, height, ratio)

    @Test
    fun legacyPlanKeepsTheOriginalIntegerSubsample() {
        val plan = LiveFrameGeometry.legacyPlan(PixelSize(320, 240), 640)
        assertEquals(PixelSize(320, 240), plan.output)
        assertEquals(PixelRect(0, 0, 320, 240), plan.crop)
        val half = LiveFrameGeometry.legacyPlan(PixelSize(320, 240), 160)
        assertEquals(PixelSize(160, 120), half.output)
        assertEquals(PixelRect(0, 0, 320, 240), half.crop)
        assertEquals(PixelSize(106, 80), LiveFrameGeometry.legacyPlan(PixelSize(320, 240), 120).output)
    }

    @Test
    fun boundsAtTheSensorRatioScaleTheWholeFrame() {
        val plan = LiveFrameGeometry.plan(sensor43, request(width = 640, height = 480))
        assertEquals(PixelRect(0, 0, 1280, 960), plan.crop)
        assertEquals(PixelSize(640, 480), plan.output)
    }

    @Test
    fun sixteenByNineCropsTheMiddleRows() {
        val plan = LiveFrameGeometry.plan(sensor43, request(longEdge = 1280, ratio = 16.0 / 9.0))
        assertEquals(PixelRect(0, 120, 1280, 720), plan.crop)
        assertEquals(PixelSize(1280, 720), plan.output)
    }

    @Test
    fun squareCropsTheMiddleColumns() {
        val plan = LiveFrameGeometry.plan(sensor43, request(longEdge = 720, ratio = 1.0))
        assertEquals(PixelRect(160, 0, 960, 960), plan.crop)
        assertEquals(PixelSize(720, 720), plan.output)
    }

    @Test
    fun boxBoundKeepsTheRatioSoOneSideComesOutShorter() {
        val plan = LiveFrameGeometry.plan(sensor43, request(width = 1280, height = 720))
        assertEquals(PixelSize(960, 720), plan.output)
    }

    @Test
    fun neverScalesUp() {
        val plan = LiveFrameGeometry.plan(PixelSize(640, 480), request(width = 1920, height = 1080))
        assertEquals(PixelSize(640, 480), plan.output)
    }

    @Test
    fun outputIsAlwaysEven() {
        val plan = LiveFrameGeometry.plan(sensor43, request(longEdge = 333, ratio = 1.37))
        assertEquals(0, plan.output.width % 2)
        assertEquals(0, plan.output.height % 2)
        assertEquals(0, plan.crop.x % 2)
        assertEquals(0, plan.crop.y % 2)
    }

    @Test
    fun choosesTheSmallestSensorRatioOutputThatCoversTheRequest() {
        val candidates = listOf(
            PixelSize(1920, 1080), PixelSize(1440, 1080), PixelSize(1280, 960),
            PixelSize(1280, 720), PixelSize(960, 720), PixelSize(640, 480), PixelSize(320, 240),
        )
        val fits: (PixelSize) -> Boolean = { it.longEdge <= 1920 && minOf(it.width, it.height) <= 1080 }
        fun pick(r: LiveFrameRequest) = LiveFrameGeometry.chooseSource(candidates, 4.0 / 3.0, r, fits)
        assertEquals(PixelSize(320, 240), pick(request(width = 320, height = 240)))
        assertEquals(PixelSize(640, 480), pick(request(width = 640, height = 480)))
        assertEquals(PixelSize(960, 720), pick(request(width = 1280, height = 720)))
        assertEquals(PixelSize(1280, 960), pick(request(longEdge = 1280, ratio = 16.0 / 9.0)))
        assertEquals(PixelSize(960, 720), pick(request(longEdge = 720, ratio = 1.0)))
        assertEquals(PixelSize(1440, 1080), pick(request(longEdge = 4000)))
    }

    @Test
    fun takesAnotherRatioWhenItDeliversABiggerFrame() {
        val emulatorLike = listOf(
            PixelSize(1280, 720), PixelSize(1024, 768), PixelSize(640, 480), PixelSize(320, 240),
        )
        val fits: (PixelSize) -> Boolean = { it.longEdge <= 1280 }
        fun pick(r: LiveFrameRequest) = LiveFrameGeometry.chooseSource(emulatorLike, 4.0 / 3.0, r, fits)
        assertEquals(PixelSize(1280, 720), pick(request(longEdge = 1280, ratio = 16.0 / 9.0)))
        assertEquals(PixelSize(1024, 768), pick(request(longEdge = 720, ratio = 1.0)))
        assertEquals(PixelSize(1024, 768), pick(request(width = 1280, height = 720)))
    }

    @Test
    fun fallsBackToAnyRatioThenToTheLegacySize() {
        val wideOnly = listOf(PixelSize(1280, 720), PixelSize(640, 360))
        val any: (PixelSize) -> Boolean = { true }
        assertEquals(
            PixelSize(1280, 720),
            LiveFrameGeometry.chooseSource(wideOnly, 4.0 / 3.0, request(longEdge = 1280), any),
        )
        assertEquals(
            LiveFrameGeometry.LEGACY_SOURCE,
            LiveFrameGeometry.chooseSource(emptyList(), 4.0 / 3.0, request(longEdge = 1280), any),
        )
    }

    @Test
    fun analysisKeepsItsSmallSize() {
        assertEquals(PixelSize(320, 240), LiveFrameGeometry.analysisSize(PixelSize(1280, 960)))
        assertEquals(PixelSize(320, 240), LiveFrameGeometry.analysisSize(PixelSize(320, 240)))
        assertEquals(PixelSize(320, 180), LiveFrameGeometry.analysisSize(PixelSize(1280, 720)))
    }

    @Test
    fun requestDropsValuesThatCannotDescribeAFrame() {
        val decoded = LiveFrameRequest.from(
            ApiLiveFrameConfig(longEdge = 1, maxWidth = 0, maxHeight = 480, aspectRatio = Double.NaN),
        )
        assertNull(decoded.longEdge)
        assertNull(decoded.maxWidth)
        assertNull(decoded.aspectRatio)
        assertEquals(480, decoded.maxHeight)
    }
}
