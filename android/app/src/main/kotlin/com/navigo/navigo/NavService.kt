package com.navigo.navigo

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.widget.RemoteViews
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/**
 * Keeps guidance alive while the app is out of sight and shows it in one
 * notification: the next turn, the road to the finish and two buttons.
 */
class NavService : Service() {

    /** What the notification shows. Without [progress] it is plain text. */
    class Info(
        val title: String,
        val text: String,
        val progress: Double?,
        val eta: String,
        val etaLabel: String,
        val done: String,
        val left: String,
        val sound: String,
        val soundOn: Boolean,
        val stop: String,
        val icon: Bitmap?,
    )

    companion object {
        // A calm channel: the app itself speaks, a pop-up would hide the turn.
        const val CHANNEL_ID = "nav_guidance"
        const val NOTIF_ID = 4711
        private const val ACTION = "com.navigo.navigo.NAV_ACTION"

        private var info: Info? = null
        private var icon: Bitmap? = null
        private var service: NavService? = null

        /** Buttons of the notification: "sound" or "stop". */
        var onAction: ((String) -> Unit)? = null

        /** From the first [show] until [stop]. */
        var running = false
            private set

        fun show(context: Context, a: Map<String, Any?>) {
            (a["icon"] as? ByteArray)?.let {
                icon = BitmapFactory.decodeByteArray(it, 0, it.size)
            }
            fun text(k: String) = a[k] as? String ?: ""
            info = Info(
                text("title"), text("text"), a["progress"] as? Double, text("eta"),
                text("etaLabel"), text("done"), text("left"), text("sound"),
                a["soundOn"] == true, text("stop"), icon
            )
            running = true
            val s = service
            if (s != null) s.post()
            else ContextCompat.startForegroundService(
                context, Intent(context, NavService::class.java)
            )
        }

        fun stop(context: Context) {
            running = false
            context.stopService(Intent(context, NavService::class.java))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        service = this
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.deleteNotificationChannel("lux_nav")
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Navigation",
                    NotificationManager.IMPORTANCE_DEFAULT
                ).apply {
                    description = "Turn-by-turn guidance"
                    setShowBadge(false)
                    setSound(null, null)
                    enableVibration(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
            )
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // The system wants to see the notification even if guidance is over.
        post()
        if (intent?.action == ACTION) {
            intent.data?.schemeSpecificPart?.let { onAction?.invoke(it) }
        }
        if (!running) stopSelf()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        service = null
        super.onDestroy()
    }

    private fun post() {
        val i = info
        val n = if (Build.VERSION.SDK_INT >= 36 && i?.progress != null) live(i) else build(i)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }

    private fun openApp(): PendingIntent = PendingIntent.getActivity(
        this, 0, packageManager.getLaunchIntentForPackage(packageName) ?: Intent(),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    /**
     * Android 16 and later: a live update, which stays on the lock screen and
     * in the status bar. The system allows it only with its own layout.
     */
    @RequiresApi(36)
    private fun live(i: Info): Notification {
        val at = ((i.progress ?: 0.0).coerceIn(0.0, 1.0) * TRACK).toInt()
        fun action(what: String, title: String, icon: Int) = Notification.Action.Builder(
            Icon.createWithResource(this, icon), title, button(what)
        ).build()
        return Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_nav_notify)
            .setContentTitle(if (i.text.isEmpty()) i.title else "${i.title} · ${i.text}")
            .setContentText(
                listOf("${i.etaLabel} ${i.eta}", i.left).filter { it.isNotBlank() }
                    .joinToString(" · ")
            )
            .setShortCriticalText(i.title)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_NAVIGATION)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            .setColor(GREEN)
            .setContentIntent(openApp())
            .setShowWhen(false)
            .addExtras(Bundle().apply { putBoolean("android.requestPromotedOngoing", true) })
            .setStyle(
                Notification.ProgressStyle()
                    .setStyledByProgress(true)
                    .setProgressSegments(
                        listOf(Notification.ProgressStyle.Segment(TRACK).setColor(GREEN))
                    )
                    .setProgress(at)
                    .setProgressTrackerIcon(Icon.createWithBitmap(marker))
                    .setProgressEndIcon(Icon.createWithBitmap(finish))
            )
            .addAction(
                action(
                    "sound", i.sound,
                    if (i.soundOn) android.R.drawable.ic_lock_silent_mode_off
                    else android.R.drawable.ic_lock_silent_mode
                )
            )
            .addAction(action("stop", i.stop, android.R.drawable.ic_menu_close_clear_cancel))
            .apply { i.icon?.let { setLargeIcon(Icon.createWithBitmap(it)) } }
            .build()
    }

