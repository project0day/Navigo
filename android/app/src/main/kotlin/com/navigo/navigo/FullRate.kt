package com.navigo.navigo

import android.os.Build
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import org.maplibre.android.maps.MapView

/**
 * Asks for the fastest display rate for a map with a layer of its own, which
 * moves while the rest of the window stands still.
 */
object FullRate : SurfaceHolder.Callback {
    private var rate = 0f

    fun keep(map: MapView) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val view = map.renderView as? SurfaceView ?: return
        rate = view.display?.supportedModes?.maxOfOrNull { it.refreshRate } ?: return
        view.holder.removeCallback(this)
        view.holder.addCallback(this)
        ask(view.holder)
    }

    private fun ask(h: SurfaceHolder) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || rate <= 0f) return
        val s = h.surface ?: return
        if (s.isValid) runCatching { s.setFrameRate(rate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT) }
    }

    override fun surfaceCreated(h: SurfaceHolder) = ask(h)
    override fun surfaceChanged(h: SurfaceHolder, f: Int, w: Int, t: Int) = ask(h)
    override fun surfaceDestroyed(h: SurfaceHolder) = Unit
}
