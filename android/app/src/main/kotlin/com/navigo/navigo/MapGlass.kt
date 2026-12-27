package com.navigo.navigo

import android.graphics.Bitmap
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.view.PixelCopy
import android.view.SurfaceView
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.RenderingStats

/**
 * Keeps a small blurred copy of the map for the glass buttons. Works only
 * while the map draws, and always takes the last frame.
 */
class MapGlass(private val send: (Map<String, Any>) -> Unit) :
    MapView.OnDidFinishRenderingFrameWithStatsListener {

    private companion object {
        const val STEP = 33L
        const val COARSE = 4
        const val FINE = 3
        const val RADIUS = 3
    }

    private val main = Handler(Looper.getMainLooper())
    private val work = Handler(HandlerThread("glass", android.os.Process.THREAD_PRIORITY_DISPLAY).apply { start() }.looper)
    private val done = Handler(HandlerThread("glass-done").apply { start() }.looper)
    private var view: MapView? = null

    @Volatile private var dirty = false
    @Volatile private var busy = false
    private var last = 0L
    private var bmp: Bitmap? = null
    private var big = IntArray(0)

    fun watch(v: MapView) {
        if (v === view || Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return
        drop()
        view = v
        v.addOnDidFinishRenderingFrameListener(this)
        mark()
    }

    fun drop() {
        view?.removeOnDidFinishRenderingFrameListener(this)
        view = null
    }

    override fun onDidFinishRenderingFrame(fully: Boolean, s: RenderingStats) = mark()

    @Synchronized
    private fun mark() {
        dirty = true
        if (busy) return
        busy = true
        work.postDelayed(::copy, maxOf(0L, last + STEP - SystemClock.uptimeMillis()))
    }

    @Synchronized
    private fun rest() {
        busy = false
        if (dirty) mark()
    }

    private fun copy() {
        dirty = false
        last = SystemClock.uptimeMillis()
        val s = view?.renderView as? SurfaceView
        val w = (s?.width ?: 0) / COARSE / FINE
        val h = (s?.height ?: 0) / COARSE / FINE
        if (s == null || w < 8 || h < 8 || !s.holder.surface.isValid) return idle()
        val b = bmp?.takeIf { it.width == w * FINE && it.height == h * FINE }
            ?: Bitmap.createBitmap(w * FINE, h * FINE, Bitmap.Config.ARGB_8888).also { bmp = it }
        try {
            PixelCopy.request(s.holder.surface, b, { code ->
                if (code == PixelCopy.SUCCESS) {
                    val px = shrink(b, w, h)
                    main.post { send(mapOf("w" to w, "h" to h, "px" to px)) }
                    rest()
                } else idle()
            }, done)
        } catch (_: IllegalArgumentException) {
            idle()
        }
    }

    /** Nothing to copy: the next drawn frame starts it again. */
    @Synchronized
    private fun idle() {
        dirty = false
        busy = false
    }

    private fun shrink(b: Bitmap, w: Int, h: Int): ByteArray {
        val bw = b.width
        if (big.size != bw * b.height) big = IntArray(bw * b.height)
        b.getPixels(big, 0, bw, 0, 0, bw, b.height)
        val ch = Array(3) { IntArray(w * h) }
        for (y in 0 until h) for (x in 0 until w) {
            var r = 0
            var g = 0
            var u = 0
            for (j in 0 until FINE) for (i in 0 until FINE) {
                val p = big[(y * FINE + j) * bw + x * FINE + i]
                r += p shr 16 and 255
                g += p shr 8 and 255
                u += p and 255
            }
            val k = y * w + x
            ch[0][k] = r * 16 / (FINE * FINE)
            ch[1][k] = g * 16 / (FINE * FINE)
            ch[2][k] = u * 16 / (FINE * FINE)
        }
        val tmp = IntArray(w * h)
        for (c in ch) repeat(3) {
            blur(c, tmp, w, h, 1, w)
            blur(tmp, c, h, w, w, 1)
        }
        val out = ByteArray(w * h * 4)
        for (k in 0 until w * h) {
            for (c in 0..2) out[k * 4 + c] = (ch[c][k] shr 4).toByte()
            out[k * 4 + 3] = -1
        }
        return out
    }

    /** One box pass along [n] cells [step] apart, for [rows] lines. */
    private fun blur(src: IntArray, dst: IntArray, n: Int, rows: Int, step: Int, line: Int) {
        val span = 2 * RADIUS + 1
        for (r in 0 until rows) {
            val o = r * line
            var sum = 0
            for (i in -RADIUS..RADIUS) sum += src[o + i.coerceIn(0, n - 1) * step]
            for (i in 0 until n) {
                dst[o + i * step] = sum / span
                sum += src[o + minOf(i + RADIUS + 1, n - 1) * step] - src[o + maxOf(i - RADIUS, 0) * step]
            }
        }
    }
}
