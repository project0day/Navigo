package com.navigo.navigo

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject
import java.time.Instant
import java.time.temporal.ChronoUnit

/** Speaks up shortly before a space station flies over, unless clouds hide it. */
class FlybyReceiver : BroadcastReceiver() {

    override fun onReceive(c: Context, i: Intent) {
        if (i.action == Intent.ACTION_BOOT_COMPLETED) return arm(c)
        val done = goAsync()
        Thread {
            try {
                check(c)
            } catch (_: Exception) {
            } finally {
                runCatching { arm(c, System.currentTimeMillis() + SLACK) }
                done.finish()
            }
        }.start()
    }

    private fun check(c: Context) {
        val o = read(c) ?: return
        val now = System.currentTimeMillis()
        val p = Desk.list(o).firstOrNull {
            val at = it.getLong("at")
            at > now && at - lead(o) <= now + SLACK
        } ?: return
        if (p.optString("id").isNotEmpty() && !flies(c, o, p)) return
        if ((clouds(o, p.getLong("at")) ?: 0) < SHUT) post(c, o, p)
    }

    /** Launches slip: by now this one is up, or its pass moves with it. */
    private fun flies(c: Context, o: JSONObject, p: JSONObject): Boolean {
        val l = Desk.get("https://ll.thespacedevs.com/2.3.0/launches/${p.getString("id")}/?mode=list")
            ?: return false
        val net = runCatching { Instant.parse(l.getString("net")).toEpochMilli() }.getOrNull() ?: return false
        val state = l.optJSONObject("status")?.optInt("id") ?: 0
        val late = net - p.getLong("net")
        if (kotlin.math.abs(late) < 150_000L) return state !in setOf(2, 4, 5, 8)
        if (late in 0..SLIP && state !in setOf(2, 4)) {
            val at = p.getLong("at") + late
            p.put("at", at).put("net", net)
            val hm = java.text.SimpleDateFormat("HH:mm", java.util.Locale.ROOT)
            p.put("title", p.getString("title").replace(Regex("\\d{1,2}:\\d{2}"), hm.format(java.util.Date(at))))
            Desk.prefs(c).edit().putString("flybys", o.toString()).commit()
        }
        return false
    }

    /** Percent of the sky covered at that hour, null when nobody knows. */
    private fun clouds(o: JSONObject, at: Long): Int? {
        val h = Desk.get(
            "https://api.open-meteo.com/v1/forecast?latitude=${o.getString("lat")}" +
                "&longitude=${o.getString("lon")}&hourly=cloud_cover&forecast_days=2&timezone=UTC"
        )?.optJSONObject("hourly") ?: return null
        val hour = Instant.ofEpochMilli(at).truncatedTo(ChronoUnit.HOURS).toString().take(16)
        val t = h.optJSONArray("time") ?: return null
        val k = (0 until t.length()).firstOrNull { t.optString(it) == hour } ?: return null
        return h.optJSONArray("cloud_cover")?.optInt(k, 0)
    }

    private fun post(c: Context, o: JSONObject, p: JSONObject) {
        val m = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val b = if (Build.VERSION.SDK_INT >= 26) {
            m.createNotificationChannel(
                NotificationChannel("flyby", o.getString("channel"), NotificationManager.IMPORTANCE_HIGH)
            )
            Notification.Builder(c, "flyby")
        } else {
            @Suppress("DEPRECATION") Notification.Builder(c)
        }
        m.notify(
            4713, b.setSmallIcon(R.drawable.ic_nav_notify)
                .setContentTitle(p.getString("title"))
                .setContentText(p.getString("text"))
                .setColor(0xFF27457E.toInt())
                .setCategory(Notification.CATEGORY_REMINDER)
                .setAutoCancel(true)
                .setTimeoutAfter(maxOf(60_000L, p.getLong("at") + 6 * 60_000L - System.currentTimeMillis()))
                .setContentIntent(
                    PendingIntent.getActivity(
                        c, 81, Desk.open(c, o.getString("link")),
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                )
                .build()
        )
    }

    companion object {
        private const val SLACK = 90_000L
        private const val SHUT = 70

        /** Later than this the sky is no longer the one it was worked out for. */
        private const val SLIP = 40 * 60_000L

        private fun lead(o: JSONObject) = o.getInt("lead") * 60_000L

        private fun read(c: Context) = Desk.prefs(c).getString("flybys", null)?.let(::JSONObject)

        /** Sets the alarm for the first pass due after [from], or none. */
        fun arm(c: Context, from: Long = System.currentTimeMillis()) {
            val m = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val go = PendingIntent.getBroadcast(
                c, 80, Intent(c, FlybyReceiver::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            m.cancel(go)
            val o = read(c) ?: return
            val at = Desk.list(o).map { it.getLong("at") - lead(o) }.filter { it > from }.minOrNull() ?: return
            if (Build.VERSION.SDK_INT < 31 || m.canScheduleExactAlarms()) {
                m.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, go)
            } else {
                m.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, go)
            }
        }
    }
}
