package com.navigo.navigo

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.maplibre.android.storage.FileSource
import java.io.File
import java.text.Normalizer
import java.util.concurrent.Executors
import kotlin.math.cos
import kotlin.math.hypot

/**
 * Search without a network: names of streets, towns and places taken from the
 * map tiles that are on the phone anyway.
 */
class PlaceIndex(private val context: Context, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val finder = Executors.newSingleThreadExecutor()
    private val builder = Executors.newSingleThreadExecutor()
    private val db by lazy(::open)

    @Volatile
    private var hold = false

    @Volatile
    private var queued = false

    init {
        MethodChannel(messenger, "navigo/places").setMethodCallHandler { call, result ->
            when (call.method) {
                "find" -> {
                    val q = call.argument<String>("q") ?: ""
                    val lat = call.argument<Double>("lat")
                    val lon = call.argument<Double>("lon")
                    finder.execute {
                        val r = runCatching { find(q, lat, lon) }
                            .onFailure { Log.w(TAG, "find $it") }.getOrDefault(emptyList())
                        main.post { result.success(r) }
                    }
                }
                "build" -> {
                    build()
                    result.success(null)
                }
                // Guidance needs the processor more than the index does.
                "hold" -> {
                    hold = call.arguments == true
                    if (!hold) build()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun open(): SQLiteDatabase =
        SQLiteDatabase.openOrCreateDatabase(File(context.noBackupFilesDir, "places.db"), null).apply {
            enableWriteAheadLogging()
            execSQL("CREATE TABLE IF NOT EXISTS done(z INT, x INT, y INT, PRIMARY KEY(z,x,y)) WITHOUT ROWID")
            execSQL(
                "CREATE TABLE IF NOT EXISTS item(id INTEGER PRIMARY KEY, name TEXT, kind TEXT, type TEXT," +
                    " rank INT, lat REAL, lon REAL, cell INT, UNIQUE(name, type, cell))"
            )
            execSQL("CREATE INDEX IF NOT EXISTS towns ON item(lat) WHERE kind = 'town'")
            execSQL("CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts4(content='', t, tokenize=simple)")
        }

    private fun build() {
        if (queued) return
        queued = true
        builder.execute {
            queued = false
            Process.setThreadPriority(Process.THREAD_PRIORITY_LOWEST)
            runCatching(::scan).onFailure { Log.w(TAG, "scan $it") }
        }
    }

    private fun scan() {
        val file = File(FileSource.getResourcesCachePath(context), "mbgl-offline.db")
        if (!file.exists()) return
        val t0 = System.currentTimeMillis()
        val todo = ArrayList<IntArray>()
        SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READONLY).use { src ->
            src.rawQuery("SELECT id, x, y FROM tiles WHERE z = $ZOOM", null).use { c ->
                while (c.moveToNext()) todo.add(intArrayOf(c.getInt(0), c.getInt(1), c.getInt(2)))
            }
            val seen = HashSet<Long>()
            db.rawQuery("SELECT x, y FROM done WHERE z = $ZOOM", null).use { c ->
                while (c.moveToNext()) seen.add(c.getLong(0) shl 32 or c.getLong(1))
            }
            todo.removeAll { (it[1].toLong() shl 32 or it[2].toLong()) in seen }
            var names = 0
            for (part in todo.chunked(12)) {
                if (hold) return
                // Short reads: the map writes to the same file.
                val raw = ArrayList<Triple<ByteArray, Int, Int>>()
                src.rawQuery(
                    "SELECT data, x, y FROM tiles WHERE id IN (${part.joinToString { "${it[0]}" }})", null
                ).use { c ->
                    while (c.moveToNext()) {
                        c.getBlob(0)?.let { raw.add(Triple(it, c.getInt(1), c.getInt(2))) }
                    }
                }
                val items = raw.flatMap { (b, x, y) ->
                    if (picture(b)) emptyList()
                    else runCatching { TileNames.read(b, ZOOM, x, y) }.getOrDefault(emptyList())
                }
                store(items, raw.filterNot { picture(it.first) })
                names += items.size
                Thread.sleep(25)
            }
            if (todo.isNotEmpty()) {
                Log.i(TAG, "tiles=${todo.size} names=$names ${System.currentTimeMillis() - t0}ms")
            }
        }
    }

    private fun picture(b: ByteArray) =
        b.size < 4 || b[0] == 0x89.toByte() || b[0] == 0xFF.toByte() || b[0] == 'R'.code.toByte()

    private fun store(items: List<TileNames.Item>, tiles: List<Triple<ByteArray, Int, Int>>) {
        db.beginTransactionNonExclusive()
        try {
            val add = db.compileStatement(
                "INSERT OR IGNORE INTO item(name, kind, type, rank, lat, lon, cell) VALUES(?,?,?,?,?,?,?)"
            )
            val word = db.compileStatement("INSERT INTO words(docid, t) VALUES(?,?)")
            for (i in items) {
                // A street has one entry per some 3 km, a place one per block.
                val k = if (i.kind == "street") 30 else 500
                add.bindString(1, i.name)
                add.bindString(2, i.kind)
                add.bindString(3, if (i.kind == "street") "street" else i.type)
                add.bindLong(4, i.rank.toLong())
                add.bindDouble(5, i.lat)
                add.bindDouble(6, i.lon)
                add.bindLong(7, Math.round(i.lat * k) * 1_000_000 + Math.round(i.lon * k))
                val id = add.executeInsert()
                if (id < 0) continue
                word.bindLong(1, id)
                word.bindString(2, plain("${i.name} ${i.alt}"))
                word.executeInsert()
            }
            for ((_, x, y) in tiles) db.execSQL("INSERT OR IGNORE INTO done VALUES($ZOOM,$x,$y)")
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun find(q: String, lat: Double?, lon: Double?): List<Map<String, Any?>> {
        val words = plain(q).split(' ').filter { it.isNotEmpty() }
        if (words.isEmpty() || words.sumOf { it.length } < 2) return emptyList()
        val match = words.joinToString(" ") { "$it*" }
        class Hit(val score: Double, val row: Map<String, Any?>)
        val hits = ArrayList<Hit>()
        val k = cos(Math.toRadians(lat ?: 0.0))
        db.rawQuery(
            "SELECT name, kind, type, rank, lat, lon FROM words JOIN item ON item.id = words.docid" +
                " WHERE words MATCH ? LIMIT 3000",
            arrayOf(match)
        ).use { c ->
            while (c.moveToNext()) {
                val name = c.getString(0)
                val a = c.getDouble(4)
                val o = c.getDouble(5)
                val km = if (lat == null || lon == null) 0.0 else hypot(a - lat, (o - lon) * k) * 111.3
                val p = plain(name)
                val same = when {
                    p == words.joinToString(" ") -> 4.0
                    p.startsWith(words[0]) -> 2.0
                    else -> 0.0
                }
                val town = if (c.getString(1) == "town") 2.5 else 0.0
                val score = same + town - Math.log(1 + km) - minOf(c.getInt(3), 60) / 60.0
                hits.add(
                    Hit(score, hashMapOf("name" to name, "kind" to c.getString(1),
                        "type" to c.getString(2), "lat" to a, "lon" to o))
                )
            }
        }
        hits.sortByDescending { it.score }
        return hits.take(14).map { h ->
            val town = if (h.row["kind"] == "town") null
            else townAt(h.row["lat"] as Double, h.row["lon"] as Double)
            h.row + ("town" to town)
        }
    }

    private fun townAt(lat: Double, lon: Double): String? {
        val k = cos(Math.toRadians(lat))
        var best: String? = null
        var bd = 9.0
        db.rawQuery(
            "SELECT name, type, lat, lon FROM item WHERE kind = 'town' AND lat BETWEEN ? AND ?" +
                " AND type IN ('city','town','village')",
            arrayOf("${lat - 0.1}", "${lat + 0.1}")
        ).use { c ->
            while (c.moveToNext()) {
                val weight = when (c.getString(1)) { "city" -> 0.35; "town" -> 0.65; else -> 1.0 }
                val d = hypot(c.getDouble(2) - lat, (c.getDouble(3) - lon) * k) * 111.3 * weight
                if (d < bd) {
                    bd = d
                    best = c.getString(0)
                }
            }
        }
        return best
    }

    companion object {
        private const val TAG = "PlaceIndex"
        private const val ZOOM = 14
        private val marks = Regex("\\p{Mn}+")
        private val gaps = Regex("[^\\p{L}\\p{N}]+")

        /** Lower case, no accents, single spaces. */
        fun plain(s: String): String =
            gaps.replace(
                marks.replace(Normalizer.normalize(s, Normalizer.Form.NFD), "").lowercase(), " "
            ).replace("ß", "ss").replace("œ", "oe").trim()
    }
}
