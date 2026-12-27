package com.navigo.navigo

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Choreographer
import android.view.View
import android.view.ViewGroup
import android.graphics.PointF
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.gestures.StandardScaleGestureDetector
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import java.util.Locale
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.ln

/**
 * Pinch momentum. When a pinch ends the zoom keeps its speed and decays
 * exponentially, one step per display frame, around the pinch focus.
 */
class ZoomFling(
    private val engine: FlutterEngine,
    private val onMap: (MapLibreMap) -> Unit,
) :
    MapLibreMap.OnScaleListener, Choreographer.FrameCallback {

    private companion object {
        const val TAU = 0.25
        const val WINDOW = 0.08
        const val STALE = 0.06
        const val MIN_V = 0.5
        const val MAX_V = 12.0
        const val REST = 0.004
        /** Milliseconds a thrown map glides at least; the way grows with it. */
        const val GLIDE = 350L
        /** Time for the last frame of a stopped map to reach the screen. */
        const val SETTLE = 60L
        /** How long the system unfolds the window, and the map's pace then. */
        const val UNFOLD = 520L
        const val CALM = 20
        const val FREE = 1000
    }

    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "navigo/zoom")
    private var map: MapLibreMap? = null
    private var shown: MapView? = null
    private val pace = MapPace { channel.invokeMethod("pace", it) }
    private val glass = MapGlass { channel.invokeMethod("glass", it) }
    private val times = ArrayDeque<Double>()
    private val zooms = ArrayDeque<Double>()
    private var acc = 0.0
    private val focus = PointF()

    private var running = false
    private var v = 0.0
    private var z0 = 0.0
    private var bearing = 0.0
    private var tilt = 0.0
    private var t0 = 0L
    private var last = 0L
    private var gap = 0L
    private var frames = 0

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "attach" -> result.success(attach())
                "shot" -> MapShot.take(
                    shown, call.argument<Double>("scale")!!, call.argument("keep"), result::success
                )
                "settle" -> settle(result::success)
                "glass" -> {
                    val v = shown
                    if (call.arguments == true && v != null && isDirect(v)) glass.watch(v) else glass.drop()
                    result.success(null)
                }
                "down" -> {
                    fullPace.run()
                    finish("touch")
                    map?.uiSettings?.isFlingVelocityAnimationEnabled = true
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun attach(): Boolean {
        val plain = engine.platformViewsController
        val direct = engine.platformViewsController2
        for (id in 63 downTo 0) {
            val view = findMap(direct.getPlatformViewById(id) ?: plain.getPlatformViewById(id)) ?: continue
            if (direct.getPlatformViewById(id) != null) {
                FullRate.keep(view)
            }
            shown = view
            view.getMapAsync { m ->
                pace.watch(view, m)
                if (m !== map) {
                    finish("replaced")
                    map?.removeOnScaleListener(this)
                    map = m
                    m.uiSettings.isScaleVelocityAnimationEnabled = false
                    m.uiSettings.isRotateVelocityAnimationEnabled = false
                    m.uiSettings.flingAnimationBaseTime = GLIDE
                    m.addOnScaleListener(this)
                    onMap(m)
                }
            }
            return true
        }
        return false
    }

    private fun isDirect(v: MapView): Boolean =
        (0..63).any { findMap(engine.platformViewsController2.getPlatformViewById(it)) === v }

    private val main = Handler(Looper.getMainLooper())
    private val fullPace = Runnable { shown?.setMaximumFps(FREE) }

    /** The window is about to unfold: the map leaves the GPU to that. */
    fun calm() {
        val v = shown ?: return
        main.removeCallbacks(fullPace)
        v.setMaximumFps(CALM)
        main.postDelayed(fullPace, UNFOLD)
    }

    /** Stops every glide, then tells where the map came to rest. */
    private fun settle(done: (DoubleArray?) -> Unit) {
        val m = map ?: return done(null)
        finish("away")
        m.cancelTransitions()
        main.postDelayed({
            val c = map?.cameraPosition
            val p = c?.target
            done(if (p == null) null else doubleArrayOf(p.latitude, p.longitude, c.zoom, c.bearing, c.tilt))
        }, SETTLE)
    }

    /** Another camera takes the map over. */
    fun halt() = finish("camera")

    /** The map view is about to be destroyed. */
    fun dropMap() {
        running = false
        Choreographer.getInstance().removeFrameCallback(this)
        map = null
        shown = null
        pace.drop()
        glass.drop()
    }

    private fun findMap(v: View?): MapView? {
        if (v is MapView) return v
        if (v is ViewGroup) {
            for (i in 0 until v.childCount) findMap(v.getChildAt(i))?.let { return it }
        }
        return null
    }

    private fun now() = SystemClock.uptimeMillis() / 1000.0

    override fun onScaleBegin(detector: StandardScaleGestureDetector) {
        finish("pinch")
        // The last finger to lift would otherwise throw the map sideways.
        map?.uiSettings?.isFlingVelocityAnimationEnabled = false
        times.clear()
        zooms.clear()
        acc = 0.0
    }

    override fun onScale(detector: StandardScaleGestureDetector) {
        val f = detector.scaleFactor.toDouble()
        if (f <= 0) return
        acc += ln(f) / ln(2.0)
        times.addLast(now())
        zooms.addLast(acc)
        while (times.size > 60) {
            times.removeFirst()
            zooms.removeFirst()
        }
        focus.set(detector.focalPoint.x, detector.focalPoint.y)
    }

    override fun onScaleEnd(detector: StandardScaleGestureDetector) {
        val m = map ?: return
        val speed = slope(now()).coerceIn(-MAX_V, MAX_V)
        if (abs(speed) < MIN_V) {
            log("still v=%.2f n=%d".format(Locale.US, speed, times.size))
            return
        }
        v = speed
        z0 = m.zoom
        bearing = m.cameraPosition.bearing
        tilt = m.cameraPosition.tilt
        t0 = 0L
        last = 0L
        gap = 0L
        frames = 0
        running = true
        Choreographer.getInstance().postFrameCallback(this)
    }

    /** Least-squares zoom speed, levels per second, over the last samples. */
    private fun slope(end: Double): Double {
        if (times.isEmpty() || end - times.last() > STALE) return 0.0
        val from = times.last() - WINDOW
        var n = 0
        var st = 0.0
        var sz = 0.0
        for (i in times.indices) if (times[i] >= from) {
            n++
            st += times[i]
            sz += zooms[i]
        }
        if (n < 3) return 0.0
        val mt = st / n
        val mz = sz / n
        var a = 0.0
        var b = 0.0
        for (i in times.indices) if (times[i] >= from) {
            a += (times[i] - mt) * (zooms[i] - mz)
            b += (times[i] - mt) * (times[i] - mt)
        }
        return if (b < 1e-6) 0.0 else a / b
    }

    override fun doFrame(ns: Long) {
        val m = map
        if (!running || m == null) return
        if (t0 == 0L) {
            // Time zero is one frame ago, so the first step already moves.
            t0 = ns - 8_000_000L
        } else {
            gap = maxOf(gap, ns - last)
        }
        last = ns
        frames++
        val t = (ns - t0) / 1e9
        val rest = v * TAU * exp(-t / TAU)
        val want = z0 + v * TAU - rest
        val z = want.coerceIn(m.minZoomLevel, m.maxZoomLevel)
        m.setZoom(z, focus, 0L)
        // The SDK keeps quiet about these steps, so the app is told here.
        val c = m.projection.fromScreenLocation(PointF(m.width / 2f, m.height / 2f))
        channel.invokeMethod(
            "cam", doubleArrayOf(c.latitude, c.longitude, z, bearing, tilt)
        )
        if (abs(rest) < REST || z != want) {
            finish("rest")
        } else {
            Choreographer.getInstance().postFrameCallback(this)
        }
    }

    private fun finish(why: String) {
        if (!running) return
        running = false
        Choreographer.getInstance().removeFrameCallback(this)
        val m = map ?: return
        log(
            "v=%.1f z %.2f->%.2f %dms frames=%d gap=%dms focus=%d,%d end=%s".format(
                Locale.US, v, z0, m.zoom, (last - t0) / 1_000_000, frames,
                gap / 1_000_000, focus.x.toInt(), focus.y.toInt(), why
            )
        )
        // Reports the camera as settled, so labels and tiles refresh once.
        if (why == "rest" || why == "touch" || why == "away") m.moveCamera(CameraUpdateFactory.zoomBy(0.0))
    }

    private fun log(s: String) = channel.invokeMethod("log", s)
}
