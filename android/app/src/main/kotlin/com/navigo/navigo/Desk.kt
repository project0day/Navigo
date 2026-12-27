package com.navigo.navigo

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.location.Location
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.DateFormat
import java.time.Instant
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/** Launcher buttons, the widget and the reminder to leave. */
object Desk {
    private fun icon(id: String) = when (id) {
        "home" -> R.drawable.ic_desk_home
        "work" -> R.drawable.ic_desk_work
        else -> R.drawable.ic_desk_car
    }

    fun prefs(c: Context): SharedPreferences = c.getSharedPreferences("desk", Context.MODE_PRIVATE)

    fun attach(c: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "navigo/desk").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "places" -> {
                        prefs(c).edit().putString("places", JSONObject(call.arguments<Map<String, Any?>>()!!).toString())
                            .remove("times").apply()
                        shortcuts(c)
                        refresh(c)
                    }
                    "remind" -> {
                        prefs(c).edit().putString("remind", JSONObject(call.arguments<Map<String, Any?>>()!!).toString()).apply()
                        LeaveReceiver.arm(c)
                    }
                    "forget" -> LeaveReceiver.forget(c)
                    "flybys" -> {
                        prefs(c).edit().putString("flybys", JSONObject(call.arguments<Map<String, Any?>>()!!).toString()).apply()
                        FlybyReceiver.arm(c)
                    }
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(true)
            } catch (e: Exception) {
                result.error("desk", e.toString(), null)
            }
        }
    }

    fun open(c: Context, link: String): Intent = Intent(c, MainActivity::class.java)
        .setAction(Intent.ACTION_VIEW).setData(Uri.parse(link))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    fun places(c: Context): JSONObject =
        JSONObject(prefs(c).getString("places", null) ?: "{}")

    fun list(o: JSONObject): List<JSONObject> {
        val a = o.optJSONArray("list") ?: JSONArray()
        return (0 until a.length()).map(a::getJSONObject)
    }

    private fun shortcuts(c: Context) {
        if (Build.VERSION.SDK_INT < 25) return
        val m = c.getSystemService(ShortcutManager::class.java) ?: return
        m.dynamicShortcuts = list(places(c)).mapIndexed { i, p ->
            ShortcutInfo.Builder(c, p.getString("id"))
                .setShortLabel(p.getString("title"))
                .setIcon(Icon.createWithResource(c, icon(p.getString("id"))))
                .setRank(i)
                .setIntent(open(c, p.getString("link")))
                .build()
        }
    }

    fun refresh(c: Context) {
        val m = AppWidgetManager.getInstance(c)
        val ids = m.getAppWidgetIds(ComponentName(c, DeskWidget::class.java))
        if (ids.isEmpty()) return
        c.sendBroadcast(
            Intent(c, DeskWidget::class.java).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        )
    }

    fun draw(c: Context, ids: IntArray, times: Map<String, String>) {
        val o = places(c)
        val list = list(o)
        val v = RemoteViews(c.packageName, R.layout.desk_widget)
        val tiles = listOf(
            intArrayOf(R.id.tile0, R.id.icon0, R.id.name0, R.id.time0),
            intArrayOf(R.id.tile1, R.id.icon1, R.id.name1, R.id.time1),
            intArrayOf(R.id.tile2, R.id.icon2, R.id.name2, R.id.time2),
        )
        for ((i, t) in tiles.withIndex()) {
            val p = list.getOrNull(i)
            v.setViewVisibility(t[0], if (p == null) View.GONE else View.VISIBLE)
            if (p == null) continue
            val id = p.getString("id")
            val time = times[id].orEmpty()
            v.setImageViewResource(t[1], icon(id))
            v.setTextViewText(t[2], p.getString("title"))
            v.setTextViewText(t[3], time)
            v.setViewVisibility(t[3], if (time.isEmpty()) View.GONE else View.VISIBLE)
            v.setOnClickPendingIntent(
                t[0], PendingIntent.getActivity(
                    c, 70 + i, open(c, p.getString("link")),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
            )
        }
        v.setViewVisibility(R.id.empty, if (list.isEmpty()) View.VISIBLE else View.GONE)
        v.setTextViewText(R.id.empty, o.optString("empty", "Navigo"))
        v.setOnClickPendingIntent(
            R.id.empty, PendingIntent.getActivity(
                c, 79, Intent(c, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
            )
        )
        AppWidgetManager.getInstance(c).updateAppWidget(ids, v)
    }

    /** Travel times from the last known position, empty when it is unknown. */
    fun times(c: Context): Map<String, String> {
        val o = places(c)
        val list = list(o)
        val here = position(c) ?: return emptyMap()
        val out = HashMap<String, String>()
        for ((foot, part) in list.groupBy { it.getString("id") == "car" }) {
            val pts = part.joinToString(";") { "${it.getDouble("lon")},${it.getDouble("lat")}" }
            val base = if (foot) "routed-foot" else "routed-car"
            val row = get(
                "https://routing.openstreetmap.de/$base/table/v1/driving/" +
                    "%.5f,%.5f;".format(Locale.US, here.longitude, here.latitude) +
                    "$pts?sources=0&annotations=duration"
            )?.optJSONArray("durations")?.optJSONArray(0) ?: continue
            for ((i, p) in part.withIndex()) {
                val far = FloatArray(1)
                Location.distanceBetween(
                    here.latitude, here.longitude, p.getDouble("lat"), p.getDouble("lon"), far
                )
                val s = row.optDouble(i + 1)
                if (far[0] < 150) out[p.getString("id")] = o.optString("near")
                else if (!s.isNaN()) out[p.getString("id")] = span(o, s)
            }
        }
        return out
    }

    private fun span(o: JSONObject, s: Double): String {
        val m = maxOf(1, (s / 60).roundToInt())
        return if (m < 60) "$m ${o.optString("min")}"
        else "${m / 60} ${o.optString("hour")} ${m % 60} ${o.optString("min")}"
    }

    private fun position(c: Context): Location? {
        if (ContextCompat.checkSelfPermission(c, Manifest.permission.ACCESS_COARSE_LOCATION) !=
            PackageManager.PERMISSION_GRANTED
        ) return null
        val m = c.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return try {
            m.getProviders(true).mapNotNull { runCatching { m.getLastKnownLocation(it) }.getOrNull() }
                .filter { System.currentTimeMillis() - it.time < 3 * 3_600_000L }
                .maxByOrNull { it.time }
        } catch (_: SecurityException) {
            null
        }
    }

    fun get(url: String): JSONObject? = try {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 3000
        c.readTimeout = 4000
        c.setRequestProperty("User-Agent", "nav/1.0")
        try {
            if (c.responseCode == 200) JSONObject(c.inputStream.bufferedReader().readText()) else null
        } finally {
            c.disconnect()
        }
    } catch (_: Exception) {
        null
    }
}

class DeskWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) {
        val saved = JSONObject(Desk.prefs(c).getString("times", null) ?: "{}")
        val old = saved.keys().asSequence().associateWith { saved.getString(it) }
        Desk.draw(c, ids, old)
        val done = goAsync()
        Thread {
            try {
                val now = Desk.times(c)
                Desk.prefs(c).edit().putString("times", JSONObject(now as Map<*, *>).toString()).apply()
                Desk.draw(c, ids, now)
            } catch (_: Exception) {
            } finally {
                done.finish()
            }
        }.start()
    }
}

