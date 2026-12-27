package com.navigo.navigo

import android.content.Intent
import android.content.IntentFilter
import android.content.res.Resources
import android.graphics.PointF
import android.os.BatteryManager
import android.view.Choreographer
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.location.NavPuck
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point
import java.util.Locale
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.asinh
import kotlin.math.atan
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.cosh
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sinh
import kotlin.math.sqrt
import kotlin.math.tan
import kotlin.math.tanh

/**
 * Follow camera for guidance. GPS arrives once a second; between fixes the
 * marker runs along the route at the measured speed, and marker and camera
 * are placed together on every display frame.
 */
class NavCam(engine: FlutterEngine) : Choreographer.FrameCallback {

    private companion object {
        const val FRAME = 0.012
        const val THRIFTY = 0.031
        const val CATCH_UP = 0.9
        const val AHEAD = 2.5
        const val BLEND = 0.9
        const val PUCK_Y = 0.68
    }

    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "navigo/cam")
    private var map: MapLibreMap? = null
    private var puck: NavPuck? = null
    private var image = ""

    private var active = false
    private var follow = false
    private var northUp = false
    private var last = 0L

    private var line = DoubleArray(0)
    private var cum = DoubleArray(0)

    // Last fix.
    private var on = false
    private var fixS = 0.0
    private var fixLat = 0.0
    private var fixLon = 0.0
    private var fixV = 0.0
    private var fixBrg = 0.0
    private var fixAt = 0L
    private var seen = false

    // What is on screen.
    private var s = 0.0
    private var lat = 0.0
    private var lon = 0.0
    private var brg = 0.0
    private var carryLat = 0.0
    private var carryLon = 0.0

    private var zoom = 17.0
    private var tilt = 50.0
    private var camBrg = 0.0
    private var wantZoom = 17.0
    private var wantTilt = 50.0

    private var from: CameraPosition? = null
    private var blend = 1.0
    private var time = BLEND
    private var aimed = false
    private var startX = 0.0
    private var startY = 0.0
    private var flight: Flight? = null
    private val density = Resources.getSystem().displayMetrics.density.toDouble()

    /** Ends the pinch momentum before this camera moves the map. */
    var onTakeOver: () -> Unit = {}

    private var quiet = 0
    private var swing = 0.0
    private var plugged = false
    private var askedAt = 0L

    private val onMove = object : MapLibreMap.OnMoveListener {
        override fun onMoveBegin(d: org.maplibre.android.gestures.MoveGestureDetector) = release()
        override fun onMove(d: org.maplibre.android.gestures.MoveGestureDetector) = Unit
        override fun onMoveEnd(d: org.maplibre.android.gestures.MoveGestureDetector) = Unit
    }
    private val onStart = MapLibreMap.OnCameraMoveStartedListener { why ->
        if (why == MapLibreMap.OnCameraMoveStartedListener.REASON_API_GESTURE) release()
    }

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                result.success(handle(call))
            } catch (e: Exception) {
                result.error("navcam", e.toString(), null)
            }
        }
    }

    fun onMap(m: MapLibreMap) {
        map?.let {
            it.removeOnMoveListener(onMove)
            it.removeOnCameraMoveStartedListener(onStart)
        }
        map = m
        puck = null
        m.addOnMoveListener(onMove)
        m.addOnCameraMoveStartedListener(onStart)
    }

    /** The map view is about to be destroyed. */
    fun dropMap() {
        map = null
        puck = null
    }

    private fun handle(call: MethodCall): Any? {
        when (call.method) {
            "start" -> {
                image = call.argument<String>("image")!!
                setLine(call.argument<DoubleArray>("line")!!)
                seen = false
                active = true
                northUp = false
                wake()
                return makePuck()
            }
            "route" -> setLine(call.arguments as DoubleArray)
            "style" -> return if (active) makePuck() else false
            "fix" -> fix(call.arguments as DoubleArray)
            "follow" -> {
                if (call.arguments == true) beginFollow() else endFollow()
            }
            "north" -> {
                northUp = call.arguments == true
                quiet = 0
            }
            "level" -> {
                onTakeOver()
                map?.let {
                    it.animateCamera(
                        CameraUpdateFactory.newCameraPosition(
                            CameraPosition.Builder(it.cameraPosition).bearing(0.0).tilt(0.0).build()
                        ), 350
                    )
                }
            }
            "stop" -> {
                active = false
                endFollow()
                try {
                    puck?.remove()
                } catch (_: Exception) {
                }
                puck = null
            }
        }
        return null
    }

    private fun makePuck(): Boolean {
        val style = map?.style ?: return false
        if (!style.isFullyLoaded || style.getImage(image) == null) return false
        puck = NavPuck(style, image)
        if (seen) puck?.move(lat, lon, brg)
        quiet = 0
        return true
    }

    private fun wake() {
        last = 0L
        val c = Choreographer.getInstance()
        c.removeFrameCallback(this)
        c.postFrameCallback(this)
    }

    private fun setLine(v: DoubleArray) {
        line = v
        val n = v.size / 2
        cum = DoubleArray(n)
        for (i in 1 until n) {
            cum[i] = cum[i - 1] + metres(v[2 * i - 2], v[2 * i - 1], v[2 * i], v[2 * i + 1])
        }
        // The next fix belongs to the new line.
        on = false
        fixLat = lat - carryLat
        fixLon = lon - carryLon
        fixV = 0.0
    }

    /** on-route flag, s, lat, lon, speed, bearing, zoom, tilt */
    private fun fix(v: DoubleArray) {
        val was = on
        on = v[0] > 0.5 && cum.size > 1
        fixS = v[1]
        fixLat = v[2]
        fixLon = v[3]
        fixV = v[4]
        fixBrg = v[5]
        wantZoom = v[6]
        wantTilt = v[7]
        fixAt = System.nanoTime()
        quiet = 0
        if (!seen) {
            seen = true
            s = fixS
            val g = goal()
            lat = g[0]
            lon = g[1]
            brg = if (on) bearingAt(s) else fixBrg
            camBrg = brg
            zoom = wantZoom
            tilt = wantTilt
            carryLat = 0.0
            carryLon = 0.0
            return
        }
        val jump = on && abs(fixS - s) > 60 + fixV * 4
        if (on && (!was || jump)) s = fixS
        if (!on || !was || jump) carry()
    }

    /** Hides a jump of the goal: the marker glides to it from where it is. */
    private fun carry() {
        val g = goal()
        carryLat = lat - g[0]
        carryLon = lon - g[1]
        if (metres(lat, lon, g[0], g[1]) > 400) {
            carryLat = 0.0
            carryLon = 0.0
        }
    }

    private fun age() = min((System.nanoTime() - fixAt) / 1e9, AHEAD)

    private fun goal(): DoubleArray {
        if (on) return pointAt(s)
        val d = fixV * age()
        val r = Math.toRadians(fixBrg)
        return doubleArrayOf(
            fixLat + d * cos(r) / 110574.0,
            fixLon + d * sin(r) / (111320.0 * cos(Math.toRadians(fixLat)))
        )
    }

    private fun beginFollow() {
        val m = map ?: return
        onTakeOver()
        m.cancelTransitions()
        from = m.cameraPosition
        aimed = false
        time = BLEND
        blend = 0.0
        follow = true
        quiet = 0
        if (active) wake()
    }

    private fun endFollow() {
        follow = false
        val m = map ?: return
        val p = m.cameraPosition.padding ?: return
        if (p.all { it == 0.0 }) return
        val c = m.projection.fromScreenLocation(PointF(m.width / 2f, m.height / 2f))
        m.moveCamera(
            CameraUpdateFactory.newCameraPosition(
                CameraPosition.Builder(m.cameraPosition).target(c)
                    .padding(0.0, 0.0, 0.0, 0.0).build()
            )
        )
    }

    private fun release() {
        if (!follow) return
        follow = false
        channel.invokeMethod("released", null)
    }

    override fun doFrame(ns: Long) {
        if (!active) return
        Choreographer.getInstance().postFrameCallback(this)
        if (!seen || map == null) return
        if (last == 0L) {
            last = ns
            return
        }
        val dt = (ns - last) / 1e9
        if (dt < frame(ns)) return
        last = ns
        // Nothing moves at a red light, so nothing is redrawn.
        if (quiet > 30) return
        try {
            step(min(dt, 0.25))
        } catch (_: Exception) {
            puck = null
        }
    }

    /** On battery a straight road is drawn at half the pace, turns are not. */
    private fun frame(ns: Long): Double {
        if (ns - askedAt > 20_000_000_000L) {
            askedAt = ns
            plugged = try {
                MapLibre.getApplicationContext()
                    .registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                    ?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0
            } catch (_: Exception) {
                false
            }
        }
        val lively = follow && (blend < 1.0 || abs(swing) > 1.0 || abs(wantZoom - zoom) > 0.12)
        return if (plugged || lively) FRAME else THRIFTY
    }

    private fun step(dt: Double) {
        val lat0 = lat
        val lon0 = lon
        if (on) {
            val err = fixS + fixV * age() - s
            val v = (fixV + err / CATCH_UP).coerceIn(0.0, fixV * 2 + 12)
            s = (s + v * dt).coerceAtMost(cum.last())
        }
        val fade = exp(-dt / 0.45)
        carryLat *= fade
        carryLon *= fade
        val g = goal()
        lat = g[0] + carryLat
        lon = g[1] + carryLon
        val to = if (on) bearingAt(s) else fixBrg
        val turned = turn(brg, to)
        brg = wrap(brg + turned * (1 - exp(-dt / 0.22)))
        puck?.move(lat, lon, brg)
        tail()

        val goalBrg = if (northUp) 0.0 else brg
        val goalTilt = if (northUp) 0.0 else wantTilt
        swing = turn(camBrg, goalBrg)
        camBrg = wrap(camBrg + swing * (1 - exp(-dt / 0.35)))
        zoom += (wantZoom - zoom) * (1 - exp(-dt / 1.1))
        tilt += (goalTilt - tilt) * (1 - exp(-dt / 0.6))
        if (blend < 1.0) blend = min(1.0, blend + dt / time)
        if (follow) place()

        val still = metres(lat0, lon0, lat, lon) < 0.004 && abs(turned) < 0.05 &&
            abs(swing) < 0.05 && abs(wantZoom - zoom) < 0.002 &&
            abs(goalTilt - tilt) < 0.05 && blend >= 1.0
        quiet = if (still) quiet + 1 else 0
    }

    private var tailAt = 0L

    /** Greys out the road right behind the marker between two fixes. */
    private fun tail() {
        val now = System.nanoTime()
        if (!on || now - tailAt < 90_000_000L) return
        tailAt = now
        val src = map?.style?.getSourceAs<GeoJsonSource>("lux-tail") ?: return
        val a = (min(fixS, s) - fixV * 2 - 10).coerceAtLeast(0.0)
        if (s - a < 1) return
        val pts = ArrayList<Point>()
        fun add(p: DoubleArray) = pts.add(Point.fromLngLat(p[1], p[0]))
        add(pointAt(a))
        var i = segment(a) + 1
        while (i < cum.size && cum[i] < s) {
            pts.add(Point.fromLngLat(line[2 * i + 1], line[2 * i]))
            i++
        }
        add(pointAt(s))
        src.setGeoJson(LineString.fromLngLats(pts))
    }

    /**
     * The marker is pinned to a point of the screen and the map turns and
     * scales around it. While taking over from a free view that point moves
     * from where the marker is now to its usual place.
     */
    private fun place() {
        val m = map ?: return
        val w = m.width.toDouble()
        val h = m.height.toDouble()
        val f = from
        if (blend >= 1.0 || f?.target == null) {
            from = null
            show(m, lat, lon, zoom, camBrg, tilt, w / 2, h * PUCK_Y)
            return
        }
        if (!aimed) aim(m, f, w, h)
        val k = blend * blend * (3 - 2 * blend)
        val b = wrap(f.bearing + turn(f.bearing, camBrg) * k)
        val t = f.tilt + (tilt - f.tilt) * k
        val g = flight
        if (g == null) {
            show(
                m, lat, lon, f.zoom + (zoom - f.zoom) * k, b, t,
                startX + (w / 2 - startX) * k, startY + (h * PUCK_Y - startY) * k
            )
            return
        }
        val (done, wide) = g.at(k)
        val y0 = mercY(f.target!!.latitude)
        val x = lonDelta(f.target!!.longitude, lon) * done + f.target!!.longitude
        val y = y0 + (mercY(lat) - y0) * done
        val z = f.zoom + ln(g.w0 / wide) / ln(2.0) + (zoom - g.z1) * k
        show(m, mercLat(y), x, z, b, t, w / 2, h * (0.5 + (PUCK_Y - 0.5) * k))
    }

    /** Picks the way in: around the marker if it is in sight, else a flight. */
    private fun aim(m: MapLibreMap, f: CameraPosition, w: Double, h: Double) {
        aimed = true
        flight = null
        val p = m.projection.toScreenLocation(LatLng(lat, lon))
        startX = p.x.toDouble()
        startY = p.y.toDouble()
        val back = m.projection.fromScreenLocation(p)
        val seen = p.x in 0f..w.toFloat() && p.y in 0f..h.toFloat() &&
            metres(back.latitude, back.longitude, lat, lon) * 2.0.pow(f.zoom) < 2e6
        val gap = abs(zoom - f.zoom)
        if (seen) {
            time = (0.6 + 0.12 * gap).coerceIn(BLEND, 1.6)
        } else {
            val c = f.target!!
            val u = hypot(
                lonDelta(c.longitude, lon) / 360.0, mercY(lat) - mercY(c.latitude)
            )
            val world = 512.0 * density
            val g = Flight(w / (world * 2.0.pow(f.zoom)), w / (world * 2.0.pow(zoom)), u, zoom)
            flight = g
            time = (0.35 * g.length).coerceIn(BLEND, 2.2)
        }
        log(
            "take over %s z %.2f->%.2f %.1fs".format(
                Locale.US, if (seen) "around" else "flight", f.zoom, zoom, time
            )
        )
    }

    private fun show(
        m: MapLibreMap, la: Double, lo: Double, z: Double, b: Double, t: Double,
        x: Double, y: Double,
    ) {
        val dx = 2 * x - m.width
        val dy = 2 * y - m.height
        m.moveCamera(
            CameraUpdateFactory.newCameraPosition(
                CameraPosition.Builder().target(LatLng(la, lo)).zoom(z).bearing(b).tilt(t)
                    .padding(max(dx, 0.0), max(dy, 0.0), max(-dx, 0.0), max(-dy, 0.0))
                    .build()
            )
        )
    }

    /** Smooth zoom-out, pan and zoom-in between two views (van Wijk, Nuij). */
    private class Flight(val w0: Double, w1: Double, private val u1: Double, val z1: Double) {
        private val rho = 1.42
        private val near = u1 < w0 * 1e-6
        private val r0: Double
        val length: Double

        init {
            if (near) {
                r0 = 0.0
                length = ln(w1 / w0) / rho
            } else {
                val r2 = rho * rho
                val b0 = (w1 * w1 - w0 * w0 + r2 * r2 * u1 * u1) / (2 * w0 * r2 * u1)
                val b1 = (w1 * w1 - w0 * w0 - r2 * r2 * u1 * u1) / (2 * w1 * r2 * u1)
                r0 = asinh(-b0)
                length = (asinh(-b1) - r0) / rho
            }
        }

        /** Share of the distance covered and the width in view. */
        fun at(k: Double): Pair<Double, Double> {
            val s = length * k
            if (near) return Pair(k, w0 * exp(rho * s))
            val done = w0 * (cosh(r0) * tanh(rho * s + r0) - sinh(r0)) / (rho * rho * u1)
            return Pair(done.coerceIn(0.0, 1.0), w0 * cosh(r0) / cosh(rho * s + r0))
        }
    }

    private fun mercY(la: Double) =
        0.5 - ln(tan(PI / 4 + Math.toRadians(la) / 2)) / (2 * PI)

    private fun mercLat(y: Double) =
        Math.toDegrees(2 * atan(exp((0.5 - y) * 2 * PI)) - PI / 2)

    private fun lonDelta(a: Double, b: Double) = (b - a + 540) % 360 - 180

    private fun log(s: String) = channel.invokeMethod("log", s)

    private fun segment(x: Double): Int {
        var lo = 0
        var hi = cum.size - 1
        while (hi - lo > 1) {
            val mid = (lo + hi) ushr 1
            if (cum[mid] <= x) lo = mid else hi = mid
        }
        return lo
    }

    private fun pointAt(x: Double): DoubleArray {
        val d = x.coerceIn(0.0, cum.last())
        val i = segment(d)
        val len = cum[i + 1] - cum[i]
        val t = if (len <= 0) 0.0 else (d - cum[i]) / len
        return doubleArrayOf(
            line[2 * i] + (line[2 * i + 2] - line[2 * i]) * t,
            line[2 * i + 1] + (line[2 * i + 3] - line[2 * i + 1]) * t
        )
    }

    private fun bearingAt(x: Double): Double {
        val a = pointAt(x - 3)
        val b = pointAt(x + 7)
        val dy = b[0] - a[0]
        val dx = (b[1] - a[1]) * cos(Math.toRadians(a[0]))
        if (hypot(dx, dy) < 1e-9) return brg
        return wrap(Math.toDegrees(atan2(dx, dy)))
    }

    private fun wrap(a: Double) = (a % 360 + 360) % 360

    private fun turn(a: Double, b: Double) = (b - a + 540) % 360 - 180

    private fun metres(a1: Double, o1: Double, a2: Double, o2: Double): Double {
        val r = PI / 180
        val h = sin((a2 - a1) * r / 2).let { it * it } +
            cos(a1 * r) * cos(a2 * r) * sin((o2 - o1) * r / 2).let { it * it }
        return 2 * 6371008.8 * asin(sqrt(h))
    }
}
