package pk.ecosafar.ecosafar_drive

import android.Manifest
import android.app.AlarmManager
import android.app.PendingIntent
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import android.util.Log

/**
 * Brings logging back when the phone has closed the app (it does not survive a "Force stop").
 * Two triggers, both ending in [now]:
 *  - a Bluetooth scan registered with Android itself (not with the app), which fires when the
 *    car's BMS advertises, i.e. nobody is connected to it, even while the app is dead;
 *  - an alarm every 15 minutes.
 */
object Revive {
    private const val ACTION_SCAN = "pk.ecosafar.ecosafar_drive.REVIVE_SCAN"
    private const val ACTION_ALARM = "pk.ecosafar.ecosafar_drive.REVIVE_ALARM"
    private var lastTry = 0L

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("ecosafar", Context.MODE_PRIVATE)

    /** Restarts the logging service if it is not running. */
    fun now(ctx: Context, why: String) {
        val app = ctx.applicationContext
        if (!prefs(app).getBoolean("autostart", false)) return // setup not finished
        if (LoggerService.running) return
        val t = System.currentTimeMillis()
        if (t - lastTry < 20_000) return
        lastTry = t
        val ok = LoggerService.start(app, "EcoSafar Drive", "Starting again…")
        Log.i("EcoSafar", "REVIVE: $why -> ${if (ok) "logging restarted" else "Android refused"}")
        prefs(app).edit().putString("revived_by", "$why|${if (ok) "ok" else "refused"}|$t").apply()
        if (ok && app is android.app.Application) ensureEngine(app)
    }

    /** Called whenever logging runs: keeps the scan and the alarm registered. */
    fun arm(ctx: Context) {
        armAlarm(ctx)
        val mac = prefs(ctx).getString("ble_mac", "") ?: ""
        if (mac.isNotBlank()) armScan(ctx, mac)
    }

    private fun pi(ctx: Context, action: String, code: Int, mutable: Boolean): PendingIntent {
        var f = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= 23) f = f or (if (mutable && Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else PendingIntent.FLAG_IMMUTABLE)
        val i = Intent(ctx, ReviveReceiver::class.java).setAction(action)
        return PendingIntent.getBroadcast(ctx, code, i, f)
    }

    fun armAlarm(ctx: Context) {
        try {
            val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val at = SystemClock.elapsedRealtime() + 15 * 60_000L
            val p = pi(ctx, ACTION_ALARM, 7401, false)
            if (Build.VERSION.SDK_INT >= 23) am.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, p)
            else am.set(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, p)
        } catch (e: Exception) {
            Log.w("EcoSafar", "REVIVE: alarm: ${e.message}")
        }
    }

    private var scanMac = ""

    fun armScan(ctx: Context, mac: String) {
        if (Build.VERSION.SDK_INT < 26) return
        val m = mac.uppercase()
        if (m == scanMac) return
        val ok = if (Build.VERSION.SDK_INT >= 31) ctx.checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED
        else ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!ok) return
        try {
            val sc = (ctx.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter?.bluetoothLeScanner ?: return
            val p = pi(ctx, ACTION_SCAN, 7402, true)
            try {
                sc.stopScan(p)
            } catch (_: Exception) {
            }
            val filters = listOf(ScanFilter.Builder().setDeviceAddress(m).build())
            fun start(b: ScanSettings.Builder): Int = try {
                sc.startScan(filters, b.setScanMode(ScanSettings.SCAN_MODE_LOW_POWER).build(), p)
            } catch (_: Exception) {
                -1
            }
            // Never a report for every advertisement (some modules advertise all the time, that
            // would flood the phone): once per appearance, or else at most one batch per 5 minutes.
            var how = "first match"
            var r = start(ScanSettings.Builder().setCallbackType(ScanSettings.CALLBACK_TYPE_FIRST_MATCH))
            if (r != 0) {
                how = "5-minute batches"
                r = start(ScanSettings.Builder().setReportDelay(5 * 60_000L))
            }
            if (r == 0) scanMac = m
            Log.i("EcoSafar", "REVIVE: watching for BMS $m (${if (r == 0) how else "not supported on this phone, error $r"})")
        } catch (e: Exception) {
            Log.w("EcoSafar", "REVIVE: scan: ${e.message}")
        }
    }

    fun handle(ctx: Context, i: Intent) {
        when (i.action) {
            ACTION_ALARM -> {
                armAlarm(ctx)
                now(ctx, "15-minute check")
            }
            ACTION_SCAN -> now(ctx, "car BMS seen")
        }
    }
}

class ReviveReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, i: Intent) {
        Revive.handle(ctx.applicationContext, i)
    }
}
