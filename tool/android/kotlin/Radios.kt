package pk.ecosafar.ecosafar_drive

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority

/**
 * Keeps Bluetooth and Location on. Android does not let an app switch them on by itself
 * (Android 13+ blocks it), so EcoSafar does the next best thing:
 *  - app open: Android's own one-tap "Turn on" dialog appears at once;
 *  - app closed: an alert that can't be swiped away; one tap turns it on.
 * It checks again every 2 minutes while logging runs, until both are on.
 */
object Radios {
    private const val CHANNEL = "ecosafar_radios"
    private const val ID_BT = 3001
    private const val ID_LOC = 3002
    private val h = Handler(Looper.getMainLooper())
    private var watching = false
    private var app: Context? = null
    private var lastBt: Boolean? = null
    private var lastLoc: Boolean? = null
    private var lastAskBt = 0L
    private var lastAskLoc = 0L

    fun btOn(ctx: Context): Boolean = try {
        val a = (ctx.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter
        a == null || a.isEnabled // a phone without Bluetooth: nothing to ask for
    } catch (_: Exception) {
        true
    }

    fun locOn(ctx: Context): Boolean = try {
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        if (Build.VERSION.SDK_INT >= 28) lm.isLocationEnabled
        else lm.isProviderEnabled(LocationManager.GPS_PROVIDER) || lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
    } catch (_: Exception) {
        true
    }

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            h.postDelayed({ check(c.applicationContext, true) }, 600)
        }
    }

    private val tick = object : Runnable {
        override fun run() {
            app?.let { check(it, false) }
            if (watching) h.postDelayed(this, 120_000)
        }
    }

    /** Starts watching (from the logging service). */
    fun watch(ctx: Context) {
        if (watching) return
        val a = ctx.applicationContext
        app = a
        watching = true
        val f = IntentFilter().apply {
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
            addAction(LocationManager.PROVIDERS_CHANGED_ACTION)
            if (Build.VERSION.SDK_INT >= 19) addAction(LocationManager.MODE_CHANGED_ACTION)
        }
        try {
            if (Build.VERSION.SDK_INT >= 33) a.registerReceiver(receiver, f, Context.RECEIVER_EXPORTED)
            else a.registerReceiver(receiver, f)
        } catch (e: Exception) {
            Log.w("EcoSafar", "radio receiver: ${e.message}")
        }
        h.postDelayed(tick, 3000)
    }

    fun stop() {
        if (!watching) return
        watching = false
        h.removeCallbacks(tick)
        try {
            app?.unregisterReceiver(receiver)
        } catch (_: Exception) {
        }
    }

    /** Checks both. [changed]: a switch was just flipped (ask at once). */
    fun check(ctx: Context, changed: Boolean) {
        val bt = btOn(ctx)
        val loc = locOn(ctx)
        if (bt != lastBt) Log.i("EcoSafar", "RADIOS: Bluetooth ${if (bt) "on" else "off"}")
        if (loc != lastLoc) Log.i("EcoSafar", "RADIOS: Location ${if (loc) "on" else "off"}")
        lastBt = bt
        lastLoc = loc
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val act = MainActivity.current
        if (bt) nm.cancel(ID_BT) else {
            if (act != null) askBluetooth(act, changed) else notifyOff(ctx, ID_BT, "Bluetooth is off",
                "EcoSafar can't read the car's battery. Tap to turn Bluetooth on.", btIntent(ctx))
        }
        if (loc) nm.cancel(ID_LOC) else {
            if (act != null) askLocation(act, changed) else notifyOff(ctx, ID_LOC, "Location is off",
                "Trips and the car's location are not recorded. Tap to turn Location on.", locIntent(ctx))
        }
    }

    /** The app came to the screen: ask for whatever is off. */
    fun onScreen(a: Activity) {
        h.postDelayed({ check(a.applicationContext, true) }, 800)
    }

    private fun askBluetooth(a: Activity, now: Boolean) {
        val t = System.currentTimeMillis()
        if (!now && t - lastAskBt < 60_000) return
        lastAskBt = t
        if (Build.VERSION.SDK_INT >= 31 &&
            a.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) return
        try {
            @Suppress("DEPRECATION")
            a.startActivityForResult(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE), 7101)
        } catch (e: Exception) {
            Log.w("EcoSafar", "bt dialog: ${e.message}")
        }
    }

    private fun askLocation(a: Activity, now: Boolean) {
        val t = System.currentTimeMillis()
        if (!now && t - lastAskLoc < 60_000) return
        lastAskLoc = t
        try {
            // Google's one-tap "Turn on location" dialog
            val req = LocationSettingsRequest.Builder()
                .addLocationRequest(LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 2000).build())
                .setAlwaysShow(true)
                .build()
            LocationServices.getSettingsClient(a).checkLocationSettings(req).addOnFailureListener { e ->
                if (e is ResolvableApiException) {
                    try {
                        e.startResolutionForResult(a, 7102)
                    } catch (_: Exception) {
                        openLocationSettings(a)
                    }
                } else {
                    openLocationSettings(a)
                }
            }
        } catch (e: Throwable) {
            openLocationSettings(a)
        }
    }

    private fun openLocationSettings(a: Activity) {
        try {
            a.startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
        } catch (_: Exception) {
        }
    }

    private fun flags(): Int =
        if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE else PendingIntent.FLAG_UPDATE_CURRENT

    private fun btIntent(ctx: Context): PendingIntent =
        PendingIntent.getActivity(ctx, ID_BT, Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), flags())

    // Opens the app, which then shows Google's one-tap location dialog
    private fun locIntent(ctx: Context): PendingIntent = openAppIntent(ctx, ID_LOC)

    private fun notifyOff(ctx: Context, id: Int, title: String, body: String, tap: PendingIntent) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
            val ch = NotificationChannel(CHANNEL, "Bluetooth and Location off", NotificationManager.IMPORTANCE_HIGH)
            ch.description = "Shown when Bluetooth or Location is off, so the car can't be recorded"
            nm.createNotificationChannel(ch)
        }
        val b = notificationBuilder(ctx, CHANNEL)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(android.app.Notification.BigTextStyle().bigText(body))
            .setSmallIcon(R.drawable.ic_stat_ecosafar)
            .setColor(0xFFFF5A5F.toInt())
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(tap)
        try {
            nm.notify(id, b.build())
        } catch (_: SecurityException) {
        }
    }
}
