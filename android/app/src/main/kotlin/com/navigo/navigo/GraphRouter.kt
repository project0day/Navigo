package com.navigo.navigo

import android.content.Context
import com.valhalla.valhalla.ValhallaKotlin
import org.json.JSONObject
import java.io.File

/** Keeps the router of one folder open: it holds the squares it has read. Not thread safe. */
class GraphRouter(private val context: Context) {
    private var lib: ValhallaKotlin? = null
    private var handle = 0L
    private var opened = ""

    fun route(dir: String, stamp: Int, request: String): String {
        val key = "$dir#$stamp"
        val native = lib ?: ValhallaKotlin().also { lib = it }
        if (handle == 0L || opened != key) {
            close()
            handle = native.createActor(config(dir), null)
            check(handle != 0L) { "router" }
            opened = key
        }
        return String(native.route(handle, request.toByteArray()), Charsets.UTF_8)
    }

    fun close() {
        if (handle != 0L) lib?.deleteActor(handle)
        handle = 0L
        opened = ""
    }

    private fun config(dir: String): String {
        val text = context.assets.open("valhalla.json").use { it.readBytes().toString(Charsets.UTF_8) }
        val json = JSONObject(text)
        json.getJSONObject("mjolnir").put("tile_dir", dir)
        val file = File(context.noBackupFilesDir, "valhalla.json")
        file.writeText(json.toString())
        return file.path
    }
}
