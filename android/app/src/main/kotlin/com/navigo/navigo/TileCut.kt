package com.navigo.navigo

import java.io.ByteArrayOutputStream

/** Cuts the points of a vector tile into the smaller tiles two levels down. */
object TileCut {
    const val STEPS = 2
    private const val SIDE = 1 shl STEPS
    private val LAYERS = setOf("poi")

    internal class In(val b: ByteArray, var at: Int, val end: Int) {
        val more get() = at < end

        fun num(): Long {
            var v = 0L
            var shift = 0
            while (true) {
                val x = b[at++].toInt()
                v = v or ((x and 0x7F).toLong() shl shift)
                if (x >= 0) return v
                shift += 7
            }
        }

        fun int() = num().toInt()

        fun part(): In {
            val n = int()
            require(n >= 0 && at + n <= end)
            return In(b, at, at + n).also { at += n }
        }

        fun skip(wire: Int) {
            when (wire) {
                0 -> num()
                1 -> at += 8
                2 -> part()
                5 -> at += 4
                else -> error("wire $wire")
            }
        }

        fun text() = String(b, at, end - at, Charsets.UTF_8)
    }

    internal class Out {
        val s = ByteArrayOutputStream()

        fun num(v: Long): Out {
            var n = v
            while (n and 0x7FL.inv() != 0L) {
                s.write((n and 0x7F or 0x80).toInt())
                n = n ushr 7
            }
            s.write(n.toInt())
            return this
        }

        fun num(field: Int, v: Long) = num((field shl 3).toLong()).num(v)

        fun bytes(field: Int, b: ByteArray, from: Int = 0, n: Int = b.size): Out {
            num((field shl 3 or 2).toLong()).num(n.toLong())
            s.write(b, from, n)
            return this
        }

        fun part(field: Int, p: In) = bytes(field, p.b, p.at, p.end - p.at)
    }

    /** Layer of one small tile, with only the words its own points use. */
    private class Piece {
        val features = Out()
        val keys = LinkedHashMap<Int, Int>()
        val values = LinkedHashMap<Int, Int>()
    }

    /** Small tiles row by row; an empty one has no bytes. */
    fun cut(tile: ByteArray): Array<ByteArray> {
        val out = Array(SIDE * SIDE) { Out() }
        val r = In(tile, 0, tile.size)
        while (r.more) {
            val key = r.int()
            if (key == (3 shl 3 or 2)) layer(r.part(), out) else r.skip(key and 7)
        }
        return Array(out.size) { out[it].s.toByteArray() }
    }

    private fun layer(r: In, out: Array<Out>) {
        var name = ""
        var extent = 4096
        val features = ArrayList<In>()
        val keys = ArrayList<In>()
        val values = ArrayList<In>()
        while (r.more) {
            val key = r.int()
            when (key ushr 3) {
                1 -> name = r.part().text()
                2 -> features.add(r.part())
                3 -> keys.add(r.part())
                4 -> values.add(r.part())
                5 -> extent = r.int()
                else -> r.skip(key and 7)
            }
        }
        if (name !in LAYERS) return
        val named = if (name == "poi") keys.indexOfFirst { it.text() == "name" } else -1
        // Nothing without a name is ever drawn.
        if (name == "poi" && named < 0) return
        val pieces = arrayOfNulls<Piece>(out.size)
        for (f in features) feature(f, extent, named, pieces)
        for ((i, p) in pieces.withIndex()) {
            if (p == null) continue
            val l = Out().num(15, 2).bytes(1, name.toByteArray())
            p.features.s.writeTo(l.s)
            for (k in p.keys.keys) l.part(3, keys[k])
            for (v in p.values.keys) l.part(4, values[v])
            l.num(5, extent.toLong())
            out[i].bytes(3, l.s.toByteArray())
        }
    }

    private fun feature(r: In, extent: Int, named: Int, pieces: Array<Piece?>) {
        var id = -1L
        var type = 0
        var tags: In? = null
        var shape: In? = null
        while (r.more) {
            val key = r.int()
            when (key ushr 3) {
                1 -> id = r.num()
                2 -> tags = r.part()
                3 -> type = r.int()
                4 -> shape = r.part()
                else -> r.skip(key and 7)
            }
        }
        val g = shape ?: return
        if (type != 1 || !g.more) return
        val cmd = g.int()
        if (cmd and 7 != 1) return
        val words = ArrayList<Int>()
        while (tags != null && tags.more) words.add(tags.int())
        if (named >= 0 && (words.indices step 2).none { words[it] == named }) return
        var x = 0L
        var y = 0L
        repeat(cmd ushr 3) {
            if (!g.more) return
            x += unzig(g.num())
            y += unzig(g.num())
            // The buffer around the tile belongs to its neighbours.
            if (x >= 0 && y >= 0 && x < extent && y < extent) point(x, y, id, words, extent, pieces)
        }
    }

    private fun point(x: Long, y: Long, id: Long, words: List<Int>, extent: Int, pieces: Array<Piece?>) {
        val cx = x * SIDE / extent
        val cy = y * SIDE / extent
        val at = (cy * SIDE + cx).toInt()
        val p = pieces[at] ?: Piece().also { pieces[at] = it }
        val t = Out()
        for (i in 0 until words.size - 1 step 2) {
            t.num(p.keys.getOrPut(words[i]) { p.keys.size }.toLong())
            t.num(p.values.getOrPut(words[i + 1]) { p.values.size }.toLong())
        }
        val f = Out()
        if (id >= 0) f.num(1, id)
        f.bytes(2, t.s.toByteArray()).num(3, 1)
        f.bytes(
            4, Out().num(9).num(zig(x * SIDE - cx * extent)).num(zig(y * SIDE - cy * extent))
                .s.toByteArray()
        )
        p.features.bytes(2, f.s.toByteArray())
    }

    internal fun unzig(v: Long) = (v ushr 1) xor -(v and 1)
    internal fun zig(v: Long) = (v shl 1) xor (v shr 63)
}
