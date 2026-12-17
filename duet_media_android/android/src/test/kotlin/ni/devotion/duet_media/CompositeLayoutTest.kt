package ni.devotion.duet_media

import kotlin.test.Test
import kotlin.test.assertEquals

internal class CompositeLayoutTest {
    private val canvas = PixelSize(1920, 1080)
    private val picture = PixelSize(1080, 1920)
    private val whole = listOf(0f, 0f, 1f, 0f, 0f, 1f, 1f, 1f)

    private val upright = CompositeLayout(canvas, canvasRotation = 90, displayRotation = 0)
    private val sideways = CompositeLayout(canvas, canvasRotation = 0, displayRotation = 90)

    @Test
    fun `a phone held upright shows the whole picture turned against the player`() {
        val tile = upright.full(picture)
        assertEquals(whole, tile.texCoords.toList())
        assertEquals(listOf(1f, -1f, 1f, 1f, -1f, -1f, -1f, 1f), tile.positions.toList())
    }

    @Test
    fun `a phone held sideways turns the picture and not the canvas`() {
        val tile = sideways.full(picture)
        assertEquals(listOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f), tile.positions.toList())
        assertEquals(listOf(0f, 1f, 0f, 0f, 1f, 1f, 1f, 0f), tile.texCoords.toList())
    }

    @Test
    fun `halves lose their edges and are not stretched`() {
        val tile = upright.half(picture, isFirst = true)
        assertEquals(0.5f, tile.height(tile.texCoords))
        assertEquals(1f, tile.width(tile.texCoords))
        assertEquals(1f, tile.width(tile.positions))
        assertEquals(-1f, tile.positions.filterIndexed { i, _ -> i % 2 == 0 }.min())
    }

    @Test
    fun `an inset keeps the shape of its camera and the corner the viewer sees`() {
        val tile = upright.inset(picture, corner = "bottomRight", fraction = 0.3f)
        assertEquals(whole, tile.texCoords.toList())
        assertEquals(0.6f, tile.height(tile.positions), 1e-5f)
        assertEquals(0.6f, tile.width(tile.positions), 1e-5f)
        val onCanvas = tile.positions.toList().chunked(2)
        assertEquals(true, onCanvas.all { (x, y) -> x > 0 && y > 0 })
    }

    @Test
    fun `an inset of another shape keeps it`() {
        val tile = upright.inset(PixelSize(1200, 1600), corner = "topLeft", fraction = 0.5f)
        assertEquals(whole, tile.texCoords.toList())
        val heightInVideo = tile.width(tile.positions) * canvas.width
        val widthInVideo = tile.height(tile.positions) * canvas.height
        assertEquals(1600f / 1200f, heightInVideo / widthInVideo, 1e-4f)
    }

    private fun CompositeTile.width(values: FloatArray) = values.spread(0)

    private fun CompositeTile.height(values: FloatArray) = values.spread(1)

    private fun FloatArray.spread(offset: Int): Float {
        val axis = filterIndexed { index, _ -> index % 2 == offset }
        return axis.max() - axis.min()
    }
}
