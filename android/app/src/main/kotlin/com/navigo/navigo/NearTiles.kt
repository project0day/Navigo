package com.navigo.navigo

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.net.ConnectivityManager
import android.net.Network
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.util.LruCache
import okhttp3.Cache
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.storage.FileSource
import org.maplibre.android.style.layers.PropertyFactory
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.PI
import kotlin.math.atan
import kotlin.math.sinh

/**
 * The basemap has no tiles closer than [PARENT], so a street holds the places
 * of a whole district. This serves them in tiles of a sixteenth of that.
 */
class NearTiles private constructor(private val app: Context) : Interceptor {

    companion object {
        private const val HOST = "near.invalid"
        private const val HOMES = "homes.invalid"

        /** The national address register: every house of France. */
        private const val REGISTER = "https://plateforme.adresse.data.gouv.fr/tiles/ban"

        /** West, south, east, north of where it reaches. */
        private val REACH = listOf(
            doubleArrayOf(-5.3, 41.2, 9.8, 51.2),
            doubleArrayOf(-63.3, 14.3, -60.7, 18.2),
            doubleArrayOf(-54.7, 2.0, -51.5, 5.9),
            doubleArrayOf(55.1, -21.5, 55.9, -20.8),
            doubleArrayOf(44.9, -13.1, 45.4, -12.5),
        )
        private const val PARENT = 14
        private const val TAG = "NearTiles"

        /** How long the map gets to ask for the district itself. */
        private const val PATIENCE = 1500L
        private const val LOOK_AGAIN = 60_000L
        private val BASE = Regex("^(https://tiles\\.openfreemap\\.org/planet/.+)/(\\d+)/(\\d+)/(\\d+)\\.pbf$")
        private val LAYERS = listOf("poi-minor", "poi-regular", "house-number")
        private val TYPE = "application/x-protobuf".toMediaType()

        private var one: NearTiles? = null

        fun make(context: Context) = NearTiles(context.applicationContext).also { one = it }

        fun watch(map: MapLibreMap) {
            one?.follow(map)
        }
    }

    private class Cut(val tiles: Array<ByteArray>)

