package com.navigo.navigo

import org.maplibre.android.maps.MapView

/**
 * The renderer drops images a tile once had to wait for as soon as no tile
 * on screen uses them, and never asks for them again. Ours all stay.
 */
class KeepImages(private val log: (String) -> Unit) : MapView.OnCanRemoveUnusedStyleImageListener {
    private var view: MapView? = null
    private val spared = HashSet<String>()

    fun watch(v: MapView) {
        if (v === view) return
        view?.removeOnCanRemoveUnusedStyleImageListener(this)
        view = v
        spared.clear()
        v.addOnCanRemoveUnusedStyleImageListener(this)
    }

    override fun onCanRemoveUnusedStyleImage(id: String): Boolean {
        val fresh = synchronized(spared) { spared.size < 40 && spared.add(id) }
        if (fresh) view?.post { log("kept image $id") }
        return false
    }
}
