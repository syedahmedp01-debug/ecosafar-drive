package pk.ecosafar.ecosafar_drive

import android.content.Context
import android.os.Build
import android.util.Log
import java.io.File

/** Saves the last native crash so the app can show it and send it to EcoSafar. */
object CrashLog {
    private const val FILE = "last_crash.txt"

    fun install(ctx: Context) {
        val prev = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            write(ctx, "crash in ${t.name}", e)
            prev?.uncaughtException(t, e)
        }
    }

    fun write(ctx: Context, what: String, e: Throwable) {
        try {
            File(ctx.filesDir, FILE).writeText(
                "${System.currentTimeMillis()}\n$what\n${device()}\n${Log.getStackTraceString(e)}"
            )
        } catch (_: Throwable) {
        }
    }

    fun take(ctx: Context): String? {
        return try {
            val f = File(ctx.filesDir, FILE)
            if (!f.exists()) return null
            val s = f.readText()
            f.delete()
            s
        } catch (_: Throwable) {
            null
        }
    }

    fun device(): String =
        "${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})"
}
