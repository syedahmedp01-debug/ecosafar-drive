package pk.ecosafar.ecosafar_drive

import android.Manifest
import android.app.ActivityManager
import android.app.NotificationManager
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings

/**
 * What decides whether this phone lets EcoSafar run in the background, and what happened when it
 * did not. Sent to EcoSafar with the data, so the owner sees which customer's phone needs a fix.
 */
object PhoneHealth {
    private val h = Handler(Looper.getMainLooper())
    private var app: Context? = null
    private val beat = object : Runnable {
        override fun run() {
            app?.let { alive(it) }
            h.postDelayed(this, 60_000)
        }
    }

    private fun prefs(ctx: Context) = ctx.getSharedPreferences("ecosafar", Context.MODE_PRIVATE)

    /** Logging runs: write "alive" every minute, so a later start knows how long the app was gone. */
    fun startHeartbeat(ctx: Context) {
        app = ctx.applicationContext
        // keep the start of a real gap (app gone for 3+ min) until the Dart side has reported it
        val p = prefs(ctx)
        val prev = p.getLong("alive_at", 0L)
        if (prev > 0 && System.currentTimeMillis() - prev > 3 * 60_000L && !p.contains("gap_from")) {
            p.edit().putLong("gap_from", prev).apply()
        }
        h.removeCallbacks(beat)
        h.post(beat)
    }

    fun stopHeartbeat(ctx: Context, clean: Boolean) {
        h.removeCallbacks(beat)
        if (clean) prefs(ctx).edit().putLong("alive_at", 0L).apply()
    }

    fun alive(ctx: Context) {
        prefs(ctx).edit().putLong("alive_at", System.currentTimeMillis()).apply()
    }

    /**
     * Battery saver as the user sees it. Some Xiaomi/Redmi (MIUI, HyperOS) phones report
     * isPowerSaveMode = true while their own saver is off, even on the charger. So: never while
     * charging (Android switches the saver off on the charger), and only when the phone's own
     * saver setting agrees (Android's "low_power", or MIUI's "POWER_SAVE_MODE_OPEN").
     */
    fun powerSaveReallyOn(ctx: Context, pm: PowerManager): Boolean {
        val api = try {
            pm.isPowerSaveMode
        } catch (_: Exception) {
            false
        }
        if (!api) return false
        val bm = ctx.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val charging = try {
            bm?.isCharging == true
        } catch (_: Exception) {
            false
        }
        if (charging) return false
        val global = try {
            Settings.Global.getInt(ctx.contentResolver, "low_power", -1)
        } catch (_: Exception) {
            -1
        }
        val miui = try {
            Settings.System.getInt(ctx.contentResolver, "POWER_SAVE_MODE_OPEN", -1)
        } catch (_: Exception) {
            -1
        }
        // a setting that can be read and says "off" wins over the API
        if (global == 0 && miui != 1) return false
        if (miui == 0 && global != 1) return false
        return true
    }

    fun state(ctx: Context): Map<String, Any?> {
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
        val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val bucket = if (Build.VERSION.SDK_INT >= 28) try {
            (ctx.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager).appStandbyBucket
        } catch (_: Exception) {
            -1
        } else -1
        fun granted(p: String) = ctx.checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED
        return mapOf(
            "brand" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "sdk" to Build.VERSION.SDK_INT,
            "unrestricted" to (Build.VERSION.SDK_INT < 23 || try {
                pm.isIgnoringBatteryOptimizations(ctx.packageName)
            } catch (_: Exception) {
                false
            }),
            "bgRestricted" to (Build.VERSION.SDK_INT >= 28 && try {
                am.isBackgroundRestricted
            } catch (_: Exception) {
                false
            }),
            "powerSave" to powerSaveReallyOn(ctx, pm),
            "bucket" to bucket,
            "notifications" to (Build.VERSION.SDK_INT < 24 || nm.areNotificationsEnabled()),
            "location" to (granted(Manifest.permission.ACCESS_FINE_LOCATION) || granted(Manifest.permission.ACCESS_COARSE_LOCATION)),
            "backgroundLocation" to (Build.VERSION.SDK_INT < 29 || granted(Manifest.permission.ACCESS_BACKGROUND_LOCATION)),
            "bluetoothPermission" to (Build.VERSION.SDK_INT < 31 || granted(Manifest.permission.BLUETOOTH_CONNECT)),
            "bluetoothOn" to Radios.btOn(ctx),
            "locationOn" to Radios.locOn(ctx),
            "carPaired" to CarCompanion.associations(ctx).isNotEmpty(),
            "carPairSupported" to CarCompanion.supported(ctx),
            "service" to LoggerService.running,
            "serviceLocation" to NativeGps.fgsLocation
        )
    }

    /**
     * Since the last "alive": when the app was last alive, when the phone started, what woke the
     * app, and Android's own record of why the app's process ended (Android 11+).
     */
    fun downtime(ctx: Context): Map<String, Any?> {
        val p = prefs(ctx)
        val alive = if (p.contains("gap_from")) p.getLong("gap_from", 0L) else p.getLong("alive_at", 0L)
        val revived = p.getString("revived_by", "") ?: ""
        // consumed: the same gap is never reported twice
        // (0 = logging was switched off on purpose: stays 0, nothing to report later either)
        p.edit().remove("revived_by").remove("gap_from")
            .putLong("alive_at", if (alive > 0) System.currentTimeMillis() else 0L).apply()
        val exits = mutableListOf<Map<String, Any?>>()
        if (Build.VERSION.SDK_INT >= 30) {
            try {
                val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                for (e in am.getHistoricalProcessExitReasons(ctx.packageName, 0, 6)) {
                    exits.add(
                        mapOf(
                            "t" to e.timestamp, "reason" to e.reason, "desc" to (e.description ?: ""),
                            "importance" to e.importance, "status" to e.status
                        )
                    )
                }
            } catch (_: Exception) {
            }
        }
        return mapOf(
            "aliveAt" to alive,
            "now" to System.currentTimeMillis(),
            "bootAt" to (System.currentTimeMillis() - SystemClock.elapsedRealtime()),
            "revivedBy" to revived,
            "exits" to exits
        )
    }
}
