package com.navigo.navigo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TileNamesTest {
    @Test fun readsStreetsAndPlaces() {
        val raw = javaClass.getResourceAsStream("/paris14.pbf.gz")!!.readBytes()
        val all = TileNames.read(raw, 14, 8299, 5636)
        assertTrue("${all.size}", all.size > 500)
        assertTrue(all.all { it.lat in 48.84..48.88 && it.lon in 2.34..2.38 })
        assertTrue(all.any { it.kind == "street" && it.name == "Rue de Rivoli" })
        assertTrue(all.any { it.kind == "poi" && it.type.isNotEmpty() })
    }

    @Test fun foldsText() {
        assertEquals("cafe de l opera", PlaceIndex.plain("Café de l'Opéra"))
        assertEquals("тверская", PlaceIndex.plain("Тверская"))
        assertEquals("munchner strasse", PlaceIndex.plain("Münchner Straße"))
    }
}
