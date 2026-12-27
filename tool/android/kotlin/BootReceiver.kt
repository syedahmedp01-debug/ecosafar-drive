package pk.ecosafar.ecosafar_drive

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.provider.Settings

/** Restarts logging after the phone restarts or the app is updated. */
class BootReceiver : BroadcastReceiver() {
    companion object {
        private fun boots(ctx: Context): Int =
            if (Build.VERSION.SDK_INT >= 24) Settings.Global.getInt(ctx.contentResolver, Settings.Global.BOOT_COUNT, -1) else -1

        /** The phone has restarted and EcoSafar comes up by itself. Android's own job ([SyncJob]) can be
         *  some seconds ahead of the "phone restarted" message, so both say it; it counts once. */
        fun mark(ctx: Context) {
            val p = ctx.getSharedPreferences("ecosafar", Context.MODE_PRIVATE)
            val n = boots(ctx)
            if (n >= 0 && n == p.getInt("boot_seen", -1)) return
            p.edit().putLong("boot_at", System.currentTimeMillis()).apply()
        }

        /**
         * Asked once by the Dart side at its start: did the phone's restart bring the app up? The Dart side can be
         * quicker than Android, which starts the process first and then says why. So the phone's own count of its
         * restarts is looked at as well, unless somebody opened the app (then it did not come up by itself).
         */
        fun take(ctx: Context): Boolean {
            val p = ctx.getSharedPreferences("ecosafar", Context.MODE_PRIVATE)
            val at = p.getLong("boot_at", 0L)
            val n = boots(ctx)
            val seen = p.getInt("boot_seen", -1)
            p.edit().remove("boot_at").putInt("boot_seen", n).apply()
            if (at > 0 && System.currentTimeMillis() - at < 10 * 60_000L) return true
            return n >= 0 && seen >= 0 && n != seen && SystemClock.elapsedRealtime() < 10 * 60_000L && !MainActivity.opened
        }
    }

    override fun onReceive(ctx: Context, intent: Intent) {
        val a = intent.action ?: return
        if (a == Intent.ACTION_BOOT_COMPLETED || a == "android.intent.action.QUICKBOOT_POWERON" || a == Intent.ACTION_MY_PACKAGE_REPLACED) {
            val p = ctx.getSharedPreferences("ecosafar", Context.MODE_PRIVATE)
            if (!p.getBoolean("autostart", false)) return
            if (a != Intent.ACTION_MY_PACKAGE_REPLACED) mark(ctx)
            android.util.Log.i("EcoSafar", "BOOT: $a, starting logging")
            val app = ctx.applicationContext
            val ok = LoggerService.start(app, "EcoSafar Drive", "Starting after restart…")
            if (!ok) CrashLog.write(app, "after restart the logging service could not start", IllegalStateException("Android refused the service: check Location (all the time) and Bluetooth permissions"))
            if (app is android.app.Application) ensureEngine(app)
            Radios.check(app, true)
        }
    }
}
