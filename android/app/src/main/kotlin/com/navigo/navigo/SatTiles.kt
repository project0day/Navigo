package com.navigo.navigo

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.net.ConnectivityManager
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.SystemClock
import android.util.Log
import android.util.LruCache
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import okhttp3.Cache
import okhttp3.CacheControl
import okhttp3.Dispatcher
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.maplibre.android.MapLibre
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.module.http.HttpRequestUtil
import org.maplibre.android.offline.OfflineManager

/**
 * Answers the map's requests for satellite tiles with the best picture there
 * is: national aerial surveys where they reach, the world imagery elsewhere.
 */
class SatTiles private constructor(private val app: Context) : Interceptor {

    companion object {
        private const val WORLD =
            "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile"
        private const val WORLD_MAX = 19

        /** The world imagery says "no data here" with one and the same picture. */
        private const val NO_DATA_BYTES = 2521

        /** Whether a survey reaches a place is asked once, on this zoom. */
        private const val PROBE = 14

        /** Map tiles seen before; the map's own limit is 50 MB. */
        private const val KEPT_BYTES = 600L * 1024 * 1024
        private const val REACH_DAYS = 14

        private var one: SatTiles? = null

        fun watch(map: MapLibreMap) {
            one?.follow(map)
        }

        /** Without it the map still shows the world imagery. */
        fun install(context: Context) {
            try {
                // The map's network code reads the app's name from here.
                MapLibre.getInstance(context)
                val tiles = SatTiles(context.applicationContext)
                one = tiles
                HttpRequestUtil.setOkHttpClient(
                    OkHttpClient.Builder()
                        .dispatcher(Dispatcher().apply { maxRequestsPerHost = 20 })
                        // A stalled tile would leave its square empty for a minute.
                        .connectTimeout(8, TimeUnit.SECONDS)
                        .readTimeout(10, TimeUnit.SECONDS)
                        .callTimeout(20, TimeUnit.SECONDS)
                        .addInterceptor(tiles)
                        .addInterceptor(CityTiles(context.applicationContext))
                        .addInterceptor(NearTiles.make(context))
                        .build()
                )
            } catch (e: Throwable) {
                Log.e("SatTiles", "not installed", e)
            }
            try {
                OfflineManager.getInstance(context).setMaximumAmbientCacheSize(
                    KEPT_BYTES,
                    object : OfflineManager.FileSourceCallback {
                        override fun onSuccess() {}
                        override fun onError(message: String) {
                            Log.w("SatTiles", "cache size: $message")
                        }
                    },
                )
            } catch (e: Throwable) {
                Log.e("SatTiles", "cache size", e)
            }
        }
    }

    private val cache = app.cacheDir

    /** Survey tiles as they came: other zooms are built from them again. */
    private val web = OkHttpClient.Builder()
        .cache(Cache(File(cache, "sat_web"), 150L * 1024 * 1024))
        .addNetworkInterceptor { chain ->
            val res = chain.proceed(chain.request())
            val days = if (res.isSuccessful) 30 else if (res.code == 404) 7 else 0
            if (days == 0) res
            else res.newBuilder()
                .removeHeader("Pragma")
                .removeHeader("Expires")
                .removeHeader("Vary")
                .header("Cache-Control", "public, max-age=${days * 86_400}")
                .build()
        }
        .connectTimeout(6, TimeUnit.SECONDS)
        .readTimeout(8, TimeUnit.SECONDS)
        .callTimeout(10, TimeUnit.SECONDS)
        .build()

    private class Tile(val bytes: ByteArray, val whole: Boolean)

    private val reach = ConcurrentHashMap<String, Boolean>()
    private val reachFile = File(cache, "sat_reach")

    init {
        try {
            val born = File(cache, "sat_reach_born")
            if (!born.exists() ||
                System.currentTimeMillis() - born.lastModified() > REACH_DAYS * 86_400_000L
            ) {
                reachFile.delete()
                born.writeText("")
            } else if (reachFile.exists()) reachFile.forEachLine {
                val p = it.split(' ')
                if (p.size == 2) reach[p[0]] = p[1] == "1"
            }
        } catch (e: Exception) {
            Log.w("SatTiles", "reach", e)
        }
    }

