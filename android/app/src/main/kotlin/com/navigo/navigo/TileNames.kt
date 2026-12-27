package com.navigo.navigo

import java.io.ByteArrayInputStream
import java.util.zip.GZIPInputStream
import java.util.zip.InflaterInputStream
import kotlin.math.atan
import kotlin.math.sinh

/** Reads the names out of a vector tile of the OpenMapTiles schema. */
object TileNames {
    class Item(
        val name: String,
        val alt: String,
        val kind: String,
        val type: String,
        val rank: Int,
        val lat: Double,
        val lon: Double,
    )

    private class Reader(val b: ByteArray, var at: Int, val end: Int) {
        val more get() = at < end

        fun varint(): Long {
            var v = 0L
            var shift = 0
            while (true) {
                val x = b[at++].toInt()
                v = v or ((x and 0x7F).toLong() shl shift)
                if (x >= 0) return v
                shift += 7
            }
        }

        fun part(): Reader {
            val n = varint().toInt()
            return Reader(b, at, at + n).also { at += n }
        }

        fun text(): String {
            val n = varint().toInt()
            return String(b, at, n, Charsets.UTF_8).also { at += n }
        }

        fun skip(wire: Int) {
            when (wire) {
                0 -> varint()
                1 -> at += 8
                2 -> at += varint().toInt().let { it }.also { require(it >= 0) }
                5 -> at += 4
                else -> error("wire $wire")
            }
        }
    }

    /** The database keeps tiles deflated, servers send them gzipped. */
    fun unpack(raw: ByteArray): ByteArray {
        if (raw.size < 2) return raw
        val a = raw[0].toInt() and 0xFF
        val b = raw[1].toInt() and 0xFF
        val s = when {
            a == 0x1F && b == 0x8B -> GZIPInputStream(ByteArrayInputStream(raw))
            a == 0x78 && (a * 256 + b) % 31 == 0 -> InflaterInputStream(ByteArrayInputStream(raw))
            else -> return raw
        }
        return unpack(s.use { it.readBytes() })
    }

    fun read(raw: ByteArray, z: Int, x: Int, y: Int): List<Item> {
        val data = unpack(raw)
        val out = ArrayList<Item>()
        val tile = Reader(data, 0, data.size)
        while (tile.more) {
            val key = tile.varint().toInt()
            if (key ushr 3 == 3 && key and 7 == 2) layer(tile.part(), z, x, y, out)
            else tile.skip(key and 7)
        }
        return out
    }

    private fun layer(r: Reader, z: Int, x: Int, y: Int, out: MutableList<Item>) {
        var name = ""
        var extent = 4096
        val features = ArrayList<Reader>()
        val keys = ArrayList<String>()
        val values = ArrayList<Any?>()
        while (r.more) {
            val key = r.varint().toInt()
            when (key ushr 3) {
                1 -> name = r.text()
                2 -> features.add(r.part())
                3 -> keys.add(r.text())
                4 -> values.add(value(r.part()))
                5 -> extent = r.varint().toInt()
                else -> r.skip(key and 7)
            }
        }
        val kind = when (name) {
            "poi", "aerodrome_label" -> "poi"
            "transportation_name" -> "street"
            "place" -> "town"
            else -> return
        }
        for (f in features) feature(f, kind, keys, values, extent, z, x, y)?.let(out::add)
    }

    private fun value(r: Reader): Any? {
        var v: Any? = null
        while (r.more) {
            val key = r.varint().toInt()
            when (key ushr 3) {
                1 -> v = r.text()
                4, 5 -> v = r.varint()
                6 -> v = r.varint().let { (it ushr 1) xor -(it and 1) }
                else -> r.skip(key and 7)
            }
        }
        return v
    }

    private fun feature(
        r: Reader, kind: String, keys: List<String>, values: List<Any?>,
        extent: Int, z: Int, x: Int, y: Int,
    ): Item? {
        var name = ""
        var type = ""
        var sub = ""
        var rank = 99
        val alt = LinkedHashSet<String>()
        var geometry: Reader? = null
        while (r.more) {
            val key = r.varint().toInt()
            when (key ushr 3) {
                2 -> {
                    val t = r.part()
                    while (t.more) {
                        val k = keys.getOrNull(t.varint().toInt())
                        val v = values.getOrNull(t.varint().toInt())
                        when (k) {
                            "name" -> name = v as? String ?: ""
                            "name:en", "name:ru", "name_en", "name:latin", "name:fr", "name:de" ->
                                (v as? String)?.let(alt::add)
                            "class" -> type = v as? String ?: ""
                            "subclass" -> sub = v as? String ?: ""
                            "rank" -> rank = (v as? Long)?.toInt() ?: 99
                        }
                    }
                }
                4 -> geometry = r.part()
                else -> r.skip(key and 7)
            }
        }
        if (name.isBlank()) return null
        val (px, py) = middle(geometry ?: return null) ?: return null
        // The buffer around the tile belongs to its neighbours.
        if (px < 0 || py < 0 || px >= extent || py >= extent) return null
        val n = (1 shl z).toDouble()
        val lon = (x + px / extent.toDouble()) / n * 360 - 180
        val lat = Math.toDegrees(atan(sinh(Math.PI * (1 - 2 * (y + py / extent.toDouble()) / n))))
        alt.remove(name)
        if (kind == "poi" && type.isEmpty()) type = "airport"
        return Item(name, alt.joinToString(" "), kind, sub.ifEmpty { type }, rank, lat, lon)
    }

    /** The middle corner of the first line, or the point itself. */
    private fun middle(g: Reader): Pair<Int, Int>? {
        val pts = ArrayList<Pair<Int, Int>>()
        var x = 0
        var y = 0
        while (g.more) {
            val c = g.varint().toInt()
            val id = c and 7
            if (id == 7) continue
            if (id == 1 && pts.isNotEmpty()) break
            repeat(c ushr 3) {
                val a = g.varint().toInt()
                val b = g.varint().toInt()
                x += (a ushr 1) xor -(a and 1)
                y += (b ushr 1) xor -(b and 1)
                pts.add(x to y)
            }
        }
        return pts.getOrNull(pts.size / 2)
    }
}
