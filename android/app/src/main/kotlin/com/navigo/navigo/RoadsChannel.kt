package com.navigo.navigo

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Runs [OfflineRoute] off the main thread, one request at a time. */
class RoadsChannel(private val context: Context, engine: FlutterEngine) {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val graphWorker = Executors.newSingleThreadExecutor()
    private val graph = GraphRouter(context)

    init {
        MethodChannel(engine.dartExecutor.binaryMessenger, "navigo/roads")
            .setMethodCallHandler { call, result ->
                if (call.method == "graph") {
                    val dir = call.argument<String>("dir")!!
                    val stamp = call.argument<Int>("stamp")!!
                    val request = call.argument<String>("request")!!
                    graphWorker.execute {
                        try {
                            val json = graph.route(dir, stamp, request)
                            main.post { result.success(json) }
                        } catch (e: Throwable) {
                            main.post { result.error("no_route", e.message ?: e.toString(), null) }
                        }
                    }
                    return@setMethodCallHandler
                }
                if (call.method != "route") return@setMethodCallHandler result.notImplemented()
                val dir = File(call.argument<String>("dir")!!)
                val profile = call.argument<String>("profile")!!
                val points = call.argument<DoubleArray>("points")!!
                val params = HashMap(call.argument<Map<String, String>>("params") ?: emptyMap())
                val heading = call.argument<Int>("heading") ?: -1
                worker.execute {
                    try {
                        val json = OfflineRoute.find(
                            dir, File(profiles(), "$profile.brf"), points, params, heading, TIMEOUT_MS
                        )
                        main.post { result.success(json) }
                    } catch (e: Throwable) {
                        main.post { result.error("no_route", e.message ?: e.toString(), null) }
                    }
                }
            }
    }

    /** The engine reads profiles from plain files, so they are unpacked once per app version. */
    private fun profiles(): File {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        val dir = File(context.noBackupFilesDir, "brouter")
        val mark = File(dir, "installed")
        if (mark.exists() && mark.readText() == "${info.lastUpdateTime}") return dir
        dir.mkdirs()
        for (name in context.assets.list("brouter").orEmpty()) {
            context.assets.open("brouter/$name").use { from ->
                File(dir, name).outputStream().use { from.copyTo(it) }
            }
        }
        mark.writeText("${info.lastUpdateTime}")
        return dir
    }

    private companion object {
        const val TIMEOUT_MS = 60_000L
    }
}