    private fun learn(key: String, yes: Boolean) {
        if (reach.put(key, yes) != null) return
        try {
            synchronized(reachFile) { reachFile.appendText("$key ${if (yes) 1 else 0}\n") }
        } catch (_: IOException) {
        }
    }

    private val recent = object : LruCache<String, Tile>(24 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Tile) = value.bytes.size
    }

    override fun intercept(chain: Interceptor.Chain): Response {
        val req = chain.request()
        if (req.url.queryParameter("best") == null) return chain.proceed(req)
        val p = req.url.pathSegments.takeLast(3).map { it.toIntOrNull() }
        val z = p[0]
        val y = p[1]
        val x = p[2]
        if (z == null || x == null || y == null) return chain.proceed(req)
        val tile = try {
            best(z, x, y) { chain.call().isCanceled() }
                .also { served.put("$z/$x/$y", true) }
        } catch (e: IOException) {
            if (chain.call().isCanceled()) throw e
            // The map gives up for good on any other kind of failure.
            throw InterruptedIOException("$e").apply { initCause(e) }
        } catch (e: Exception) {
            Log.w("SatTiles", "$z/$x/$y", e)
            null
        } ?: return chain.proceed(req)
        return Response.Builder()
            .request(req)
            .protocol(Protocol.HTTP_1_1)
            .code(200)
            .message("OK")
            .header("Cache-Control", "public, max-age=${if (tile.whole) 2_592_000 else 600}")
            .body(tile.bytes.toResponseBody("image/jpeg".toMediaType()))
            .build()
    }

    private fun best(z: Int, x: Int, y: Int, gone: () -> Boolean): Tile? {
        val key = "$z/$x/$y"
        recent.get(key)?.let { return it }
        var whole = true
        var top: Bitmap? = farView(z, x, y)
        if (top != null && !top.hasAlpha()) return keep(key, Tile(jpeg(top), true))
        for (s in SatPlan.sources(z, x, y)) {
            if (gone()) throw IOException("Canceled")
            if (isDown(s)) {
                whole = false
                continue
            }
            val shot = survey(s, z, x, y) ?: continue
            if (!shot.whole) whole = false
            val bytes = shot.bytes
            val raw = decode(bytes) ?: continue
            val holes = clear(raw)
            if (holes == 0 && top == null && s.tone == null) {
                return keep(key, Tile(bytes, whole))
            }
            if (holes == raw.width * raw.height) continue
            val bmp = if (s.tone == null) raw else toned(raw, s.tone)
            if (top == null) top = bmp else under(top, bmp)
            if (holes == 0) return keep(key, Tile(jpeg(top), whole))
        }
        if (top == null && z > WORLD_MAX) return quarter(z, x, y, gone)?.let { keep(key, it) }
        val base = world(z, x, y)
        if (base == null) {
            val up = if (z > 1) quarter(z, x, y, gone) else null
            if (top == null) return up?.let { keep(key, it) }
            up?.let { u -> decode(u.bytes)?.let { under(top, it) } }
            return keep(key, Tile(jpeg(top), whole))
        }
        if (top == null) return keep(key, Tile(base, whole))
        decode(base)?.let { under(top, it) }
        return keep(key, Tile(jpeg(top), whole))
    }

    // ── Tiles fetched before they are asked for ──

    /** Asked for by the map or fetched ahead in this session. */
    private val served = LruCache<String, Boolean>(20_000)
    private val turn = AtomicInteger()
    private val main = Handler(Looper.getMainLooper())
    private val quiet = Executors.newFixedThreadPool(3) { job ->
        Thread({
            Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
            job.run()
        }, "sat-ahead")
    }

    private fun follow(map: MapLibreMap) {
        map.addOnCameraMoveListener { turn.incrementAndGet() }
        map.addOnCameraIdleListener {
            val mine = turn.incrementAndGet()
            main.postDelayed({ if (turn.get() == mine) ahead(map, mine) }, 600)
        }
    }

    /** Only while the map rests, and never on paid traffic. */
    private fun ahead(map: MapLibreMap, mine: Int) {
        try {
            if (map.style?.getLayer("sat-near") == null) return
            val net = app.getSystemService(ConnectivityManager::class.java)
            if (net == null || net.isActiveNetworkMetered) return
            val b = map.projection.visibleRegion.latLngBounds
            val box = doubleArrayOf(
                b.longitudeWest, b.latitudeSouth, b.longitudeEast, b.latitudeNorth,
            )
            for ((z, x, y) in SatPlan.ahead(map.cameraPosition.zoom, box)) {
                val key = "$z/$x/$y"
                if (served.get(key) != null) continue
                quiet.execute {
                    if (turn.get() != mine || served.get(key) != null) return@execute
                    try {
                        if (best(z, x, y) { turn.get() != mine } != null) {
                            served.put(key, true)
                        }
                    } catch (_: Exception) {
                    }
                }
            }
        } catch (e: Exception) {
            Log.w("SatTiles", "ahead", e)
        }
    }

    private fun keep(key: String, t: Tile) =
        t.also { if (it.whole) recent.put(key, it) }

    /** Has alpha where the world imagery has to show through. */
    private fun farView(z: Int, x: Int, y: Int): Bitmap? {
        val cover = SatPlan.farCover(z, x, y) ?: return null
        val raw = decode(survey(SatPlan.far, z, x, y)?.bytes ?: return null) ?: return null
        if (raw.width != SatPlan.SIZE || raw.height != SatPlan.SIZE) return null
        val m = FloatArray(20)
        for (c in 0..2) {
            m[c * 6] = SatPlan.farGain[c]
            m[c * 5 + 4] = SatPlan.farShift[c]
        }
        m[18] = 1f
        val b = painted(raw, ColorMatrix(m))
        b.setHasAlpha(false)
        if (cover.all { it == 255 }) return b
        val px = IntArray(cover.size)
        b.getPixels(px, 0, b.width, 0, 0, b.width, b.height)
        for (i in px.indices) px[i] = (px[i] and 0xFFFFFF) or (cover[i] shl 24)
        b.setHasAlpha(true)
        b.setPixels(px, 0, b.width, 0, 0, b.width, b.height)
        return b
    }

    private val failures = ConcurrentHashMap<String, Int>()
    private val downUntil = ConcurrentHashMap<String, Long>()

    private fun host(s: SatSource) = s.url.substringAfter("//").substringBefore('/')

    private fun isDown(s: SatSource) =
        (downUntil[host(s)] ?: 0) > SystemClock.elapsedRealtime()

    /**
     * Null when the survey has nothing here. A failed request is an error and
     * the map asks again: another survey in its place would show as a patch.
     * Only a server that keeps failing is left out for a while.
     */
    private fun survey(s: SatSource, z: Int, x: Int, y: Int): Tile? {
        val host = host(s)
        var tries = 0
        while (true) {
            try {
                val bytes = if (reaches(s, z, x, y)) picture(s, z, x, y) else null
                failures.remove(host)
                if (bytes != null) return Tile(bytes, true)
                if (z <= PROBE || z <= s.minZoom || !reaches(s, z, x, y)) return null
                // A gap inside the survey: its own tile above, enlarged.
                Log.w("SatTiles", "${s.id} $z/$x/$y missing")
                return survey(s, z - 1, x shr 1, y shr 1)
                    ?.let { enlarge(it.bytes, x, y) }
                    ?.let { Tile(it, false) }
            } catch (e: IOException) {
                val n = (failures[host] ?: 0) + 1
                failures[host] = n
                Log.w("SatTiles", "${s.id} $z/$x/$y $e")
                if (n >= 24) {
                    failures.remove(host)
                    downUntil[host] = SystemClock.elapsedRealtime() + 120_000
                }
                if (++tries >= 3) throw e
                Thread.sleep(250L * tries)
            }
        }
    }

    private fun toned(b: Bitmap, t: SatTone): Bitmap {
        val m = FloatArray(20)
        for (c in 0..2) {
            val k = 244f / (t.white - t.black[c])
            m[c * 6] = k
            m[c * 5 + 4] = 6 - t.black[c] * k
        }
        m[18] = 1f
        val matrix = ColorMatrix(m)
        matrix.postConcat(ColorMatrix().apply { setSaturation(t.saturation) })
        return painted(b, matrix)
    }

    private fun painted(b: Bitmap, m: ColorMatrix): Bitmap {
        val out = Bitmap.createBitmap(b.width, b.height, Bitmap.Config.ARGB_8888)
        Canvas(out).drawBitmap(
            b, 0f, 0f, Paint().apply { colorFilter = ColorMatrixColorFilter(m) },
        )
        return out
    }

    private fun reaches(s: SatSource, z: Int, x: Int, y: Int): Boolean {
        if (z <= PROBE) return true
        val d = z - PROBE
        val key = "${s.id}/${x shr d}/${y shr d}"
        reach[key]?.let { return it }
        val bytes = picture(s, PROBE, x shr d, y shr d)
        val yes = bytes != null &&
            decode(bytes)?.let { clear(it) < it.width * it.height } == true
        learn(key, yes)
        return yes
    }

    /**
     * A tile missing where there should be one is asked for twice, a broken
     * one is an error.
     */
    private fun picture(s: SatSource, z: Int, x: Int, y: Int): ByteArray? {
        val url = s.url(z, x, y)
        val expected = z > PROBE || s.id == "fr"
        var bytes = get(url) ?: (if (expected) get(url, true) else null) ?: return null
        if (!isPicture(bytes)) bytes = get(url, true) ?: return null
        if (!isPicture(bytes)) throw IOException("not a picture, ${bytes.size} bytes")
        return bytes
    }

    private fun isPicture(b: ByteArray): Boolean {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(b, 0, b.size, o)
        return o.outWidth > 0
    }

    /** Null when the server has no such tile. */
    private fun get(url: String, again: Boolean = false): ByteArray? =
        web.newCall(
            Request.Builder().url(url).apply {
                if (again) cacheControl(CacheControl.FORCE_NETWORK)
            }.build()
        ).execute().use {
            when {
                it.isSuccessful -> it.body.bytes()
                it.code == 404 || it.code == 400 || it.code == 204 -> null
                else -> throw IOException("${it.code}")
            }
        }

    private fun world(z: Int, x: Int, y: Int): ByteArray? =
        if (z > WORLD_MAX) null
        else get("$WORLD/$z/$y/$x")?.takeIf { it.size != NO_DATA_BYTES }

    /** The part of the tile above, enlarged. */
    private fun quarter(z: Int, x: Int, y: Int, gone: () -> Boolean): Tile? {
        val up = best(z - 1, x shr 1, y shr 1, gone) ?: return null
        return enlarge(up.bytes, x, y)?.let { Tile(it, up.whole) }
    }

    private fun enlarge(up: ByteArray, x: Int, y: Int): ByteArray? {
        val src = BitmapFactory.decodeByteArray(up, 0, up.size) ?: return null
        val w = src.width / 2
        val h = src.height / 2
        val out = Bitmap.createBitmap(SatPlan.SIZE, SatPlan.SIZE, Bitmap.Config.ARGB_8888)
        val left = (x and 1) * w
        val high = (y and 1) * h
        Canvas(out).drawBitmap(
            src,
            Rect(left, high, left + w, high + h),
            Rect(0, 0, SatPlan.SIZE, SatPlan.SIZE),
            Paint(Paint.FILTER_BITMAP_FLAG),
        )
        return jpeg(out)
    }

    private fun decode(b: ByteArray): Bitmap? = BitmapFactory.decodeByteArray(
        b, 0, b.size,
        BitmapFactory.Options().apply {
            inMutable = true
            inPreferredConfig = Bitmap.Config.ARGB_8888
        },
    )

    private fun clear(b: Bitmap): Int {
        if (b.width != b.height) return 0
        val px = IntArray(b.width * b.height)
        b.getPixels(px, 0, b.width, 0, 0, b.width, b.height)
        val n = SatPlan.clearEmpty(px, b.width)
        if (n > 0) {
            b.setHasAlpha(true)
            b.setPixels(px, 0, b.width, 0, 0, b.width, b.height)
        }
        return n
    }

    private fun under(top: Bitmap, below: Bitmap) = Canvas(top).drawBitmap(
        below, null, Rect(0, 0, top.width, top.height),
        Paint(Paint.FILTER_BITMAP_FLAG).apply {
            xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_OVER)
        },
    )

    private fun jpeg(b: Bitmap): ByteArray = ByteArrayOutputStream(24_000).also {
        b.compress(Bitmap.CompressFormat.JPEG, 92, it)
    }.toByteArray()
}