/** Wakes up before it is time to leave and looks whether the ride is late. */
class LeaveReceiver : BroadcastReceiver() {

    override fun onReceive(c: Context, i: Intent) {
        if (i.action == Intent.ACTION_BOOT_COMPLETED) return arm(c)
        val done = goAsync()
        Thread {
            try {
                check(c)
            } catch (_: Exception) {
            } finally {
                done.finish()
            }
        }.start()
    }

    private fun check(c: Context) {
        val o = read(c) ?: return
        val run = if (o.optString("trip").isEmpty()) null else Desk.get(
            "https://api.transitous.org/api/v2/trip?tripId=" + Uri.encode(o.getString("trip"))
        )
        val late = delay(run, o)
        if (late == null) return post(c, o, o.getString("gone"))
        val leave = o.getLong("leave") + late
        val due = leave - o.getInt("lead") * 60_000L
        if (due - System.currentTimeMillis() > 60_000) return alarm(c, due)
        val f = DateFormat.getTimeInstance(DateFormat.SHORT)
        var text = o.getString("text").replace("{t}", f.format(Date(leave)))
            .replace("{b}", f.format(Date(o.getLong("board") + late)))
        if (late >= 60_000) text += " · " + o.getString("late").replace("{d}", "${late / 60_000}")
        post(c, o, text)
    }

