package pk.ecosafar.ecosafar_drive

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Restarts logging after the phone restarts or the app is updated. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val a = intent.action ?: return
        if (a == Intent.ACTION_BOOT_COMPLETED || a == "android.intent.action.QUICKBOOT_POWERON" || a == Intent.ACTION_MY_PACKAGE_REPLACED) {
            val p = ctx.getSharedPreferences("ecosafar", Context.MODE_PRIVATE)
            if (!p.getBoolean("autostart", false)) return
            if (a != Intent.ACTION_MY_PACKAGE_REPLACED) p.edit().putLong("boot_at", System.currentTimeMillis()).apply()
            android.util.Log.i("EcoSafar", "BOOT: $a, starting logging")
            val app = ctx.applicationContext
            val ok = LoggerService.start(app, "EcoSafar Drive", "Starting after restart…")
            if (!ok) CrashLog.write(app, "after restart the logging service could not start", IllegalStateException("Android refused the service: check Location (all the time) and Bluetooth permissions"))
            if (app is android.app.Application) ensureEngine(app)
            Radios.check(app, true)
        }
    }
}
