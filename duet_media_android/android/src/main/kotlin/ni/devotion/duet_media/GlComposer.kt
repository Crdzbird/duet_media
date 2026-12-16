package ni.devotion.duet_media

import android.graphics.SurfaceTexture
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.os.Handler
import android.os.HandlerThread
import android.view.Surface
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicBoolean

/**
 * OpenGL compositor for dual-camera recording (roadmap F3.1, Android
 * stage): renders two camera streams into ONE encoder input surface with
 * a picture-in-picture or side-by-side layout.
 *
 * Both cameras render into `GL_TEXTURE_EXTERNAL_OES` textures via
 * [SurfaceTexture]s created on the composer's own GL thread; the encoder
 * surface (a [MediaCodecRecorder] input surface) is the EGL window
 * surface. The MAIN camera's frames drive the render clock: each main
 * frame latches the latest inset frame, draws both quads, stamps the
 * frame's own timestamp via `eglPresentationTimeANDROID`, and swaps.
 * The inset camera never blocks the clock — its SurfaceTexture runs in
 * the default async mode, so a slow/paused inset simply repeats its last
 * frame.
 *
 * Sensor-orientation compensation: each quad's texture coordinates are
 * rotated by the camera's relative rotation (front and back sensors
 * typically differ by 180°), so both streams compose upright relative to
 * each other; the muxer's orientation hint (set by the recorder) handles
 * display rotation exactly like a normal recording.
 *
 * Threading: the constructor blocks briefly (EGL init on the GL thread,
 * single-digit ms) so [primarySurface]/[secondarySurface] are ready for
 * the capture-session build that follows. [release] is idempotent and
 * joins the GL thread.
 */
