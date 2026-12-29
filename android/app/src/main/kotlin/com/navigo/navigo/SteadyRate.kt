package com.navigo.navigo

import android.app.Activity
import android.os.Build
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import kotlin.math.abs

/**
 * Keeps the display at one rate. Left alone it goes up at a touch and down
 * once the finger lifts, and the map jerks at the change.
 */
object SteadyRate : SurfaceHolder.Callback {
    private const val WANTED = 60f
    private var rate = WANTED
    private var on: SurfaceHolder? = null

    fun apply(a: Activity) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val now = a.display?.mode ?: return
        val mode = a.display?.supportedModes
            ?.filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
            ?.minByOrNull { abs(it.refreshRate - WANTED) } ?: return
        rate = mode.refreshRate
        val w = a.window
        w.attributes = w.attributes.apply { preferredDisplayModeId = mode.modeId }
        if (Build.VERSION.SDK_INT >= 35) {
            w.setFrameRateBoostOnTouchEnabled(false)
            w.setFrameRatePowerSavingsBalanced(false)
        }
        w.decorView.post {
            val view = surfaceIn(w.decorView) ?: return@post
            on?.removeCallback(this)
            on = view.holder.also { it.addCallback(this) }
            ask(view.holder)
        }
    }

    /** Pages over the map: the phone picks the rate itself. */
    fun free(a: Activity) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val w = a.window
        w.attributes = w.attributes.apply { preferredDisplayModeId = 0 }
        if (Build.VERSION.SDK_INT >= 35) {
            w.setFrameRateBoostOnTouchEnabled(true)
            w.setFrameRatePowerSavingsBalanced(true)
        }
        on?.let { h ->
            if (h.surface.isValid) {
                runCatching { h.surface.setFrameRate(0f, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT) }
            }
        }
        on?.removeCallback(this)
        on = null
    }

    fun drop() {
        on?.removeCallback(this)
        on = null
    }

    private fun surfaceIn(v: View): SurfaceView? = when (v) {
        is SurfaceView -> v
        is ViewGroup -> (0 until v.childCount).firstNotNullOfOrNull { surfaceIn(v.getChildAt(it)) }
        else -> null
    }

    private fun ask(h: SurfaceHolder) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || !h.surface.isValid) return
        runCatching { h.surface.setFrameRate(rate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT) }
    }

    override fun surfaceCreated(h: SurfaceHolder) = ask(h)
    override fun surfaceChanged(h: SurfaceHolder, f: Int, w: Int, t: Int) = ask(h)
    override fun surfaceDestroyed(h: SurfaceHolder) = Unit
}
