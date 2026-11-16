package ni.devotion.duet_media

import java.nio.ByteBuffer
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals

class YuvSamplerTest {
    private val width = 8
    private val height = 4
    private val yStride = 10

    private fun planes(pixelStride: Int): YuvPlanes {
        val y = ByteArray(yStride * height) { it.toByte() }
        val uvStride = 4 * pixelStride + 2
        val u = ByteArray(uvStride * 2) { (100 + it).toByte() }
        val v = ByteArray(uvStride * 2) { (50 + it).toByte() }
        return YuvPlanes(
            ByteBuffer.wrap(y), ByteBuffer.wrap(u), ByteBuffer.wrap(v),
            yStride, uvStride, pixelStride,
        )
    }

    private fun legacyNv21(p: YuvPlanes, factor: Int, outW: Int, outH: Int): ByteArray {
        val out = ByteArray(outW * outH * 3 / 2)
        var dst = 0
        for (row in 0 until outH) {
            for (col in 0 until outW) out[dst++] = p.y.get(row * factor * p.yRowStride + col * factor)
        }
        for (row in 0 until outH / 2) {
            for (col in 0 until outW / 2) {
                val src = row * factor * p.uvRowStride + col * factor * p.uvPixelStride
                out[dst++] = p.v.get(src)
                out[dst++] = p.u.get(src)
            }
        }
        return out
    }

    @Test
    fun legacyPlanMatchesTheOriginalSubsampleForBothChromaLayouts() {
        for (pixelStride in listOf(1, 2)) {
            val p = planes(pixelStride)
            for (factor in listOf(1, 2)) {
                val plan = LiveFrameGeometry.legacyPlan(PixelSize(width, height), width / factor)
                val out = ByteArray(plan.output.width * plan.output.height * 3 / 2)
                YuvSampler().toNv21(p, plan.crop, plan.output.width, plan.output.height, out)
                assertContentEquals(legacyNv21(p, factor, plan.output.width, plan.output.height), out)
            }
        }
    }

    private fun bigPlanes(pixelStride: Int): YuvPlanes {
        val w = 64
        val h = 48
        val yStride = 70
        val uvStride = (w / 2) * pixelStride + 6
        val y = ByteArray(yStride * (h - 1) + w) { (it * 7).toByte() }
        val chromaSize = uvStride * (h / 2 - 1) + (w / 2 - 1) * pixelStride + 1
        val u = ByteArray(chromaSize) { (it * 3 + 1).toByte() }
        val v = ByteArray(chromaSize) { (it * 5 + 2).toByte() }
        return YuvPlanes(ByteBuffer.wrap(y), ByteBuffer.wrap(u), ByteBuffer.wrap(v), yStride, uvStride, pixelStride)
    }

    private fun referenceNv21(p: YuvPlanes, crop: PixelRect, outW: Int, outH: Int): ByteArray {
        val out = ByteArray(outW * outH * 3 / 2)
        var dst = 0
        for (row in 0 until outH) {
            val sy = crop.y + row * crop.height / outH
            for (col in 0 until outW) {
                out[dst++] = p.y.get(sy * p.yRowStride + crop.x + col * crop.width / outW)
            }
        }
        for (row in 0 until outH / 2) {
            val cy = (crop.y + 2 * row * crop.height / outH) / 2
            for (col in 0 until outW / 2) {
                val cx = (crop.x + 2 * col * crop.width / outW) / 2
                val src = cy * p.uvRowStride + cx * p.uvPixelStride
                out[dst++] = p.v.get(src)
                out[dst++] = p.u.get(src)
            }
        }
        return out
    }

    @Test
    fun cropAndScaleMatchTheReferenceForBothChromaLayouts() {
        val cases = listOf(
            PixelRect(0, 0, 64, 48) to PixelSize(32, 24),
            PixelRect(0, 6, 64, 36) to PixelSize(40, 22),
            PixelRect(8, 0, 48, 48) to PixelSize(30, 30),
            PixelRect(2, 4, 60, 40) to PixelSize(60, 40),
            PixelRect(0, 0, 64, 48) to PixelSize(64, 48),
        )
        for (pixelStride in listOf(1, 2)) {
            val p = bigPlanes(pixelStride)
            val sampler = YuvSampler()
            for ((crop, out) in cases) {
                val nv21 = ByteArray(out.width * out.height * 3 / 2)
                sampler.toNv21(p, crop, out.width, out.height, nv21)
                assertContentEquals(referenceNv21(p, crop, out.width, out.height), nv21, "$crop -> $out")
                assertEquals(0, p.y.position())
            }
        }
    }

    @Test
    fun cropWithoutScaleCopiesTheRectangle() {
        val p = planes(2)
        val out = ByteArray(4 * 2 * 3 / 2)
        YuvSampler().toNv21(p, PixelRect(2, 2, 4, 2), 4, 2, out)
        val expectedLuma = byteArrayOf(22, 23, 24, 25, 32, 33, 34, 35)
        assertContentEquals(expectedLuma, out.copyOfRange(0, 8))
        val chromaRow = 1 * p.uvRowStride
        val expectedChroma = byteArrayOf(
            p.v.get(chromaRow + 1 * 2), p.u.get(chromaRow + 1 * 2),
            p.v.get(chromaRow + 2 * 2), p.u.get(chromaRow + 2 * 2),
        )
        assertContentEquals(expectedChroma, out.copyOfRange(8, 12))
    }

    @Test
    fun i420HalvesTheFrameIntoSeparatePlanes() {
        val p = planes(1)
        val y = ByteArray(8)
        val u = ByteArray(2)
        val v = ByteArray(2)
        YuvSampler().toI420(p, PixelRect(0, 0, 8, 4), 4, 2, y, u, v)
        assertContentEquals(byteArrayOf(0, 2, 4, 6, 20, 22, 24, 26), y)
        assertContentEquals(byteArrayOf(p.u.get(0), p.u.get(2)), u)
        assertContentEquals(byteArrayOf(p.v.get(0), p.v.get(2)), v)
    }
}
