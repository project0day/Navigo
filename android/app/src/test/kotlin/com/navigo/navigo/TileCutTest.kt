package com.navigo.navigo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TileCutTest {
    @Test fun keepsEveryPlaceWhereItWas() {
        val raw = TileNames.unpack(javaClass.getResourceAsStream("/paris14.pbf.gz")!!.readBytes())
        fun line(i: TileNames.Item) = "%s|%s|%s|%d|%.5f|%.5f".format(i.name, i.alt, i.type, i.rank, i.lat, i.lon)
        val before = TileNames.read(raw, 14, 8299, 5636).filter { it.kind == "poi" }.map(::line).sorted()
        val t0 = System.nanoTime()
        val cut = TileCut.cut(raw)
        println("cut ${(System.nanoTime() - t0) / 1_000_000}ms, places ${before.size}, KB ${cut.map { it.size / 1024 }}")
        assertEquals(16, cut.size)
        val after = cut.flatMapIndexed { i, b ->
            TileNames.read(b, 16, 8299 * 4 + i % 4, 5636 * 4 + i / 4)
        }
        assertTrue(after.all { it.kind == "poi" })
        assertEquals(before, after.map(::line).sorted())
        assertTrue(cut.all { it.size < raw.size / 5 })
    }

    @Test fun keepsEveryHouseNumber() {
        val raw = TileNames.unpack(javaClass.getResourceAsStream("/paris14.pbf.gz")!!.readBytes())
        val before = numbers(raw)
        val after = HouseNumbers.cut(raw, null).sumOf { numbers(it) }
        println("house numbers $before -> $after")
        assertTrue(before > 1000)
        assertEquals(before, after)
    }

    @Test fun theRegisterFillsTheGaps() {
        fun load(n: String) = TileNames.unpack(javaClass.getResourceAsStream("/$n")!!.readBytes())
        val map = load("suburb14.pbf.gz")
        val register = load("suburb14ban.pbf.gz")
        val t0 = System.nanoTime()
        val cut = HouseNumbers.cut(map, register)
        val ms = (System.nanoTime() - t0) / 1_000_000
        val before = numbers(map)
        val after = cut.sumOf { numbers(it) }
        println("suburb $before -> $after in ${ms}ms, KB ${cut.sumOf { it.size } / 1024}")
        assertTrue(after > 3000)
        // Every one of them can be read back in its place.
        val back = cut.flatMap { HouseNumbers.read(it, "housenumber", "housenumber", null) }
        assertEquals(after, back.size)
        assertTrue(back.all { it.text.first().isDigit() && !it.text.contains("null") })
    }

    @Test fun oneHouseIsNotNumberedTwice() {
        fun at(x: Double, t: String) = HouseNumbers.Spot(x, 0.5, t)
        val all = HouseNumbers.merge(
            listOf(at(0.1, "12 bis"), at(0.5, "3-5")),
            listOf(at(0.11, "12 bis"), at(0.11, "12"), at(0.3, "12 bis"), at(0.5, "3"), at(0.51, "5"), at(0.6, "5012")),
        )
        assertEquals(listOf("12 bis", "12", "12 bis", "3-5"), all.sortedBy { it.x }.map { it.text })
    }

    /** Points of the house number layer that lie inside the tile. */
    private fun numbers(tile: ByteArray): Int {
        var at = 0
        fun num(b: ByteArray, end: Int): Long {
            var v = 0L
            var s = 0
            while (at < end) {
                val x = b[at++].toInt()
                v = v or ((x and 0x7F).toLong() shl s)
                if (x >= 0) break
                s += 7
            }
            return v
        }
        fun parts(from: Int, end: Int, each: (Int, Int, Int) -> Unit) {
            at = from
            while (at < end) {
                val k = num(tile, end).toInt()
                when (k and 7) {
                    0 -> num(tile, end)
                    1 -> at += 8
                    5 -> at += 4
                    2 -> {
                        val n = num(tile, end).toInt()
                        val start = at
                        at += n
                        val back = at
                        each(k ushr 3, start, start + n)
                        at = back
                    }
                }
            }
        }
        var count = 0
        parts(0, tile.size) { f, a, b ->
            if (f != 3) return@parts
            var name = ""
            var extent = 4096
            val shapes = ArrayList<IntArray>()
            parts(a, b) { g, c, d ->
                when (g) {
                    1 -> name = String(tile, c, d - c)
                    2 -> parts(c, d) { h, e, z -> if (h == 4) shapes.add(intArrayOf(e, z)) }
                }
            }
            if (name != "housenumber") return@parts
            for ((e, z) in shapes) {
                at = e
                val n = (num(tile, z) ushr 3).toInt()
                var x = 0L
                var y = 0L
                repeat(n) {
                    val dx = num(tile, z)
                    val dy = num(tile, z)
                    x += (dx ushr 1) xor -(dx and 1)
                    y += (dy ushr 1) xor -(dy and 1)
                    if (x in 0 until extent && y in 0 until extent) count++
                }
            }
        }
        return count
    }

    @Test fun nothingInNothingOut() {
        assertTrue(TileCut.cut(ByteArray(0)).all { it.isEmpty() })
    }
}