internal class GlComposer(
    private val encoderSurface: Surface,
    private val canvasWidth: Int,
    private val canvasHeight: Int,
    mainCameraWidth: Int,
    mainCameraHeight: Int,
    insetCameraWidth: Int,
    insetCameraHeight: Int,
    /** 'pictureInPicture' or 'sideBySide'. */
    private val layout: String,
    /** 'topLeft'/'topRight'/'bottomLeft'/'bottomRight'. */
    private val pipPosition: String,
    /** Inset width as a fraction of the canvas width (0.15-0.5). */
    private val pipFraction: Float,
    /** Extra texcoord rotation of the INSET quad relative to the main. */
    private val insetRelativeRotationDegrees: Int,
) {

    private val thread = HandlerThread("GlComposer").apply { start() }
    private val handler = Handler(thread.looper)

    private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
    private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE

    private var program = 0
    private var positionHandle = 0
    private var texCoordHandle = 0
    private var texMatrixHandle = 0

    private var mainTexId = 0
    private var insetTexId = 0
    private lateinit var mainTexture: SurfaceTexture
    private lateinit var insetTexture: SurfaceTexture

    /** Surface for the MAIN camera's recording target. */
    lateinit var primarySurface: Surface
        private set

    /** Surface for the INSET (or right-half) camera's recording target. */
    lateinit var secondarySurface: Surface
        private set

    private val insetFrameAvailable = AtomicBoolean(false)
    private val released = AtomicBoolean(false)
    private var insetEverLatched = false
    private var framesRendered = 0L

    init {
        val ready = CountDownLatch(1)
        var initError: Exception? = null
        handler.post {
            try {
                initGl()
                mainTexture = SurfaceTexture(mainTexId).apply {
                    setDefaultBufferSize(mainCameraWidth, mainCameraHeight)
                    // Main frames drive the clock; render on the GL thread.
                    setOnFrameAvailableListener({ renderFrame() }, handler)
                }
                insetTexture = SurfaceTexture(insetTexId).apply {
                    setDefaultBufferSize(insetCameraWidth, insetCameraHeight)
                    // The inset only flags availability; it is latched on
                    // the next main frame (updateTexImage must run on the
                    // GL thread, and the main clock is the render driver).
                    setOnFrameAvailableListener(
                        { insetFrameAvailable.set(true) }, handler,
                    )
                }
                primarySurface = Surface(mainTexture)
                secondarySurface = Surface(insetTexture)
            } catch (e: Exception) {
                initError = e
            } finally {
                ready.countDown()
            }
        }
        ready.await()
        initError?.let {
            thread.quitSafely()
            throw it
        }
    }

    /** GL thread only. */
    private fun initGl() {
        eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        check(eglDisplay != EGL14.EGL_NO_DISPLAY) { "no EGL display" }
        val version = IntArray(2)
        check(EGL14.eglInitialize(eglDisplay, version, 0, version, 1)) {
            "eglInitialize failed"
        }
        // RGB888 window config with the Android-recordable bit, so the
        // encoder consumes swapped buffers directly.
        val attribs = intArrayOf(
            EGL14.EGL_RED_SIZE, 8,
            EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL_RECORDABLE_ANDROID, 1,
            EGL14.EGL_NONE,
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val numConfigs = IntArray(1)
        check(
            EGL14.eglChooseConfig(
                eglDisplay, attribs, 0, configs, 0, 1, numConfigs, 0,
            ) && numConfigs[0] > 0,
        ) { "no recordable EGL config" }
        val config = configs[0]!!

        eglContext = EGL14.eglCreateContext(
            eglDisplay, config, EGL14.EGL_NO_CONTEXT,
            intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE),
            0,
        )
        check(eglContext != EGL14.EGL_NO_CONTEXT) { "eglCreateContext failed" }

        eglSurface = EGL14.eglCreateWindowSurface(
            eglDisplay, config, encoderSurface,
            intArrayOf(EGL14.EGL_NONE), 0,
        )
        check(eglSurface != EGL14.EGL_NO_SURFACE) {
            "eglCreateWindowSurface failed"
        }
        check(
            EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext),
        ) { "eglMakeCurrent failed" }

        program = buildProgram()
        positionHandle = GLES20.glGetAttribLocation(program, "aPosition")
        texCoordHandle = GLES20.glGetAttribLocation(program, "aTexCoord")
        texMatrixHandle = GLES20.glGetUniformLocation(program, "uTexMatrix")

        val ids = IntArray(2)
        GLES20.glGenTextures(2, ids, 0)
        mainTexId = ids[0]
        insetTexId = ids[1]
        for (id in ids) {
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, id)
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR,
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR,
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE,
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE,
            )
        }
    }

    /** GL thread only; one main-camera frame -> one composited frame. */
    private fun renderFrame() {
        if (released.get()) return
        // Diagnostic: proves camera frames reach the composer and swaps
        // reach the encoder (first frame + every 100th).
        if (framesRendered == 0L || framesRendered % 100 == 0L) {
            android.util.Log.i(
                "DuetMedia", "GlComposer frame $framesRendered",
            )
        }
        framesRendered++
        mainTexture.updateTexImage()
        if (insetFrameAvailable.getAndSet(false)) {
            insetTexture.updateTexImage()
            insetEverLatched = true
        }

        GLES20.glViewport(0, 0, canvasWidth, canvasHeight)
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
        GLES20.glUseProgram(program)

        val texMatrix = FloatArray(16)
        if (layout == "sideBySide") {
            mainTexture.getTransformMatrix(texMatrix)
            drawQuad(mainTexId, texMatrix, -1f, 1f, -1f, 1f, 0)
            if (insetEverLatched) {
                insetTexture.getTransformMatrix(texMatrix)
                drawQuad(
                    insetTexId, texMatrix, 0f, 1f, -1f, 1f,
                    insetRelativeRotationDegrees,
                )
            }
            // Redraw the main camera on the left half OVER its full-canvas
            // pass, so the split has no seam artifacts when the inset has
            // not latched a frame yet.
            mainTexture.getTransformMatrix(texMatrix)
            drawQuad(mainTexId, texMatrix, -1f, 0f, -1f, 1f, 0)
        } else {
            mainTexture.getTransformMatrix(texMatrix)
            drawQuad(mainTexId, texMatrix, -1f, 1f, -1f, 1f, 0)
            if (insetEverLatched) {
                val margin = 0.04f
                val w = pipFraction * 2f // NDC width of the inset
                val h = pipFraction * 2f // canvas + camera share aspect
                val (left, bottom) = when (pipPosition) {
                    "topLeft" -> -1f + margin to 1f - margin - h
                    "topRight" -> 1f - margin - w to 1f - margin - h
                    "bottomLeft" -> -1f + margin to -1f + margin
                    else -> 1f - margin - w to -1f + margin // bottomRight
                }
                insetTexture.getTransformMatrix(texMatrix)
                drawQuad(
                    insetTexId, texMatrix, left, left + w, bottom, bottom + h,
                    insetRelativeRotationDegrees,
                )
            }
        }

        EGLExt.eglPresentationTimeANDROID(
            eglDisplay, eglSurface, mainTexture.timestamp,
        )
        EGL14.eglSwapBuffers(eglDisplay, eglSurface)
    }

    /** Reused for every quad, so drawing a frame allocates no direct memory. */
    private val positions = quadBuffer()
    private val texCoords = quadBuffer()

    /**
     * Draws one external-texture quad into the NDC rect
     * [left, right] x [bottom, top], with texture coordinates rotated by
     * [texRotationDegrees] (relative sensor-orientation compensation).
     */
    private fun drawQuad(
        texId: Int,
        texMatrix: FloatArray,
        left: Float,
        right: Float,
        bottom: Float,
        top: Float,
        texRotationDegrees: Int,
    ) {
        positions.refill(left, bottom, right, bottom, left, top, right, top)
        // Base texcoords rotated in 90° steps (bl, br, tl, tr order).
        when ((texRotationDegrees % 360 + 360) % 360) {
            90 -> texCoords.refill(1f, 0f, 1f, 1f, 0f, 0f, 0f, 1f)
            180 -> texCoords.refill(1f, 1f, 0f, 1f, 1f, 0f, 0f, 0f)
            270 -> texCoords.refill(0f, 1f, 0f, 0f, 1f, 1f, 1f, 0f)
            else -> texCoords.refill(0f, 0f, 1f, 0f, 0f, 1f, 1f, 1f)
        }

        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, texId)
        GLES20.glUniformMatrix4fv(texMatrixHandle, 1, false, texMatrix, 0)
        GLES20.glEnableVertexAttribArray(positionHandle)
        GLES20.glVertexAttribPointer(
            positionHandle, 2, GLES20.GL_FLOAT, false, 0, positions,
        )
        GLES20.glEnableVertexAttribArray(texCoordHandle)
        GLES20.glVertexAttribPointer(
            texCoordHandle, 2, GLES20.GL_FLOAT, false, 0, texCoords,
        )
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(positionHandle)
        GLES20.glDisableVertexAttribArray(texCoordHandle)
    }

    private fun buildProgram(): Int {
        val vertex = """
            attribute vec2 aPosition;
            attribute vec2 aTexCoord;
            uniform mat4 uTexMatrix;
            varying vec2 vTexCoord;
            void main() {
                gl_Position = vec4(aPosition, 0.0, 1.0);
                vTexCoord = (uTexMatrix * vec4(aTexCoord, 0.0, 1.0)).xy;
            }
        """
        val fragment = """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            uniform samplerExternalOES sTexture;
            varying vec2 vTexCoord;
            void main() {
                gl_FragColor = texture2D(sTexture, vTexCoord);
            }
        """
        val vs = compileShader(GLES20.GL_VERTEX_SHADER, vertex)
        val fs = compileShader(GLES20.GL_FRAGMENT_SHADER, fragment)
        val program = GLES20.glCreateProgram()
        GLES20.glAttachShader(program, vs)
        GLES20.glAttachShader(program, fs)
        GLES20.glLinkProgram(program)
        val linked = IntArray(1)
        GLES20.glGetProgramiv(program, GLES20.GL_LINK_STATUS, linked, 0)
        check(linked[0] != 0) {
            "program link failed: " + GLES20.glGetProgramInfoLog(program)
        }
        GLES20.glDeleteShader(vs)
        GLES20.glDeleteShader(fs)
        return program
    }

    private fun compileShader(type: Int, source: String): Int {
        val shader = GLES20.glCreateShader(type)
        GLES20.glShaderSource(shader, source)
        GLES20.glCompileShader(shader)
        val compiled = IntArray(1)
        GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, compiled, 0)
        check(compiled[0] != 0) {
            "shader compile failed: " + GLES20.glGetShaderInfoLog(shader)
        }
        return shader
    }

    private fun quadBuffer(): FloatBuffer =
        ByteBuffer.allocateDirect(QUAD_FLOATS * Float.SIZE_BYTES)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()

    private fun FloatBuffer.refill(vararg values: Float) {
        clear()
        put(values)
        flip()
    }

    /**
     * Stops rendering and tears the GL state down. Safe from any thread;
     * idempotent; joins the GL thread so the encoder surface is no longer
     * written when this returns.
     */
    fun release() {
        if (!released.compareAndSet(false, true)) return
        val done = CountDownLatch(1)
        handler.post {
            try {
                mainTexture.setOnFrameAvailableListener(null)
                insetTexture.setOnFrameAvailableListener(null)
                primarySurface.release()
                secondarySurface.release()
                mainTexture.release()
                insetTexture.release()
                if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
                    EGL14.eglMakeCurrent(
                        eglDisplay, EGL14.EGL_NO_SURFACE,
                        EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT,
                    )
                    if (eglSurface != EGL14.EGL_NO_SURFACE) {
                        EGL14.eglDestroySurface(eglDisplay, eglSurface)
                    }
                    if (eglContext != EGL14.EGL_NO_CONTEXT) {
                        EGL14.eglDestroyContext(eglDisplay, eglContext)
                    }
                    EGL14.eglTerminate(eglDisplay)
                }
            } catch (_: Exception) {
            } finally {
                done.countDown()
            }
        }
        done.await()
        thread.quitSafely()
    }

    companion object {
        /** EGL_RECORDABLE_ANDROID (not in the EGL14 constant set). */
        private const val EGL_RECORDABLE_ANDROID = 0x3142

        /** Four corners with two coordinates each. */
        private const val QUAD_FLOATS = 8
    }
}
