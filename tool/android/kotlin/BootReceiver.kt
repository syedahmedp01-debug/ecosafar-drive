package pk.ecosafar.ecosafar_drive

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Restarts logging after the phone restarts or the app is updated. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val a = intent.action ?: return
        if (a == Intent.ACTION_BOOT_COMPLETED || a == "android.intent.action.QUICKBOOT_POWERON" || a == Intent.ACTION_MY_PACKAGE_REPLACED) {
            val on = ctx.getSharedPreferences("ecosafar", Context.MODE_PRIVATE).getBoolean("autostart", false)
            if (on) LoggerService.start(ctx.applicationContext, "EcoSafar Drive", "Starting…")
        }
    }
}
