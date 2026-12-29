package com.navigo.navigo

import android.Manifest
import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Rational
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

private const val FILE_CODE = 4710
private const val PHOTO_CODE = 4711
private const val FACE_CODE = 4712
private const val RADIO_CODE = 4705

class MainActivity : FlutterActivity() {

    private var channels: AppChannels? = null
    private val pipAble by lazy {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? = AppChannels.kept?.engine

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        val kept = AppChannels.kept?.takeIf { it.engine === flutterEngine }
        if (kept == null) super.configureFlutterEngine(flutterEngine)
        channels = (kept ?: AppChannels(applicationContext, flutterEngine)).also { it.attach(this) }
    }

    override fun shouldDestroyEngineWithHost(): Boolean = !NavService.running

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        SteadyRate.apply(this)
        val old = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !old) linkOf(intent)?.let { channels?.link(it) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        linkOf(intent)?.let { channels?.link(it) }
    }

    override fun onDestroy() {
        channels?.let {
            it.detach(this)
            if (NavService.running) AppChannels.kept = it
        }
        channels = null
        super.onDestroy()
    }

    /** What another app wants to show: a geo link or shared text. */
    private fun linkOf(i: Intent?): String? = when (i?.action) {
        Intent.ACTION_VIEW -> i.dataString
        Intent.ACTION_SEND -> i.getStringExtra(Intent.EXTRA_TEXT)
        else -> null
    }

    private val handler = Handler(Looper.getMainLooper())

    private fun inPip() =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && isInPictureInPictureMode

    private var fileResult: MethodChannel.Result? = null
    private var fileText: String? = null

    /** With [text] asks where to save it, without it lets a file be chosen. */
    fun file(name: String?, text: String?, result: MethodChannel.Result) {
        fileResult?.success(null)
        fileResult = result
        fileText = text
        val i = Intent(
            if (text != null) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT
        ).addCategory(Intent.CATEGORY_OPENABLE)
        if (text != null) i.setType("application/json").putExtra(Intent.EXTRA_TITLE, name)
        else i.type = "*/*"
        try {
            startActivityForResult(i, FILE_CODE)
        } catch (e: Exception) {
            fileResult = null
            result.error("file", e.toString(), null)
        }
    }

    private var photoResult: MethodChannel.Result? = null
    private var photoFile: File? = null

    /** Lets the camera app take a picture of the parking place. */
    fun carPhoto(result: MethodChannel.Result) {
        photoResult?.success(null)
        photoResult = null
        val f = File(File(filesDir, "car").apply { mkdirs() }, "${System.currentTimeMillis()}.jpg")
        val uri = FileProvider.getUriForFile(this, "$packageName.files", f)
        val i = Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT, uri)
            .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        try {
            startActivityForResult(i, PHOTO_CODE)
            photoResult = result
            photoFile = f
        } catch (e: Exception) {
            result.error("photo", e.toString(), null)
        }
    }

    private var faceResult: MethodChannel.Result? = null

    /** A picture from the gallery, kept small as the profile photo. */
    fun face(result: MethodChannel.Result) {
        faceResult?.success(null)
        faceResult = result
        val i = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("image/*")
        try {
            startActivityForResult(i, FACE_CODE)
        } catch (e: Exception) {
            faceResult = null
            result.error("face", e.toString(), null)
        }
    }

    private fun keepFace(uri: android.net.Uri, result: MethodChannel.Result) = Thread {
        val done = runCatching {
            val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
            contentResolver.openInputStream(uri)!!.use { android.graphics.BitmapFactory.decodeStream(it, null, o) }
            var step = 1
            while (maxOf(o.outWidth, o.outHeight) / (step * 2) >= 512) step *= 2
            val b = contentResolver.openInputStream(uri)!!.use {
                android.graphics.BitmapFactory.decodeStream(it, null, android.graphics.BitmapFactory.Options().apply { inSampleSize = step })
            }!!
            val side = minOf(b.width, b.height)
            val sq = android.graphics.Bitmap.createBitmap(b, (b.width - side) / 2, (b.height - side) / 2, side, side)
            val small = android.graphics.Bitmap.createScaledBitmap(sq, minOf(side, 384), minOf(side, 384), true)
            val f = File(filesDir, "face_${System.currentTimeMillis()}.jpg")
            filesDir.listFiles()?.forEach { if (it.name.startsWith("face_")) it.delete() }
            f.outputStream().use { small.compress(android.graphics.Bitmap.CompressFormat.JPEG, 88, it) }
            f.path
        }
        handler.post { done.fold({ result.success(it) }, { result.error("face", it.toString(), null) }) }
    }.start()

    private var onRadio: ((Boolean) -> Unit)? = null

    fun askRadio(then: (Boolean) -> Unit) {
        if (Build.VERSION.SDK_INT < 31) return then(true)
        onRadio?.invoke(false)
        onRadio = then
        ActivityCompat.requestPermissions(
            this, arrayOf(Manifest.permission.BLUETOOTH_CONNECT), RADIO_CODE
        )
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PHOTO_CODE) {
            val f = photoFile
            val ok = resultCode == RESULT_OK && f != null && f.length() > 0
            // One picture is kept, that of the last place.
            if (ok) f!!.parentFile?.listFiles()?.forEach { if (it != f) it.delete() } else f?.delete()
            photoResult?.success(if (ok) f!!.path else null)
            photoResult = null
            photoFile = null
            return
        }
        if (requestCode == FACE_CODE) {
            val r = faceResult ?: return
            faceResult = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) r.success(null) else keepFace(uri, r)
            return
        }
        if (requestCode != FILE_CODE) return
        val result = fileResult ?: return
        val text = fileText
        fileResult = null
        fileText = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) return result.success(null)
        Thread {
            val done = runCatching {
                if (text != null) {
                    contentResolver.openOutputStream(uri, "wt")!!.use { it.write(text.toByteArray()) }
                    "ok"
                } else {
                    contentResolver.openInputStream(uri)!!.use { s ->
                        // A copy of places is small, anything bigger is another file.
                        val buf = ByteArray(2_000_000)
                        var n = 0
                        while (n < buf.size) {
                            val r = s.read(buf, n, buf.size - n)
                            if (r < 0) break
                            n += r
                        }
                        String(buf, 0, n)
                    }
                }
            }
            handler.post {
                done.fold({ result.success(it) }, { result.error("file", it.toString(), null) })
            }
        }.start()
    }

    fun applyPip(on: Boolean) {
        if (!pipAble || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        setPictureInPictureParams(pipParams(on))
    }

    private fun pipParams(auto: Boolean): PictureInPictureParams {
        val b = PictureInPictureParams.Builder().setAspectRatio(Rational(3, 4))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            b.setAutoEnterEnabled(auto).setSeamlessResizeEnabled(false)
        }
        return b.build()
    }

    private fun enterPip(): Boolean = try {
        pipAble && channels?.pip == true && !inPip() &&
            enterPictureInPictureMode(pipParams(true))
    } catch (_: Exception) {
        false
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) enterPip()
    }

    override fun onPictureInPictureModeChanged(on: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(on, newConfig)
        channels?.pipChanged(on)
    }

    /** Back on the map: the app steps aside, it is never closed. */
    fun leave() {
        if (!enterPip()) moveTaskToBack(true)
    }

    override fun popSystemNavigator(): Boolean {
        leave()
        return true
    }

    /**
     * The map is a full-bleed canvas: both system bars are transparent and
     * Flutter handles the insets.
     */
    private fun enableEdgeToEdge() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.navigationBarColor = Color.TRANSPARENT
        window.statusBarColor = Color.TRANSPARENT
        window.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
        }
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        controller.isAppearanceLightNavigationBars = false
        controller.isAppearanceLightStatusBars = false
    }

    /**
     * Notifications first, background location second: Android ignores the
     * latter when it is asked for in a group.
     */
    fun requestNavPermissions() {
        if (Build.VERSION.SDK_INT >= 33 && missing(Manifest.permission.POST_NOTIFICATIONS)) {
            ActivityCompat.requestPermissions(
                this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4701
            )
            return
        }
        requestBackgroundLocation()
    }

    fun askNotify() {
        if (Build.VERSION.SDK_INT >= 33 && missing(Manifest.permission.POST_NOTIFICATIONS)) {
            ActivityCompat.requestPermissions(
                this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4703
            )
        }
    }

    private fun missing(p: String) =
        ActivityCompat.checkSelfPermission(this, p) != PackageManager.PERMISSION_GRANTED

    private fun requestBackgroundLocation() {
        if (Build.VERSION.SDK_INT >= 29 &&
            missing(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        ) {
            ActivityCompat.requestPermissions(
                this, arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION), 4702
            )
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 4701) requestBackgroundLocation()
        if (requestCode == RADIO_CODE) {
            onRadio?.invoke(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            onRadio = null
        }
    }
}
