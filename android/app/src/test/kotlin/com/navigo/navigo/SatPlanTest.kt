package com.navigo.navigo

import java.lang.Math.toRadians
import java.util.zip.GZIPInputStream
import kotlin.math.PI
import kotlin.math.asinh
import kotlin.math.tan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SatPlanTest {
    private fun at(lat: Double, lon: Double, z: Int): List<String> {
        val n = 1 shl z
        val x = ((lon + 180) / 360 * n).toInt()
        val y = ((1 - asinh(tan(toRadians(lat))) / PI) / 2 * n).toInt()
        return SatPlan.sources(z, x, y).map { it.id }
    }

    private fun cleared(name: String): Int {
        val rgb = GZIPInputStream(javaClass.getResourceAsStream("/$name.rgb.gz")).readBytes()
        val px = IntArray(256 * 256) { i ->
            fun c(k: Int) = rgb[i * 3 + k].toInt() and 255
            (255 shl 24) or (c(0) shl 16) or (c(1) shl 8) or c(2)
        }
        val n = SatPlan.clearEmpty(px)
        assertEquals(n, px.count { c -> c == 0 })
        return n
    }

    @Test fun freshestFirst() {
        assertEquals(listOf("fr-26", "fr-25", "fr"), at(48.8606, 2.3376, 17))
        assertEquals("fr-fine", at(48.8606, 2.3376, 20).first())
        assertEquals(emptyList<String>(), at(48.8606, 2.3376, 12))
        assertEquals(emptyList<String>(), at(55.7558, 37.6173, 17))
        assertEquals(listOf("es"), at(40.4169, -3.7035, 17))
        assertEquals(emptyList<String>(), at(38.7223, -9.1393, 17))
        assertEquals(listOf("nl"), at(52.3731, 4.8926, 17))
        assertEquals("ch", at(46.948, 7.4474, 17).last())
        assertEquals(listOf("at"), at(48.2085, 16.3721, 17))
    }

    @Test fun farViewFadesAbroad() {
        fun cover(lat: Double, lon: Double, z: Int): IntArray? {
            val n = 1 shl z
            val x = ((lon + 180) / 360 * n).toInt()
            val y = ((1 - asinh(tan(toRadians(lat))) / PI) / 2 * n).toInt()
            return SatPlan.farCover(z, x, y)
        }
        val cities = listOf(
            48.86 to 2.34, 43.6 to 1.44, 47.22 to -1.55, 45.76 to 4.84, 48.11 to -1.68,
            48.58 to 7.75, 50.63 to 3.06, 43.7 to 7.27, 48.39 to -4.49, 41.93 to 8.74,
            -20.88 to 55.45, 16.24 to -61.53, 14.6 to -61.07, 4.92 to -52.31, -12.78 to 45.23,
        )
        for ((lat, lon) in cities) for (z in 10..12) {
            assertTrue("$lat $lon $z", cover(lat, lon, z)!!.all { it == 255 })
        }
        assertEquals(null, cover(48.86, 2.34, 7))
        assertEquals(null, cover(48.86, 2.34, 13))
        assertEquals(null, cover(55.75, 37.62, 11))
        assertEquals(null, cover(37.39, -5.98, 9))
        // Both sides of a tile border match, so no edge is seen.
        for (x in 125..135) {
            val a = SatPlan.farCover(8, x, 86) ?: continue
            val b = SatPlan.farCover(8, x + 1, 86) ?: continue
            for (row in 0 until 256) {
                assertTrue(kotlin.math.abs(a[row * 256 + 255] - b[row * 256]) <= 3)
            }
        }
    }

    @Test fun looksOneStepAhead() {
        val box = doubleArrayOf(4.825, 45.74, 4.845, 45.77)
        val list = SatPlan.ahead(14.0, box)
        assertTrue(list.size in 20..90)
        assertEquals(list.size, list.toSet().size)
        assertEquals(setOf(14, 15, 16), list.map { it.first }.toSet())
        assertEquals(16, list.first().first)
        assertEquals(emptyList<Any>(), SatPlan.ahead(14.0, doubleArrayOf(3.0, 45.0, 5.0, 47.0)))
        assertTrue(SatPlan.ahead(20.5, doubleArrayOf(4.835, 45.76, 4.8352, 45.7603)).all { it.first <= 20 })
    }

    @Test fun onlyTheMissingPartIsCleared() {
        assertEquals(256 * 256, cleared("empty"))
        assertEquals(0, cleared("city"))
        assertEquals(0, cleared("roofs"))
        assertTrue(cleared("edge") in 20_000..50_000)
    }
}
