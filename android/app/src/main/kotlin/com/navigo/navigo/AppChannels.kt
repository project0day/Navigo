package com.navigo.navigo

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The native side of one Flutter engine. During guidance the engine outlives
 * the window: closing the window must not end the trip, and a new window
 * finds everything as it was.
 */
class AppChannels(private val context: Context, val engine: FlutterEngine) {

    companion object {
        /** The engine that goes on without a window. */
        var kept: AppChannels? = null
    }

    private var window: MainActivity? = null
    private val handler = Handler(Looper.getMainLooper())
    private val messenger = engine.dartExecutor.binaryMessenger
    private val nav = MethodChannel(messenger, "navigo/nav")
    private val links = MethodChannel(messenger, "navigo/links")

    private var screenOn = false
    private var linksReady = false
    private var waitingLink: String? = null

    /** Shrink to a small window instead of leaving. */
    var pip = false
        private set

    init {
        RoadsChannel(context, engine)
        PlaceIndex(context, messenger)
        Desk.attach(context, messenger)
        CarLink.attach(context, messenger) { window }
        nav.setMethodCallHandler(::onNav)
        links.setMethodCallHandler { call, result ->
            if (call.method != "take") return@setMethodCallHandler result.notImplemented()
            linksReady = true
            result.success(waitingLink)
            waitingLink = null
        }
        NavService.onAction = { nav.invokeMethod("action", it) }
    }

    fun attach(a: MainActivity) {
        val again = window == null && kept === this
        window = a
        kept = null
        applyScreen()
        a.applyPip(pip)
        if (again) nav.invokeMethod("window", null)
    }

    fun detach(a: MainActivity) {
        if (window === a) {
            window = null
            SteadyRate.drop()
        }
    }

    fun link(text: String) {
        if (linksReady) links.invokeMethod("open", text) else waitingLink = text
    }

    fun pipChanged(on: Boolean) = nav.invokeMethod("pip", on)

    /** Guidance is over and nobody looks: the last words are spoken, close. */
    private fun retire() {
        if (window != null || NavService.running || kept !== this) return
        kept = null
        engine.destroy()
    }

    private fun applyScreen() {
        val w = window?.window ?: return
        if (screenOn) w.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        else w.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun onNav(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "requestPermissions" -> window?.requestNavPermissions()
                "askNotify" -> window?.askNotify()
                "show" -> NavService.show(context, call.arguments<Map<String, Any?>>()!!)
                "stop" -> {
                    NavService.stop(context)
                    if (window == null) handler.postDelayed(::retire, 15_000)
                }
                "keepScreenOn" -> {
                    screenOn = call.argument<Boolean>("on") == true
                    applyScreen()
                }
                "pip" -> {
                    pip = call.arguments == true
                    window?.applyPip(pip)
                }
                "leave" -> window?.leave()
                "rate" -> window?.let { if (call.arguments == true) SteadyRate.free(it) else SteadyRate.apply(it) }
                "share" -> share(call)
                "face" -> {
                    val w = window ?: return result.success(null)
                    return w.face(result)
                }
                "saveFile", "openFile" -> {
                    val w = window ?: return result.success(null)
                    return w.file(call.argument("name"), call.argument("text"), result)
                }
                else -> return result.notImplemented()
            }
            result.success(true)
        } catch (e: Exception) {
            result.error("nav", e.toString(), null)
        }
    }

    private fun share(call: MethodCall) {
        val title = call.argument<String>("title") ?: "Navigo"
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, call.argument<String>("text") ?: "")
            putExtra(Intent.EXTRA_TITLE, title)
        }
        window?.startActivity(Intent.createChooser(send, title))
    }
}