    /** District tiles as they passed by. */
    private val whole = object : LruCache<String, ByteArray>(20 * 1024 * 1024) {
        override fun sizeOf(key: String, value: ByteArray) = value.size
    }
    private val cuts = object : LruCache<String, Cut>(16 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Cut) = value.tiles.sumOf { it.size } + 64
    }
    private val homes = object : LruCache<String, Cut>(6 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Cut) = value.tiles.sumOf { it.size } + 64
    }

    private val web by lazy {
        OkHttpClient.Builder()
            .cache(Cache(File(app.cacheDir, "homes_web"), 80L * 1024 * 1024))
            .addNetworkInterceptor { chain ->
                val res = chain.proceed(chain.request())
                if (!res.isSuccessful) res else res.newBuilder()
                    .removeHeader("Pragma").removeHeader("Expires").removeHeader("Vary")
                    .header("Cache-Control", "public, max-age=${30 * 86_400}")
                    .build()
            }
            .callTimeout(7, TimeUnit.SECONDS)
            .build()
    }
    private val coming = ConcurrentHashMap<String, CountDownLatch>()
    private val locks = Array(32) { Any() }
    @Volatile private var base: String? = null
    @Volatile private var kept: List<String> = emptyList()

    override fun intercept(chain: Interceptor.Chain): Response {
        val req = chain.request()
        if (req.url.host == HOST) return near(chain, req)
        if (req.url.host == HOMES) return near(chain, req, true)
        val m = BASE.matchEntire(req.url.toString()) ?: return chain.proceed(req)
        base = m.groupValues[1]
        if (m.groupValues[2].toInt() != PARENT) return chain.proceed(req)
        val key = "${m.groupValues[3]}/${m.groupValues[4]}"
        val latch = CountDownLatch(1)
        coming[key] = latch
        try {
            val res = chain.proceed(req)
            val body = res.body
            if (res.code != 200 || body == null) return res
            val type = body.contentType()
            val bytes = body.bytes()
            whole.put(key, bytes)
            return res.newBuilder().body(bytes.toResponseBody(type)).build()
        } finally {
            coming.remove(key, latch)
            latch.countDown()
        }
    }

    private fun near(chain: Interceptor.Chain, req: Request, numbers: Boolean = false): Response {
        var whole = true
        val p = req.url.pathSegments.map { it.removeSuffix(".pbf").toIntOrNull() }
        val x = p.getOrNull(1)
        val y = p.getOrNull(2)
        val bytes = try {
            if (x == null || y == null) null else {
                val side = 1 shl TileCut.STEPS
                val all = if (numbers) houses(chain, x / side, y / side) { whole = false }
                else cut(chain, x / side, y / side)
                all?.tiles?.get(y % side * side + x % side)
            }
        } catch (e: IOException) {
            if (chain.call().isCanceled()) throw e
            // The map gives up for good on any other kind of failure.
            throw InterruptedIOException("$e").apply { initCause(e) }
        } catch (e: Exception) {
            Log.w(TAG, "${req.url}", e)
            null
        }
        val some = bytes != null && bytes.isNotEmpty()
        return Response.Builder()
            .request(req)
            .protocol(Protocol.HTTP_1_1)
            .code(if (some) 200 else 204)
            .message("OK")
            .header("Cache-Control", "public, max-age=${if (whole) 86_400 else 60}")
            .body((if (some) bytes!! else ByteArray(0)).toResponseBody(TYPE))
            .build()
    }

    private fun cut(chain: Interceptor.Chain, x: Int, y: Int): Cut? {
        val key = "$x/$y"
        cuts.get(key)?.let { return it }
        synchronized(locks[(x * 31 + y).and(15)]) {
            cuts.get(key)?.let { return it }
            val raw = passing(chain, key) ?: stored(x, y) ?: awaited(chain, key)
                ?: fetched(chain, x, y) ?: return null
            return Cut(TileCut.cut(TileNames.unpack(raw))).also {
                cuts.put(key, it)
            }
        }
    }

    /** [partly] is told when the register did not answer. */
    private fun houses(chain: Interceptor.Chain, x: Int, y: Int, partly: () -> Unit): Cut? {
        val key = "$x/$y"
        homes.get(key)?.let { return it }
        synchronized(locks[(x * 31 + y).and(15) + 16]) {
            homes.get(key)?.let { return it }
            var sure = true
            val more = try {
                if (registered(x, y)) register(x, y) else null
            } catch (e: IOException) {
                Log.w(TAG, "register $key $e")
                sure = false
                null
            }
            val raw = passing(chain, key) ?: stored(x, y) ?: awaited(chain, key)
                ?: fetched(chain, x, y)
            if (raw == null && more == null) return null
            val cut = Cut(HouseNumbers.cut(raw?.let(TileNames::unpack), more))
            if (sure) homes.put(key, cut) else partly()
            return cut
        }
    }

    private fun registered(x: Int, y: Int): Boolean {
        val n = (1 shl PARENT).toDouble()
        val lon = (x + 0.5) / n * 360 - 180
        val lat = Math.toDegrees(atan(sinh(PI * (1 - 2 * (y + 0.5) / n))))
        return REACH.any { lon >= it[0] && lat >= it[1] && lon <= it[2] && lat <= it[3] }
    }

    private fun register(x: Int, y: Int): ByteArray? =
        web.newCall(Request.Builder().url("$REGISTER/$PARENT/$x/$y.pbf").build()).execute().use {
            when {
                it.code == 404 || it.code == 204 -> null
                !it.isSuccessful -> throw IOException("${it.code}")
                else -> it.body.bytes().takeIf(ByteArray::isNotEmpty)?.let(TileNames::unpack)
            }
        }

    /** The district tile, if it is here or on its way. */
    private fun passing(chain: Interceptor.Chain, key: String): ByteArray? {
        val end = SystemClock.uptimeMillis() + 9000
        while (SystemClock.uptimeMillis() < end) {
            if (chain.call().isCanceled()) throw IOException("Canceled")
            whole.get(key)?.let { return it }
            val latch = coming[key] ?: return whole.get(key)
            latch.await(100, TimeUnit.MILLISECONDS)
        }
        return null
    }

    /** The map wants the district too: loading it here would load it twice. */
    private fun awaited(chain: Interceptor.Chain, key: String): ByteArray? {
        val end = SystemClock.uptimeMillis() + PATIENCE
        while (SystemClock.uptimeMillis() < end) {
            passing(chain, key)?.let { return it }
            Thread.sleep(40)
        }
        return null
    }

    @Volatile private var lookedAt = 0L

    /** From the map's own store, which holds saved areas as well. */
    private fun stored(x: Int, y: Int): ByteArray? = try {
        val file = File(FileSource.getResourcesCachePath(app), "mbgl-offline.db")
        if (!file.exists()) null
        else SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
            fun look(names: List<String>): ByteArray? {
                for (n in names) db.rawQuery(
                    "SELECT data FROM tiles WHERE url_template = ? AND pixel_ratio = 1" +
                        " AND z = $PARENT AND x = $x AND y = $y",
                    arrayOf(n),
                ).use { c -> if (c.moveToFirst()) c.getBlob(0)?.let { return it } }
                return null
            }
            val here = base?.let { "$it/{z}/{x}/{y}.pbf" }
            if (here != null) look(listOf(here))
            else look(kept) ?: if (SystemClock.uptimeMillis() - lookedAt < LOOK_AGAIN) null else run {
                lookedAt = SystemClock.uptimeMillis()
                val now = db.rawQuery(
                    "SELECT DISTINCT url_template FROM tiles WHERE url_template LIKE '%openfreemap.org/planet/%'",
                    null,
                ).use { c -> buildList { while (c.moveToNext()) add(c.getString(0)) } }.sortedDescending()
                if (now == kept) null else {
                    kept = now
                    look(now)
                }
            }
        }
    } catch (e: Exception) {
        Log.w(TAG, "store", e)
        null
    }

    private fun fetched(chain: Interceptor.Chain, x: Int, y: Int): ByteArray? {
        val from = base ?: kept.firstOrNull()?.substringBefore("/{z}")
            ?: throw IOException("no basemap yet")
        val res = chain.proceed(Request.Builder().url("$from/$PARENT/$x/$y.pbf").build())
        res.use {
            if (it.code == 404 || it.code == 204) return null
            if (it.code != 200) throw IOException("${it.code}")
            return it.body?.bytes()
        }
    }

    // ── Without a network the map asks for nothing new ──

    private val main = Handler(Looper.getMainLooper())
    private var map: MapLibreMap? = null
    private var online = true
    private var listening = false

    private fun follow(m: MapLibreMap) {
        map = m
        if (!listening) {
            listening = true
            try {
                val net = app.getSystemService(ConnectivityManager::class.java)
                online = net.activeNetwork != null
                net.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                    override fun onAvailable(network: Network) = change(true)
                    override fun onLost(network: Network) = change(false)
                })
            } catch (e: Exception) {
                Log.w(TAG, "network", e)
            }
        }
        show()
    }

    private fun change(on: Boolean) {
        main.post {
            if (online == on) return@post
            online = on
            show()
        }
    }

    /** Offline the same places come from the district tiles, as saved. */
    private fun show() {
        val style = map?.style ?: return
        try {
            // Without the twins the places come with the map itself.
            for (id in LAYERS) if (style.getLayer("$id-far") != null) for ((name, on) in listOf(id to online, "$id-far" to !online)) {
                style.getLayer(name)
                    ?.setProperties(PropertyFactory.visibility(if (on) "visible" else "none"))
            }
        } catch (e: IllegalStateException) {
            // Another style is on its way and will ask again.
        }
    }
}
