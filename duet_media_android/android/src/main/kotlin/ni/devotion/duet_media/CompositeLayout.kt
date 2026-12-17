package ni.devotion.duet_media

/**
 * Where one camera goes in a composite frame, as [GlComposer] draws it: four
 * corners of the canvas and the part of the camera picture shown there.
 * Corners come in the order bottom left, bottom right, top left, top right.
 */
internal class CompositeTile(val positions: FloatArray, val texCoords: FloatArray)

/**
 * Places two cameras in one video the way the viewer sees it.
 *
 * The canvas is the [canvas] size in the orientation of the sensor, and a
 * player turns it by [canvasRotation] degrees clockwise. Camera pictures arrive
 * upright for a phone that is held in its natural orientation, so a phone that
 * is held otherwise needs [displayRotation] too. No picture is stretched: a
 * camera that does not have the shape of its tile loses its edges.
 */
internal class CompositeLayout(
    canvas: PixelSize,
    private val canvasRotation: Int,
    private val displayRotation: Int,
) {
    private val view = canvas.turned(canvasRotation)

    /** Fills the video with the camera of [picture] size. */
    fun full(picture: PixelSize): CompositeTile =
        tile(Box(left = -1f, bottom = -1f, right = 1f, top = 1f), picture)

    /**
     * Fills the first or second half: left and right in a wide video, top and
     * bottom in a tall one, because a half is then almost square.
     */
    fun half(picture: PixelSize, isFirst: Boolean): CompositeTile {
        val box = when {
            view.width >= view.height && isFirst -> Box(-1f, -1f, 0f, 1f)
            view.width >= view.height -> Box(0f, -1f, 1f, 1f)
            isFirst -> Box(-1f, 0f, 1f, 1f)
            else -> Box(-1f, -1f, 1f, 0f)
        }
        return tile(box, picture)
    }

    /** A small picture in [corner], as wide as [fraction] of the video. */
    fun inset(picture: PixelSize, corner: String, fraction: Float): CompositeTile {
        val shown = picture.turned(displayRotation)
        val width = 2 * fraction
        val aspect = view.width.toFloat() / view.height
        val height = width * aspect * shown.height / shown.width
        val marginX = MARGIN
        val marginY = MARGIN * aspect
        val left = if (corner.endsWith("Left")) -1 + marginX else 1 - marginX - width
        val bottom = if (corner.startsWith("top")) 1 - marginY - height else -1 + marginY
        return tile(Box(left, bottom, left + width, bottom + height), picture)
    }

    private fun tile(box: Box, picture: PixelSize): CompositeTile {
        val shown = picture.turned(displayRotation)
        val boxAspect = (box.right - box.left) * view.width / ((box.top - box.bottom) * view.height)
        val aspect = shown.width.toFloat() / shown.height
        val x = minOf(1f, boxAspect / aspect)
        val y = minOf(1f, aspect / boxAspect)
        val visible = Box(-x, -y, x, y).corners()
        return CompositeTile(
            positions = box.corners().flatMap { it.turned(canvasRotation) }.toFloatArray(),
            texCoords = visible.flatMap { it.turned(-displayRotation) }
                .map { (it + 1) / 2 }.toFloatArray(),
        )
    }

    private class Box(val left: Float, val bottom: Float, val right: Float, val top: Float) {
        fun corners() = listOf(left to bottom, right to bottom, left to top, right to top)
    }

    private companion object {
        /** Distance of an inset to the edge, where the video is 2 wide. */
        const val MARGIN = 0.04f
    }
}

/** This size after a turn by [degrees]. */
internal fun PixelSize.turned(degrees: Int): PixelSize =
    if (degrees % 180 == 0) this else PixelSize(height, width)

/** This point after a turn around the center by [degrees] against the clock. */
private fun Pair<Float, Float>.turned(degrees: Int): List<Float> = when (Math.floorMod(degrees, 360)) {
    90 -> listOf(-second, first)
    180 -> listOf(-first, -second)
    270 -> listOf(second, -first)
    else -> listOf(first, second)
}
