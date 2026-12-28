package com.navigo.navigo

import kotlin.math.hypot

/**
 * House numbers of a district from two sources: those of the basemap stay
 * where they are, the address register adds the ones it does not have.
 */
object HouseNumbers {
    class Spot(val x: Double, val y: Double, val text: String)

    /** Registers mark lots without a real number from here on. */
    private const val INVENTED = 5000

    /** Farther apart, equal numbers belong to two houses. In tile widths. */
    private const val SAME = 0.045

    private const val EXTENT = 4096
    private const val SIDE = 1 shl TileCut.STEPS

    fun cut(map: ByteArray?, register: ByteArray?): Array<ByteArray> {
        val out = map?.let { read(it, "housenumber", "housenumber", null) } ?: ArrayList()
        val more = register?.let { read(it, "adresses", "numero", "suffixe") }
        return write(if (more == null) out else merge(out, more))
    }

    fun merge(have: List<Spot>, more: List<Spot>): List<Spot> {
        val left = more.filter { s ->
            val n = s.text.takeWhile(Char::isDigit).toIntOrNull()
            n != null && n in 1 until INVENTED
        }.toMutableList()
        val byText = left.groupByTo(HashMap()) { plain(it.text) }
        for (h in have) for (part in h.text.split(',', ';', '-', '/')) {
            val same = byText[plain(part)] ?: continue
            val twin = same.minByOrNull { hypot(it.x - h.x, it.y - h.y) } ?: continue
            if (hypot(twin.x - h.x, twin.y - h.y) < SAME) same.remove(twin)
        }
        return have + byText.values.flatten()
    }

    private fun plain(s: String) = s.lowercase().filter { it.isLetterOrDigit() }
        .replace("quater", "q").replace("bis", "b").replace("ter", "t")

    fun read(tile: ByteArray, layer: String, key: String, extra: String?): ArrayList<Spot> {
        val out = ArrayList<Spot>()
        val r = TileCut.In(tile, 0, tile.size)
        while (r.more) {
            val k = r.int()
            if (k == (3 shl 3 or 2)) layer(r.part(), layer, key, extra, out) else r.skip(k and 7)
        }
        return out
    }

    private fun layer(r: TileCut.In, wanted: String, key: String, extra: String?, out: MutableList<Spot>) {
        var name = ""
        var extent = EXTENT
        val features = ArrayList<TileCut.In>()
        val keys = ArrayList<String>()
        val values = ArrayList<String>()
        while (r.more) {
            val k = r.int()
            when (k ushr 3) {
                1 -> name = r.part().text()
                2 -> features.add(r.part())
                3 -> keys.add(r.part().text())
                4 -> values.add(value(r.part()))
                5 -> extent = r.int()
                else -> r.skip(k and 7)
            }
        }
        if (name != wanted) return
        val main = keys.indexOf(key)
        val side = if (extra == null) -1 else keys.indexOf(extra)
        if (main < 0) return
        for (f in features) {
            var tags: TileCut.In? = null
            var shape: TileCut.In? = null
            var type = 0
            while (f.more) {
                val k = f.int()
                when (k ushr 3) {
                    2 -> tags = f.part()
                    3 -> type = f.int()
                    4 -> shape = f.part()
                    else -> f.skip(k and 7)
                }
            }
            val t = tags ?: continue
            val g = shape ?: continue
            if (type != 1 || !g.more) continue
            var text = ""
            var tail = ""
            while (t.more) {
                val k = t.int()
                if (!t.more) break
                val v = values.getOrNull(t.int()) ?: continue
                if (k == main) text = v else if (k == side) tail = v
            }
            if (text.isEmpty()) continue
            if (tail.isNotEmpty()) text = if (tail.length > 1) "$text $tail" else text + tail.uppercase()
            val cmd = g.int()
            if (cmd and 7 != 1) continue
            var x = 0L
            var y = 0L
            for (i in 0 until (cmd ushr 3)) {
                if (!g.more) break
                x += TileCut.unzig(g.num())
                y += TileCut.unzig(g.num())
                if (x in 0 until extent && y in 0 until extent) {
                    out.add(Spot(x.toDouble() / extent, y.toDouble() / extent, text))
                }
            }
        }
    }

    private fun value(r: TileCut.In): String {
        while (r.more) {
            val k = r.int()
            when (k ushr 3) {
                1 -> return r.part().text()
                4, 5 -> return r.num().toString()
                6 -> return TileCut.unzig(r.num()).toString()
                else -> r.skip(k and 7)
            }
        }
        return ""
    }

    private fun write(all: List<Spot>): Array<ByteArray> {
        val cells = Array(SIDE * SIDE) { ArrayList<Spot>() }
        for (s in all) cells[(s.y * SIDE).toInt() * SIDE + (s.x * SIDE).toInt()].add(s)
        return Array(cells.size) { i -> if (cells[i].isEmpty()) ByteArray(0) else piece(cells[i], i) }
    }

    private fun piece(spots: List<Spot>, at: Int): ByteArray {
        val words = LinkedHashMap<String, Int>()
        val l = TileCut.Out().num(15, 2).bytes(1, "housenumber".toByteArray())
        for (s in spots) {
            val v = words.getOrPut(s.text) { words.size }
            val x = ((s.x * SIDE - at % SIDE) * EXTENT).toLong()
            val y = ((s.y * SIDE - at / SIDE) * EXTENT).toLong()
            l.bytes(
                2, TileCut.Out()
                    .bytes(2, TileCut.Out().num(0).num(v.toLong()).s.toByteArray())
                    .num(3, 1)
                    .bytes(4, TileCut.Out().num(9).num(TileCut.zig(x)).num(TileCut.zig(y)).s.toByteArray())
                    .s.toByteArray()
            )
        }
        l.bytes(3, "housenumber".toByteArray())
        for (w in words.keys) l.bytes(4, TileCut.Out().bytes(1, w.toByteArray()).s.toByteArray())
        l.num(5, EXTENT.toLong())
        return TileCut.Out().bytes(3, l.s.toByteArray()).s.toByteArray()
    }
}