    private fun post(c: Context, o: JSONObject, text: String) {
        val m = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val b = if (Build.VERSION.SDK_INT >= 26) {
            m.createNotificationChannel(
                NotificationChannel("leave", o.getString("channel"), NotificationManager.IMPORTANCE_HIGH)
            )
            Notification.Builder(c, "leave")
        } else {
            @Suppress("DEPRECATION") Notification.Builder(c)
        }
        m.notify(
            4712, b.setSmallIcon(R.drawable.ic_nav_notify)
                .setContentTitle(o.getString("title"))
                .setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setColor(0xFF1FA463.toInt())
                .setCategory(Notification.CATEGORY_REMINDER)
                .setAutoCancel(true)
                .setContentIntent(
                    PendingIntent.getActivity(
                        c, 78, Desk.open(c, o.getString("link")),
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                )
                .build()
        )
        Desk.prefs(c).edit().remove("remind").apply()
    }

    companion object {
        private fun read(c: Context) =
            Desk.prefs(c).getString("remind", null)?.let(::JSONObject)

        private fun intent(c: Context) = PendingIntent.getBroadcast(
            c, 77, Intent(c, LeaveReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        private fun alarm(c: Context, at: Long) {
            val m = c.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val exact = Build.VERSION.SDK_INT < 31 || m.canScheduleExactAlarms()
            if (exact) m.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent(c))
            else m.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent(c))
        }

        fun arm(c: Context) {
            val o = read(c) ?: return
            val leave = o.getLong("leave")
            if (leave < System.currentTimeMillis()) return forget(c)
            alarm(c, maxOf(System.currentTimeMillis() + 1000, leave - o.getInt("lead") * 60_000L))
        }

        fun forget(c: Context) {
            Desk.prefs(c).edit().remove("remind").apply()
            (c.getSystemService(Context.ALARM_SERVICE) as AlarmManager).cancel(intent(c))
        }

        /** Milliseconds behind the timetable, null for a cancelled ride. */
        fun delay(run: JSONObject?, o: JSONObject): Long? {
            val leg = run?.optJSONArray("legs")?.optJSONObject(0) ?: return 0
            if (leg.optBoolean("cancelled")) return null
            if (!leg.optBoolean("realTime")) return 0
            val mid = leg.optJSONArray("intermediateStops") ?: JSONArray()
            val stops = listOfNotNull(leg.optJSONObject("from")) +
                (0 until mid.length()).map(mid::getJSONObject)
            fun time(s: JSONObject, k: String) =
                runCatching { Instant.parse(s.getString(k)).toEpochMilli() }.getOrNull()
            val board = o.getLong("board")
            val s = stops.filter {
                abs(it.optDouble("lat") - o.getDouble("lat")) < 0.004 &&
                    abs(it.optDouble("lon") - o.getDouble("lon")) < 0.006 &&
                    time(it, "scheduledDeparture") != null
            }.minByOrNull { abs(time(it, "scheduledDeparture")!! - board) } ?: return 0
            if (s.optBoolean("cancelled")) return null
            val now = time(s, "departure") ?: return 0
            return maxOf(0, now - time(s, "scheduledDeparture")!!)
        }
    }
}
