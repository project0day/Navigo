package com.navigo.navigo

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/** Where the car was left: marked when its radio lets go of the phone. */
object CarLink {
    const val LINK = "navigo:car"

    fun attach(c: Context, messenger: BinaryMessenger, window: () -> MainActivity?) {
        MethodChannel(messenger, "navigo/car").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "photo" -> window()?.carPhoto(result) ?: result.success(null)
                    "devices" -> {
                        if (allowed(c)) result.success(devices(c))
                        else window()?.askRadio { result.success(if (it) devices(c) else null) }
                            ?: result.success(null)
                    }
                    "watch" -> {
                        val o = JSONObject(call.arguments<Map<String, Any?>>()!!)
                        val e = Desk.prefs(c).edit()
                        if (o.optString("id").isEmpty()) e.remove("carWatch") else e.putString("carWatch", o.toString())
                        e.apply()
                        result.success(true)
                    }
                    "watched" -> result.success(watched(c)?.optString("name") ?: "")
                    "take" -> {
                        val s = Desk.prefs(c).getString("carMark", null)
                        Desk.prefs(c).edit().remove("carMark").apply()
                        val o = s?.let(::JSONObject)
                        result.success(o?.keys()?.asSequence()?.associateWith { o.get(it) })
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("car", e.toString(), null)
            }
        }
    }

    fun watched(c: Context): JSONObject? =
        Desk.prefs(c).getString("carWatch", null)?.let(::JSONObject)

    fun allowed(c: Context) = Build.VERSION.SDK_INT < 31 ||
        ContextCompat.checkSelfPermission(c, Manifest.permission.BLUETOOTH_CONNECT) ==
        PackageManager.PERMISSION_GRANTED

    @SuppressLint("MissingPermission")
    private fun devices(c: Context): List<Map<String, String>> {
        val a = (c.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
        return a?.bondedDevices.orEmpty()
            .map { mapOf("id" to it.address, "name" to (it.name ?: it.address)) }
            .sortedBy { it["name"] }
    }

    fun keep(c: Context, l: Location, old: Boolean) {
        val o = JSONObject().put("lat", l.latitude).put("lon", l.longitude)
            .put("acc", l.accuracy.toDouble()).put("at", System.currentTimeMillis()).put("old", old)
        Desk.prefs(c).edit().putString("carMark", o.toString()).apply()
        val w = watched(c) ?: return
        val m = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val b = if (Build.VERSION.SDK_INT >= 26) {
            m.createNotificationChannel(
                NotificationChannel("car", w.optString("channel", "Navigo"), NotificationManager.IMPORTANCE_DEFAULT)
            )
            Notification.Builder(c, "car")
        } else {
            @Suppress("DEPRECATION") Notification.Builder(c)
        }
        m.notify(
            NOTE, b.setSmallIcon(R.drawable.ic_nav_notify)
                .setContentTitle(w.optString("title"))
                .setContentText(w.optString("text"))
                .setColor(0xFF2F7DE1.toInt())
                .setAutoCancel(true)
                .setContentIntent(
                    PendingIntent.getActivity(
                        c, 80, Desk.open(c, LINK),
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                    )
                )
                .build()
        )
    }

    const val NOTE = 4714
}

class CarReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val w = CarLink.watched(c) ?: return
        @Suppress("DEPRECATION")
        val d = i.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE) ?: return
        if (d.address != w.optString("id")) return
        when (i.action) {
            BluetoothDevice.ACTION_ACL_CONNECTED ->
                (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(CarLink.NOTE)
            BluetoothDevice.ACTION_ACL_DISCONNECTED -> locate(c.applicationContext)
        }
    }

    /** A fresh position within a few seconds, else the last one known. */
    private fun locate(c: Context) {
        if (ContextCompat.checkSelfPermission(c, Manifest.permission.ACCESS_FINE_LOCATION) !=
            PackageManager.PERMISSION_GRANTED
        ) return
        val done = goAsync()
        val m = c.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val h = Handler(Looper.getMainLooper())
        var best: Location? = null
        var over = false
        lateinit var ear: LocationListener
        val end = Runnable {
            if (over) return@Runnable
            over = true
            runCatching { m.removeUpdates(ear) }
            try {
                val old = best == null
                val at = best ?: m.getProviders(true)
                    .mapNotNull { runCatching { m.getLastKnownLocation(it) }.getOrNull() }
                    .filter { System.currentTimeMillis() - it.time < 20 * 60_000L }
                    .maxByOrNull { it.time }
                if (at != null) CarLink.keep(c, at, old)
            } catch (_: SecurityException) {
            } finally {
                done.finish()
            }
        }
        ear = object : LocationListener {
            override fun onLocationChanged(l: Location) {
                if (best == null || l.accuracy < best!!.accuracy) best = l
                if (l.accuracy <= 20) end.run()
            }

            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(p: String?, s: Int, e: Bundle?) = Unit
            override fun onProviderEnabled(p: String) = Unit
            override fun onProviderDisabled(p: String) = Unit
        }
        try {
            for (p in m.getProviders(true)) {
                if (p != LocationManager.PASSIVE_PROVIDER) m.requestLocationUpdates(p, 0L, 0f, ear, Looper.getMainLooper())
            }
        } catch (_: Exception) {
        }
        h.postDelayed(end, 8_000)
    }
}