    private val marker by lazy { badge { c, p, r -> arrow(c, p, r, r, r) } }
    private val finish by lazy { badge { c, p, r -> flag(c, p, r, r, r) } }

    private fun badge(draw: (Canvas, Paint, Float) -> Unit): Bitmap {
        val size = (24 * resources.displayMetrics.density).toInt()
        return Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888).also {
            draw(Canvas(it), Paint(Paint.ANTI_ALIAS_FLAG), size / 2f)
        }
    }

    private fun build(i: Info?): Notification {
        val b = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_nav_notify)
            .setContentTitle(i?.title ?: "Navigo")
            .setContentText(i?.text ?: "")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(NotificationCompat.CATEGORY_NAVIGATION)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setColor(GREEN)
            .setContentIntent(openApp())
            .setShowWhen(false)
        val p = i?.progress
        if (i == null || p == null) {
            return b.setStyle(NotificationCompat.BigTextStyle().bigText(i?.text)).build()
        }
        val small = RemoteViews(packageName, R.layout.nav_small)
        val big = RemoteViews(packageName, R.layout.nav_big)
        for (v in listOf(small, big)) {
            v.setTextViewText(R.id.eta, i.eta)
            i.icon?.let { v.setImageViewBitmap(R.id.icon, it) }
        }
        small.setImageViewBitmap(R.id.track, track(p, screenDp - 140, 16, 4f))
        big.setImageViewBitmap(R.id.track, track(p, screenDp - 100, 20, 5f))
        small.setTextViewText(
            R.id.title, if (i.text.isEmpty()) i.title else "${i.title} · ${i.text}"
        )
        big.setTextViewText(R.id.title, i.title)
        big.setTextViewText(R.id.road, i.text)
        big.setTextViewText(R.id.eta_label, i.etaLabel)
        big.setTextViewText(R.id.done, i.done)
        big.setTextViewText(R.id.left, i.left)
        return b
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(small)
            .setCustomBigContentView(big)
            .addAction(
                if (i.soundOn) android.R.drawable.ic_lock_silent_mode_off
                else android.R.drawable.ic_lock_silent_mode,
                i.sound, button("sound")
            )
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, i.stop, button("stop"))
            .build()
    }

    private val screenDp get() = resources.configuration.screenWidthDp.coerceIn(280, 480)

    private fun button(what: String): PendingIntent = PendingIntent.getService(
        this, 0,
        Intent(this, NavService::class.java).setAction(ACTION)
            .setData(android.net.Uri.fromParts("nav", what, null)),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )

    /** The whole trip as a line: driven part, the arrow on it, the finish. */
    private fun track(progress: Double, wDp: Int, hDp: Int, thick: Float): Bitmap {
        val d = minOf(resources.displayMetrics.density, 3f)
        val bmp = Bitmap.createBitmap((wDp * d).toInt(), (hDp * d).toInt(), Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        val y = bmp.height / 2f
        val r = bmp.height / 2f - d
        val x0 = r + d
        val x1 = bmp.width - r - d
        val x = x0 + (x1 - x0) * progress.coerceIn(0.0, 1.0).toFloat()

        paint.strokeCap = Paint.Cap.ROUND
        paint.strokeWidth = thick * d
        paint.color = 0x558A94A3
        c.drawLine(x0, y, x1, y, paint)
        paint.color = GREEN
        c.drawLine(x0, y, x, y, paint)

        flag(c, paint, x1, y, r)
        arrow(c, paint, x, y, r)
        return bmp
    }

    private fun flag(c: Canvas, paint: Paint, x: Float, y: Float, r: Float) {
        paint.color = RED
        c.drawCircle(x, y, r * 0.62f, paint)
        paint.color = WHITE
        c.drawCircle(x, y, r * 0.24f, paint)
    }

    private fun arrow(c: Canvas, paint: Paint, x: Float, y: Float, r: Float) {
        paint.color = WHITE
        c.drawCircle(x, y, r, paint)
        paint.color = GREEN
        c.drawCircle(x, y, r * 0.86f, paint)
        paint.color = WHITE
        val a = r * 0.52f
        c.drawPath(Path().apply {
            moveTo(x + a, y)
            lineTo(x - a * 0.8f, y - a * 0.82f)
            lineTo(x - a * 0.35f, y)
            lineTo(x - a * 0.8f, y + a * 0.82f)
            close()
        }, paint)
    }
}

private const val TRACK = 1000
private const val GREEN = 0xFF1FA463.toInt()
private const val RED = 0xFFD93025.toInt()
private const val WHITE = 0xFFFFFFFF.toInt()
