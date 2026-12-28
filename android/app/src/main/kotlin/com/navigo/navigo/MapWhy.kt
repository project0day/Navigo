package com.navigo.navigo

import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Choreographer
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.RenderingStats
import java.util.Locale

/** Notes what went on while a moving map missed frames. */
class MapWhy(private val log: (String) -> Unit) : Choreographer.FrameCallback {

    private companion object {
        const val LATE = 20L
        const val RESTED = 400L
        const val STUCK = 20L
        val TIMED = setOf("openmaptiles", "near")
    }

    private class Note(val at: Long, val what: String)

    private val main = Handler(Looper.getMainLooper())
    private val notes = ArrayDeque<Note>()
    private val lines = ArrayList<String>()
    private var view: MapView? = null

    @Volatile private var frameAt = 0L
    @Volatile private var startAt = 0L
    @Volatile private var moveAt = 0L
    @Volatile private var tickAt = 0L
    @Volatile private var ticking = false
    @Volatile private var watching = false
    private var gcs = 0L
    private var gcMs = 0L
    private var vertex = 0L
    private var texture = 0L
    private var textures = 0

    // ── Probe: layers named in hide.txt are left out ──

    private var probeMap: MapLibreMap? = null
    private var probeText = ""
    private val probeHidden = HashSet<String>()

    private val probe = object : Runnable {
        override fun run() {
            val m = probeMap ?: return
            main.postDelayed(this, 500)
            val f = java.io.File(view?.context?.getExternalFilesDir(null), "hide.txt")
            val text = if (f.exists()) f.readText().trim() else ""
            if (text == probeText) return
            probeText = text
            val style = m.style ?: return
            val want = text.split(' ', '\n').map { it.trim() }.filter { it.isNotEmpty() && !it.startsWith("#") }
            var n = 0
            for (l in style.layers) {
                val id = l.id
                val off = want.any { id.startsWith(it) }
                if (off && probeHidden.add(id)) {
                    l.setProperties(org.maplibre.android.style.layers.PropertyFactory.visibility("none")); n++
                } else if (!off && probeHidden.remove(id)) {
                    l.setProperties(org.maplibre.android.style.layers.PropertyFactory.visibility("visible")); n++
                }
            }
            synchronized(sums) { sums.clear() }
            main.removeCallbacks(tell)
            main.postDelayed(tell, 4000)
            log("probe [$text] changed=$n")
        }
    }

    fun watch(v: MapView, m: MapLibreMap) {
        if (v === view) return
        view = v
        probeMap = m
        main.removeCallbacks(probe)
        main.post(probe)
        m.addOnCameraMoveListener {
            val now = SystemClock.uptimeMillis()
            // The first move after a frame is the one that asks for the next.
            if (moveAt <= frameAt) moveAt = now
            if (!ticking) {
                ticking = true
                tickAt = now
                Choreographer.getInstance().postFrameCallback(this)
                guard()
            }
        }
        v.addOnWillStartRenderingFrameListener { startAt = SystemClock.uptimeMillis() }
        v.addOnTileActionListener { op, x, y, z, _, _, source ->
            note("${op.name} $source $z/$x/$y")
            count(op.name, source, "$source $z/$x/$y")
        }
        v.addOnGlyphsLoadedListener { _, from, _ -> note("glyphs $from") }
        v.addOnPreCompileShaderListener { _, _, _ -> note("shader") }
    }

    // ── How long tiles take to come and to be laid out ──

    private class Sum { var n = 0; var ms = 0L; var most = 0L }

    private val since = HashMap<String, Long>()
    private val sums = java.util.TreeMap<String, Sum>()

