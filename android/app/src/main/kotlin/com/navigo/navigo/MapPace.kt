package com.navigo.navigo

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.RenderingStats
import java.util.Locale

/** Notes how evenly the map draws: one log line per uneven movement. */
class MapPace(private val log: (String) -> Unit) :
    MapView.OnDidFinishRenderingFrameWithStatsListener {

    private val main = Handler(Looper.getMainLooper())
    private val why = MapWhy(log)
    private var view: MapView? = null
    private var first = 0L
    private var last = 0L
    private var frames = 0
    private var gap = 0L
    private var late = 0
    private var encode = 0.0
    private var encodeMax = 0.0
    private var render = 0.0
    private var renderMax = 0.0
    private var draws = 0
    private var sent0 = 0L
    private var sent = 0L

    fun watch(v: MapView, m: MapLibreMap) {
        why.watch(v, m)
        if (v === view) return
        view?.removeOnDidFinishRenderingFrameListener(this)
        view = v
        v.addOnDidFinishRenderingFrameListener(this)
    }

    fun drop() {
        view = null
        why.drop()
    }

    @Synchronized
    override fun onDidFinishRenderingFrame(fully: Boolean, s: RenderingStats) {
        why.frame(s)
        val now = SystemClock.uptimeMillis()
        if (now - last > 400 || now - first > 3000) {
            flush()
            first = now
            sent0 = s.vertexUpdateBytes
        } else {
            val g = now - last
            gap = maxOf(gap, g)
            if (g > 20) late++
        }
        last = now
        frames++
        sent = s.vertexUpdateBytes
        encode += s.encodingTime
        encodeMax = maxOf(encodeMax, s.encodingTime)
        render += s.renderingTime
        renderMax = maxOf(renderMax, s.renderingTime)
        draws = maxOf(draws, s.numDrawCalls)
    }

    private fun flush() {
        if (frames > 20 && gap > 24) {
            val text = "%dms frames=%d late=%d gap=%dms encode %.1f/%.1fms render %.1f/%.1fms draws=%d vtx=%dK"
                .format(
                    Locale.US, last - first, frames, late, gap,
                    encode / frames * 1000, encodeMax * 1000,
                    render / frames * 1000, renderMax * 1000, draws,
                    (sent - sent0) / 1024 / frames,
                )
            main.post { log(text) }
        }
        frames = 0
        late = 0
        gap = 0
        encode = 0.0
        encodeMax = 0.0
        render = 0.0
        renderMax = 0.0
        draws = 0
    }
}
