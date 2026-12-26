package com.navigo.navigo

import kotlin.math.PI
import kotlin.math.asinh
import kotlin.math.atan
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sinh
import kotlin.math.tan

/**
 * Some surveys come as they were shot, under a pale haze. [black] is what the
 * haze makes of black in each channel, [white] the brightest that occurs.
 */
class SatTone(val black: IntArray, val white: Int, val saturation: Float)

/** An open aerial survey of one country. */
class SatSource(
    val id: String,
    val url: String,
    val maxZoom: Int,
    /** Rings of lon, lat pairs. A tile counts when its middle is inside. */
    private val areas: List<DoubleArray>,
    val minZoom: Int = SatPlan.FROM,
    val tone: SatTone? = null,
) {
    fun url(z: Int, x: Int, y: Int) =
        url.replace("{z}", "$z").replace("{x}", "$x").replace("{y}", "$y")

    fun has(lon: Double, lat: Double) = areas.any { a ->
        var inside = false
        var j = a.size - 2
        for (i in a.indices step 2) {
            if ((a[i + 1] > lat) != (a[j + 1] > lat) &&
                lon < (a[j] - a[i]) * (lat - a[i + 1]) / (a[j + 1] - a[i + 1]) + a[i]
            ) inside = !inside
            j = i
        }
        inside
    }
}

/** Which surveys to ask for a tile, the freshest first, and where one ends. */
object SatPlan {
    const val FROM = 13
    const val SIZE = 256

    private fun box(w: Double, s: Double, e: Double, n: Double) =
        doubleArrayOf(w, s, e, s, e, n, w, n)

    private val france = listOf(
        box(-5.3, 41.2, 9.8, 51.2),
        box(55.1, -21.5, 55.95, -20.8),
        box(-61.9, 15.7, -60.9, 16.6),
        box(-61.3, 14.3, -60.7, 14.95),
        box(-54.7, 2.0, -51.5, 6.0),
        box(44.9, -13.1, 45.4, -12.5),
    )

    // Beyond its border this survey answers with coarse pictures.
    private val spain = listOf(
        doubleArrayOf(
            -8.75, 42.15, -9.3, 43.0, -8.0, 43.8, -1.85, 43.36, -1.5, 43.0,
            0.6, 42.65, 1.4, 42.35, 3.1, 42.4, 3.35, 41.9, 0.95, 40.65,
            0.3, 38.7, -0.6, 37.55, -2.1, 36.65, -5.4, 36.0, -6.45, 36.75,
            -7.3, 37.15, -7.3, 37.5, -6.95, 37.9, -6.95, 38.9, -6.9, 39.7,
            -6.8, 40.3, -6.75, 40.9, -6.1, 41.5, -6.5, 42.0, -8.1, 42.15,
        ),
        box(1.1, 38.6, 4.4, 40.2),
        box(-18.3, 27.5, -13.3, 29.5),
    )

    private fun ign(layer: String) =
        "https://data.geopf.fr/wmts?SERVICE=WMTS&VERSION=1.0.0&REQUEST=GetTile" +
            "&LAYER=$layer&STYLE=normal&FORMAT=image/jpeg&TILEMATRIXSET=PM" +
            "&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}"

    private val fresh = SatTone(intArrayOf(22, 32, 37), 226, 1.3f)
    private val usual = SatTone(intArrayOf(19, 26, 32), 228, 1.2f)

    private const val FAR_FROM = 8
    private const val FADE = 0.9

    private val farAreas = france.map {
        doubleArrayOf(it[0] - 1.4, it[1] - 1.4, it[4] + 1.4, it[5] + 1.4)
    }

    /** The same survey seen from afar, whole on both sides of the border. */
    val far = SatSource(
        "fr-far", ign("ORTHOIMAGERY.ORTHOPHOTOS"), FROM - 1,
        farAreas.map { box(it[0], it[1], it[2], it[3]) }, minZoom = FAR_FROM,
    )

    /** Brings its colours close to the pictures taken from planes. */
    val farGain = floatArrayOf(1.06f, 1.08f, 0.94f)
    val farShift = floatArrayOf(8f, -1f, 8f)

    /**
     * How opaque the far view is in each pixel of a tile, 0 to 255: it fades
     * into the world imagery abroad. Null where it does not reach.
     */
    fun farCover(z: Int, x: Int, y: Int, size: Int = SIZE): IntArray? {
        if (z !in far.minZoom..far.maxZoom) return null
        val w = lon(x.toDouble(), z)
        val e = lon(x + 1.0, z)
        val n = lat(y.toDouble(), z)
        val s = lat(y + 1.0, z)
        val near = farAreas.filter { it[0] < e && it[2] > w && it[1] < n && it[3] > s }
        if (near.isEmpty()) return null
        fun ramp(v: Double, from: Double, to: Double) =
            (minOf(v - from, to - v) / FADE).coerceIn(0.0, 1.0)
        val out = IntArray(size * size)
        for (a in near) {
            val cols = DoubleArray(size) { ramp(lon(x + (it + 0.5) / size, z), a[0], a[2]) }
            val rows = DoubleArray(size) { ramp(lat(y + (it + 0.5) / size, z), a[1], a[3]) }
            for (i in out.indices) {
                out[i] = maxOf(out[i], (cols[i % size] * rows[i / size] * 255).toInt())
            }
        }
        return out
    }

