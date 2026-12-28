package com.navigo.navigo

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.util.Log
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import java.io.File
import java.io.IOException
import java.io.InterruptedIOException
import kotlin.math.PI
import kotlin.math.asinh
import kotlin.math.floor
import kotlin.math.tan

/** A prepared map of one city, read from a file; the network serves the rest. */
class CityTiles(context: Context) : Interceptor {

    private companion object {
        const val HOST = "city.invalid"
        const val INDEX = "https://tiles.openfreemap.org/planet"
        const val WORLD_MAX = 14
        const val TAG = "CityTiles"
        val TYPE = "application/x-protobuf".toMediaType()
        val TEMPLATE = Regex("\"(https://[^\"]+)/\\{z\\}/\\{x\\}/\\{y\\}\\.pbf\"")
    }

    private val prefs = context.getSharedPreferences("city_tiles", Context.MODE_PRIVATE)
    private val file = File(context.getExternalFilesDir(null), "city.mbtiles")
    private val db: SQLiteDatabase? by lazy {
        try {
            if (!file.exists()) null else SQLiteDatabase.openDatabase(
                file.path, null,
                SQLiteDatabase.OPEN_READONLY or SQLiteDatabase.NO_LOCALIZED_COLLATORS,
            )
        } catch (e: Exception) {
            Log.w(TAG, "open", e)
            null
        }
    }

    /** West, south, east, north. */
    private val box: List<Double>? by lazy {
        try {
            db?.rawQuery("SELECT value FROM metadata WHERE name = 'bounds'", null)?.use { c ->
                if (c.moveToFirst()) c.getString(0).split(',').map { it.trim().toDouble() } else null
            }?.takeIf { it.size == 4 }
        } catch (e: Exception) {
            Log.w(TAG, "bounds", e)
            null
        }
    }
    @Volatile private var world: String? = null

    override fun intercept(chain: Interceptor.Chain): Response {
        val req = chain.request()
        if (req.url.host != HOST) return chain.proceed(req)
        val p = req.url.pathSegments.map { it.removeSuffix(".pbf").toIntOrNull() }
        val z = p.getOrNull(0) ?: throw IOException("bad tile")
        val x = p.getOrNull(1) ?: throw IOException("bad tile")
        val y = p.getOrNull(2) ?: throw IOException("bad tile")
        // A close tile belongs to the file when its district does.
        val up = maxOf(0, z - WORLD_MAX)
        if (whole(z - up, x shr up, y shr up)) return answer(req, read(z, x, y))
        // Told to try later, the map keeps showing the district meanwhile.
        if (up > 0) throw InterruptedIOException("outside")
        return chain.proceed(req.newBuilder().url("${world(chain)}/$z/$x/$y.pbf").build())
    }

    private fun answer(req: Request, bytes: ByteArray?) = Response.Builder()
        .request(req)
        .protocol(Protocol.HTTP_1_1)
        .code(if (bytes != null) 200 else 204)
        .message("OK")
        .header("Cache-Control", "public, max-age=60")
        .body((bytes ?: ByteArray(0)).toResponseBody(TYPE))
        .build()

    private fun read(z: Int, x: Int, y: Int): ByteArray? {
        val d = db ?: return null
        val row = (1 shl z) - 1 - y
        return d.rawQuery(
            "SELECT tile_data FROM tiles WHERE zoom_level = $z AND tile_column = $x AND tile_row = $row",
            null,
        ).use { c -> if (c.moveToFirst()) TileNames.unpack(c.getBlob(0)) else null }
    }

    /** Whether the file covers the tile to its edges. */
    private fun whole(z: Int, x: Int, y: Int): Boolean {
        val b = box ?: return false
        val n = (1 shl z).toDouble()
        fun col(lon: Double) = (lon + 180) / 360 * n
        fun row(lat: Double) = (1 - asinh(tan(lat * PI / 180)) / PI) / 2 * n
        return x >= col(b[0]) && x + 1 <= floor(col(b[2])) && y >= row(b[3]) && y + 1 <= floor(row(b[1]))
    }

    private fun world(chain: Interceptor.Chain): String = world ?: synchronized(this) {
        world ?: run {
            val fresh = try {
                chain.proceed(Request.Builder().url(INDEX).build()).use { r ->
                    if (r.code != 200) null
                    else TEMPLATE.find(r.body?.string().orEmpty())?.groupValues?.get(1)
                }
            } catch (e: IOException) {
                if (chain.call().isCanceled()) throw e
                null
            }
            if (fresh != null) prefs.edit().putString("world", fresh).apply()
            (fresh ?: prefs.getString("world", null) ?: throw InterruptedIOException("no index"))
                .also { if (fresh != null) world = it }
        }
    }
}
