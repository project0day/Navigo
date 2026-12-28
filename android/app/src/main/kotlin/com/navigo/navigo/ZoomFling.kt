package com.navigo.navigo

import android.content.res.Resources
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
import org.maplibre.android.gestures.MoveGestureDetector
import org.maplibre.android.gestures.StandardScaleGestureDetector
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import java.util.Locale
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.ln

/**
 * Momentum of the map. When a pinch or a push ends, the zoom or the map keeps
 * its speed and decays exponentially. Steps follow the clock of the display:
 * the SDK reads the time while it draws, which makes them uneven.
 */
class ZoomFling(
    private val engine: FlutterEngine,
    private val onMap: (MapLibreMap) -> Unit,
) :
    MapLibreMap.OnScaleListener, MapLibreMap.OnMoveListener,
    MapLibreMap.OnCameraMoveStartedListener, Choreographer.FrameCallback {

    private companion object {
        const val TAU = 0.25
        const val WINDOW = 0.08
        const val STALE = 0.06
        const val MIN_V = 0.5
        const val MAX_V = 12.0
        const val REST = 0.004
        /** Seconds a pushed map keeps going, and what a fast push adds. */
        const val PAN_TAU = 0.182
        const val PAN_MORE = 2.67e-5
        const val PAN_TAU_MAX = 0.3
        const val PAN_MIN = 60.0
        const val PAN_REST = 0.8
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
    private val images = KeepImages { channel.invokeMethod("pace", it) }
    private val times = ArrayDeque<Double>()
    private val zooms = ArrayDeque<Double>()
    private var acc = 0.0
    private val focus = PointF()

    // Push momentum, in pixels.
    private val panTimes = ArrayDeque<Double>()
    private val xs = ArrayDeque<Double>()
    private val ys = ArrayDeque<Double>()
    private var sumX = 0.0
    private var sumY = 0.0
    private var mayPan = false
    private var panning = false
    private var vx = 0.0
    private var vy = 0.0
    private var tau = 0.0
    private var doneX = 0.0
    private var doneY = 0.0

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
            images.watch(view)
            shown = view
            view.getMapAsync { m ->
                pace.watch(view, m)
                NearTiles.watch(m)
                if (m !== map) {
                    finish("replaced")
                    map?.removeOnScaleListener(this)
                    map?.removeOnMoveListener(this)
                    map?.removeOnCameraMoveStartedListener(this)
                    map = m
                    m.uiSettings.isScaleVelocityAnimationEnabled = false
                    m.uiSettings.isRotateVelocityAnimationEnabled = false
                    m.uiSettings.isFlingVelocityAnimationEnabled = false
                    m.addOnScaleListener(this)
                    m.addOnMoveListener(this)
                    m.addOnCameraMoveStartedListener(this)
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
        mayPan = false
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
        val speed = slope(times, zooms, now()).coerceIn(-MAX_V, MAX_V)
        if (abs(speed) < MIN_V) {
            log("still v=%.2f n=%d".format(Locale.US, speed, times.size))
            return
        }
        v = speed
        panning = false
        start(m)
    }

    /** The app moves the camera itself: the momentum gives way. */
    override fun onCameraMoveStarted(reason: Int) {
        if (reason != MapLibreMap.OnCameraMoveStartedListener.REASON_API_GESTURE) halt()
    }

    override fun onMoveBegin(detector: MoveGestureDetector) {
        finish("push")
        mayPan = detector.pointersCount == 1
        panTimes.clear()
        xs.clear()
        ys.clear()
        sumX = 0.0
        sumY = 0.0
    }

    override fun onMove(detector: MoveGestureDetector) {
        if (detector.pointersCount > 1) mayPan = false
        sumX -= detector.lastDistanceX
        sumY -= detector.lastDistanceY
        panTimes.addLast(detector.currentEvent.eventTime / 1000.0)
        xs.addLast(sumX)
        ys.addLast(sumY)
        while (panTimes.size > 60) {
            panTimes.removeFirst()
            xs.removeFirst()
            ys.removeFirst()
        }
    }

    override fun onMoveEnd(detector: MoveGestureDetector) {
        val m = map ?: return
        if (!mayPan || running) return
        val end = now()
        // A tilted map covers more ground per pixel.
        val k = 1 / (1 + m.cameraPosition.tilt / 60)
        vx = slope(panTimes, xs, end) * k
        vy = slope(panTimes, ys, end) * k
        val speed = hypot(vx, vy) / Resources.getSystem().displayMetrics.density
        if (speed < PAN_MIN) return
        tau = (PAN_TAU + speed * PAN_MORE).coerceAtMost(PAN_TAU_MAX)
        doneX = 0.0
        doneY = 0.0
        panning = true
        start(m)
    }

    private fun start(m: MapLibreMap) {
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

    /** Least-squares speed, units per second, over the last samples. */
    private fun slope(times: ArrayDeque<Double>, vals: ArrayDeque<Double>, end: Double): Double {
        if (times.isEmpty() || end - times.last() > STALE) return 0.0
        val from = times.last() - WINDOW
        var n = 0
        var st = 0.0
        var sz = 0.0
        for (i in times.indices) if (times[i] >= from) {
            n++
            st += times[i]
            sz += vals[i]
        }
        if (n < 3) return 0.0
        val mt = st / n
        val mz = sz / n
        var a = 0.0
        var b = 0.0
        for (i in times.indices) if (times[i] >= from) {
            a += (times[i] - mt) * (vals[i] - mz)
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
        val on = if (panning) pan(m, t) else zoom(m, t)
        if (on && running) Choreographer.getInstance().postFrameCallback(this)
    }

    private fun pan(m: MapLibreMap, t: Double): Boolean {
        val left = tau * exp(-t / tau)
        val x = vx * (tau - left)
        val y = vy * (tau - left)
        m.scrollBy((x - doneX).toFloat(), (y - doneY).toFloat(), 0L)
        doneX = x
        doneY = y
        tell(m, z0)
        if (hypot(vx, vy) * left < PAN_REST) {
            finish("rest")
            return false
        }
        return true
    }

    private fun zoom(m: MapLibreMap, t: Double): Boolean {
        val rest = v * TAU * exp(-t / TAU)
        val want = z0 + v * TAU - rest
        val z = want.coerceIn(m.minZoomLevel, m.maxZoomLevel)
        m.setZoom(z, focus, 0L)
        tell(m, z)
        if (abs(rest) < REST || z != want) {
            finish("rest")
            return false
        }
        return true
    }

    /** The SDK keeps quiet about these steps, so the app is told here. */
    private fun tell(m: MapLibreMap, z: Double) {
        val c = m.projection.fromScreenLocation(PointF(m.width / 2f, m.height / 2f))
        channel.invokeMethod("cam", doubleArrayOf(c.latitude, c.longitude, z, bearing, tilt))
    }

    private fun finish(why: String) {
        if (!running) return
        running = false
        Choreographer.getInstance().removeFrameCallback(this)
        val m = map ?: return
        if (panning) log(
            "push v=%.0f %.0fpx %dms frames=%d gap=%dms end=%s".format(
                Locale.US, hypot(vx, vy), hypot(doneX, doneY), (last - t0) / 1_000_000, frames,
                gap / 1_000_000, why
            )
        ) else log(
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
