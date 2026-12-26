package pk.ecosafar.ecosafar_drive

import android.content.Context
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    companion object {
        /** The app's screen while it is visible (for Android's "Turn on" dialogs). */
        @Volatile var current: MainActivity? = null

        /** Keeps the screen on (driving display). [bright] 0..1, or -1 for the phone's own setting. */
        fun screen(on: Boolean, bright: Float) {
            val a = current ?: return
            a.runOnUiThread {
                val w = a.window
                if (on) w.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                else w.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                val p = w.attributes
                p.screenBrightness = if (on && bright in 0f..1f) bright else WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                w.attributes = p
            }
        }
    }

    override fun onResume() {
        super.onResume()
        current = this
        Radios.onScreen(this)
        LoggerService.upgrade(this)
        if (!NativeGps.started) NativeGps.start(applicationContext)
    }

    @Deprecated("Activity result API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (CarCompanion.onResult(applicationContext, requestCode, resultCode)) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onPause() {
        if (current === this) current = null
        super.onPause()
    }

    // Use the engine started with the process; null falls back to a normal engine.
    override fun provideFlutterEngine(context: Context): FlutterEngine? = ensureEngine(application)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeBridge.attach(application, flutterEngine)
    }

    // Closing the screen must not stop the engine: it keeps logging in the background.
    override fun shouldDestroyEngineWithHost(): Boolean = false
}