    private fun count(op: String, source: String, tile: String) {
        if (source !in TIMED) return
        val now = SystemClock.uptimeMillis()
        synchronized(sums) {
            val (kind, start) = when (op) {
                "RequestedFromCache", "RequestedFromNetwork", "StartParse" -> {
                    if (since.size > 600) since.clear()
                    since["$op $tile"] = now
                    return
                }
                "LoadFromCache" -> "disk" to "RequestedFromCache"
                "LoadFromNetwork" -> "net" to "RequestedFromNetwork"
                "EndParse" -> "layout" to "StartParse"
                else -> return
            }
            val from = since.remove("$start $tile") ?: return
            if (sums.isEmpty() && probeText.isEmpty()) main.postDelayed(tell, 5000)
            sums.getOrPut("$source $kind") { Sum() }.apply {
                n++
                ms += now - from
                most = maxOf(most, now - from)
            }
        }
    }

    private val tell = Runnable {
        val text = synchronized(sums) {
            sums.entries.joinToString { "${it.key} x${it.value.n} ${it.value.ms / it.value.n}/${it.value.most}ms" }
                .also { sums.clear() }
        }
        log("tiles $text")
    }

    fun drop() {
        view = null
    }

    override fun doFrame(ns: Long) {
        val now = SystemClock.uptimeMillis()
        tickAt = now
        if (now - frameAt < RESTED) Choreographer.getInstance().postFrameCallback(this)
        else ticking = false
    }

    /** Looks at the main thread whenever it does not come back in time. */
    private fun guard() {
        if (watching) return
        watching = true
        Thread({
            var seen = 0L
            while (ticking) {
                Thread.sleep(5)
                val tick = tickAt
                val stuck = SystemClock.uptimeMillis() - tick
                if (stuck < STUCK || seen == tick) continue
                seen = tick
                val stack = Looper.getMainLooper().thread.stackTrace
                    .filterNot { it.className.startsWith("android.os.") }
                    .take(7).joinToString(" < ") {
                        "${it.className.substringAfterLast('.')}.${it.methodName}"
                    }
                note("main ${stuck}ms: $stack")
            }
            watching = false
        }, "map-why").start()
    }

    private fun note(what: String) = synchronized(notes) {
        if (notes.size > 160) notes.removeFirst()
        notes.addLast(Note(SystemClock.uptimeMillis(), what))
    }

    private fun stat(name: String) = Debug.getRuntimeStat(name)?.toLongOrNull() ?: 0L

    fun frame(s: RenderingStats) {
        val now = SystemClock.uptimeMillis()
        val before = frameAt
        val gap = now - before
        if (gap in LATE + 1..RESTED && moveAt > before) {
            val n = stat("art.gc.gc-count")
            val ms = stat("art.gc.gc-time")
            val seen = synchronized(notes) { notes.filter { it.at >= before - 4 }.map { it.what } }
            val stuck = seen.filter { it.startsWith("main") }
            val tiles = (seen - stuck.toSet()).groupingBy { it.substringBeforeLast(' ') }.eachCount()
                .entries.joinToString { "${it.key} x${it.value}" }
            val text = "late ${gap}ms = still ${moveAt - before} + wait ${maxOf(0, startAt - moveAt)}" +
                " + draw ${now - startAt}, encode %.1f".format(Locale.US, s.encodingTime * 1000) +
                " | vtx $vertex>${s.vertexUpdateBytes} tex $texture>${s.textureUpdateBytes}" +
                " made $textures>${s.numCreatedTextures} gc +${n - gcs}/${ms - gcMs}ms" +
                " | $tiles | ${stuck.joinToString()}"
            gcs = n
            gcMs = ms
            synchronized(lines) { if (lines.size < 60) lines.add("@$now $text") }
            main.removeCallbacks(send)
            main.postDelayed(send, 700)
        }
        vertex = s.vertexUpdateBytes
        texture = s.textureUpdateBytes
        textures = s.numCreatedTextures
        frameAt = now
    }

    private val send = Runnable {
        val out = synchronized(lines) { lines.toList().also { lines.clear() } }
        val now = SystemClock.uptimeMillis()
        for (l in out) {
            val at = l.substring(1).substringBefore(' ').toLong()
            log("-${now - at}ms ${l.substringAfter(' ')}")
        }
    }
}
