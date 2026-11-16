package ni.devotion.duet_media

import java.nio.ByteBuffer

/**
 * Nearest-pixel resampling of a YUV_420_888 rectangle straight from the
 * camera's plane buffers, without copying the full planes first.
 *
 * Each needed source row is bulk-copied once into a scratch row and
 * sampled from there: reading a direct buffer byte by byte costs about ten
 * times as much on ART. Rows the output skips are never read.
 *
 * One instance per thread: the column and row tables and the scratch rows
 * are cached for the last geometry. Works for planar (pixel stride 1) and
 * semi-planar (pixel stride 2) chroma. The plane buffers are read through
 * duplicates, so their positions are left untouched.
 */
class YuvSampler {
    private var key: List<Int> = emptyList()
    private var lumaCols = IntArray(0)
    private var chromaCols = IntArray(0)
    private var lumaRows = IntArray(0)
    private var chromaRows = IntArray(0)
    private var lumaRow = ByteArray(0)
    private var uRow = ByteArray(0)
    private var vRow = ByteArray(0)

    /**
     * Writes [crop] scaled to [outWidth] x [outHeight] into [nv21] as NV21
     * (luma, then V/U interleaved). [nv21] must hold `w * h * 3 / 2` bytes.
     */
    fun toNv21(
        planes: YuvPlanes,
        crop: PixelRect,
        outWidth: Int,
        outHeight: Int,
        nv21: ByteArray,
    ) {
        prepare(planes, crop, outWidth, outHeight)
        var dst = writeLuma(planes.y.duplicate(), outWidth, outHeight, nv21)
        val u = planes.u.duplicate()
        val v = planes.v.duplicate()
        for (row in 0 until outHeight / 2) {
            loadRow(u, chromaRows[row], uRow)
            loadRow(v, chromaRows[row], vRow)
            for (col in 0 until outWidth / 2) {
                val src = chromaCols[col]
                nv21[dst++] = vRow[src]
                nv21[dst++] = uRow[src]
            }
        }
    }

    /**
     * Writes [crop] scaled to [outWidth] x [outHeight] as I420 planes:
     * [y] with row stride [outWidth], [u] and [v] with row stride
     * `outWidth / 2` and pixel stride 1.
     */
    fun toI420(
        planes: YuvPlanes,
        crop: PixelRect,
        outWidth: Int,
        outHeight: Int,
        y: ByteArray,
        u: ByteArray,
        v: ByteArray,
    ) {
        prepare(planes, crop, outWidth, outHeight)
        writeLuma(planes.y.duplicate(), outWidth, outHeight, y)
        val uBuffer = planes.u.duplicate()
        val vBuffer = planes.v.duplicate()
        var dst = 0
        for (row in 0 until outHeight / 2) {
            loadRow(uBuffer, chromaRows[row], uRow)
            loadRow(vBuffer, chromaRows[row], vRow)
            for (col in 0 until outWidth / 2) {
                val src = chromaCols[col]
                u[dst] = uRow[src]
                v[dst] = vRow[src]
                dst++
            }
        }
    }

    private fun writeLuma(buffer: ByteBuffer, outWidth: Int, outHeight: Int, out: ByteArray): Int {
        var dst = 0
        for (row in 0 until outHeight) {
            loadRow(buffer, lumaRows[row], lumaRow)
            for (col in 0 until outWidth) {
                out[dst++] = lumaRow[lumaCols[col]]
            }
        }
        return dst
    }

    /**
     * Copies the span of one source row that the column table reads,
     * starting at [start], into [row]. The last row of a plane can be
     * shorter than its stride, so the copy stops at the buffer's limit.
     */
    private fun loadRow(buffer: ByteBuffer, start: Int, row: ByteArray) {
        val length = minOf(row.size, buffer.limit() - start)
        buffer.position(start)
        buffer.get(row, 0, length)
    }

    private fun prepare(planes: YuvPlanes, crop: PixelRect, outWidth: Int, outHeight: Int) {
        val next = listOf(
            crop.x, crop.y, crop.width, crop.height, outWidth, outHeight,
            planes.yRowStride, planes.uvRowStride, planes.uvPixelStride,
        )
        if (next == key) return
        key = next
        val lumaFirst = crop.x
        val chromaFirst = (crop.x / 2) * planes.uvPixelStride
        lumaCols = IntArray(outWidth) { crop.x + (it * crop.width) / outWidth - lumaFirst }
        lumaRows = IntArray(outHeight) {
            (crop.y + (it * crop.height) / outHeight) * planes.yRowStride + lumaFirst
        }
        chromaCols = IntArray(outWidth / 2) {
            ((crop.x + (2 * it * crop.width) / outWidth) / 2) * planes.uvPixelStride - chromaFirst
        }
        chromaRows = IntArray(outHeight / 2) {
            ((crop.y + (2 * it * crop.height) / outHeight) / 2) * planes.uvRowStride + chromaFirst
        }
        lumaRow = ByteArray(lumaCols.last() + 1)
        uRow = ByteArray(chromaCols.last() + 1)
        vRow = ByteArray(chromaCols.last() + 1)
    }
}

/** The three planes of one YUV_420_888 image and their layout. */
class YuvPlanes(
    val y: ByteBuffer,
    val u: ByteBuffer,
    val v: ByteBuffer,
    val yRowStride: Int,
    val uvRowStride: Int,
    val uvPixelStride: Int,
) {
    companion object {
        /** Wraps the planes of [image]; valid only while [image] is open. */
        fun of(image: android.media.Image): YuvPlanes {
            val planes = image.planes
            return YuvPlanes(
                planes[0].buffer, planes[1].buffer, planes[2].buffer,
                planes[0].rowStride, planes[1].rowStride, planes[1].pixelStride,
            )
        }
    }
}
