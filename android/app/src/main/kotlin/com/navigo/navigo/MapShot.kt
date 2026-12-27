package com.navigo.navigo

import android.graphics.Bitmap
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.PixelCopy
import android.view.SurfaceView
import org.maplibre.android.maps.MapView
import java.io.File
import java.nio.ByteBuffer

/** A scaled picture of a map that has a screen layer of its own. */
object MapShot {
    /** With [keep] the picture also stays on disk under that name of its view. */
    fun take(map: MapView?, scale: Double, keep: String?, done: (Map<String, Any>?) -> Unit) {
        val view = map?.renderView as? SurfaceView
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N || view == null ||
            view.width == 0 || !view.holder.surface.isValid
        ) return done(null)
        val w = (view.width * scale).toInt().coerceAtLeast(1)
        val h = (view.height * scale).toInt().coerceAtLeast(1)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        try {
            PixelCopy.request(view, bmp, { code ->
                val out = if (code != PixelCopy.SUCCESS) null else {
                    val buf = ByteBuffer.allocate(bmp.byteCount)
                    bmp.copyPixelsToBuffer(buf)
                    mapOf("w" to w, "h" to h, "px" to buf.array())
                }
                if (out != null && keep != null) {
                    val dir = view.context.cacheDir
                    Thread { save(bmp, dir, keep) }.start()
                } else bmp.recycle()
                done(out)
            }, Handler(Looper.getMainLooper()))
        } catch (_: IllegalArgumentException) {
            // The surface went away in between.
            bmp.recycle()
            done(null)
        }
    }

    @Synchronized
    private fun save(bmp: Bitmap, dir: File, name: String) {
        runCatching {
            val label = File(dir, "last_map.txt")
            label.delete()
            File(dir, "last_map.jpg").outputStream().buffered().use {
                bmp.compress(Bitmap.CompressFormat.JPEG, 90, it)
            }
            label.writeText(name)
        }
        bmp.recycle()
    }
}