    private val sources = listOf(
        SatSource("fr-fine", ign("THR.ORTHOIMAGERY.ORTHOPHOTOS"), 20, france, minZoom = 20, tone = usual),
        SatSource("fr-26", ign("ORTHOIMAGERY.ORTHOPHOTOS.RVB-EXPRESS.2026"), 19, france, tone = fresh),
        SatSource("fr-25", ign("ORTHOIMAGERY.ORTHOPHOTOS.ORTHO-EXPRESS.2025"), 19, france, tone = fresh),
        SatSource("fr", ign("ORTHOIMAGERY.ORTHOPHOTOS"), 19, france, tone = usual),
        SatSource(
            "ch",
            "https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.swissimage/default/current/3857/{z}/{x}/{y}.jpeg",
            20, listOf(box(5.95, 45.8, 10.5, 47.82)),
        ),
        SatSource(
            "nl",
            "https://service.pdok.nl/hwh/luchtfotorgb/wmts/v1_0/Actueel_orthoHR/EPSG:3857/{z}/{x}/{y}.jpeg",
            20, listOf(box(3.3, 50.74, 7.25, 53.6)),
        ),
        SatSource(
            "at",
            "https://mapsneu.wien.gv.at/basemap/bmaporthofoto30cm/normal/google3857/{z}/{y}/{x}.jpeg",
            19, listOf(box(9.5, 46.35, 17.2, 49.05)),
        ),
        SatSource(
            "es",
            "https://www.ign.es/wmts/pnoa-ma?service=WMTS&request=GetTile&version=1.0.0" +
                "&layer=OI.OrthoimageCoverage&style=default&format=image/jpeg" +
                "&tilematrixset=GoogleMapsCompatible&tilematrix={z}&tilerow={y}&tilecol={x}",
            19, spain,
        ),
    )

    fun lon(x: Double, z: Int) = x / (1 shl z) * 360 - 180
    fun lat(y: Double, z: Int) =
        atan(sinh(PI * (1 - 2 * y / (1 shl z)))) * 180 / PI

    fun sources(z: Int, x: Int, y: Int): List<SatSource> {
        val lon = lon(x + 0.5, z)
        val lat = lat(y + 0.5, z)
        return sources.filter { z in it.minZoom..it.maxZoom && it.has(lon, lat) }
    }

    /**
     * Tiles likely to be looked at next: one step closer in the middle of the
     * view, then around it, then one step back. [box] is west, south, east,
     * north. Empty when the view is too wide to guess.
     */
    fun ahead(zoom: Double, box: DoubleArray): List<Triple<Int, Int, Int>> {
        val z = (zoom + 1).roundToInt().coerceIn(3, 20)
        fun x(lon: Double, z: Int) = (lon + 180) / 360 * (1 shl z)
        fun y(lat: Double, z: Int) =
            (1 - asinh(tan(lat * PI / 180)) / PI) / 2 * (1 shl z)
        fun area(z: Int, grow: Double): List<Triple<Int, Int, Int>> {
            val x0 = x(box[0], z)
            val x1 = x(box[2], z)
            val y0 = y(box[3], z)
            val y1 = y(box[1], z)
            val dx = (x1 - x0) * grow
            val dy = (y1 - y0) * grow
            val cx = (x0 + x1) / 2 - 0.5
            val cy = (y0 + y1) / 2 - 0.5
            val last = (1 shl z) - 1
            val out = mutableListOf<Triple<Int, Int, Int>>()
            for (i in floor(x0 - dx).toInt()..floor(x1 + dx).toInt()) {
                for (j in floor(y0 - dy).toInt()..floor(y1 + dy).toInt()) {
                    if (i in 0..last && j in 0..last) out += Triple(z, i, j)
                }
            }
            return out.sortedBy { hypot(it.second - cx, it.third - cy) }
        }

        val now = area(z, 0.0)
        if (now.isEmpty() || now.size > 60) return emptyList()
        val next = if (z < 20) area(z + 1, -0.22).take(40) else emptyList()
        val around = area(z, 0.3).filter { it !in now }.take(30)
        return next + around + area(z - 1, 0.2).take(16)
    }

    /**
     * Surveys end in plain white. Clears that white where it reaches the edge
     * of the tile and returns how many pixels were cleared.
     */
    fun clearEmpty(px: IntArray, size: Int = SIZE): Int {
        fun white(c: Int, min: Int) =
            c shr 16 and 255 >= min && c shr 8 and 255 >= min && c and 255 >= min

        val gone = BooleanArray(px.size)
        val todo = IntArray(px.size)
        var n = 0
        fun seed(i: Int) {
            if (!gone[i] && white(px[i], 254)) {
                gone[i] = true
                todo[n++] = i
            }
        }
        for (i in 0 until size) {
            seed(i)
            seed(i * size)
            seed(i * size + size - 1)
            seed((size - 1) * size + i)
        }
        if (n == 0) return 0
        var at = 0
        fun spread(i: Int) {
            if (!gone[i] && white(px[i], 249)) {
                gone[i] = true
                todo[n++] = i
            }
        }
        while (at < n) {
            val i = todo[at++]
            val x = i % size
            if (x > 0) spread(i - 1)
            if (x < size - 1) spread(i + 1)
            if (i >= size) spread(i - size)
            if (i < size * (size - 1)) spread(i + size)
        }
        // A bright roof on the edge is not the end of the survey.
        if (n < size * 2) return 0
        val core = n
        for (k in 0 until core) {
            val i = todo[k]
            val x = i % size
            val y = i / size
            for (dy in -2..2) for (dx in -2..2) {
                val nx = x + dx
                val ny = y + dy
                if (nx in 0 until size && ny in 0 until size) gone[ny * size + nx] = true
            }
        }
        var cleared = 0
        for (i in px.indices) if (gone[i]) {
            px[i] = 0
            cleared++
        }
        return cleared
    }
}
