package pk.ecosafar.ecosafar_drive

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    // Use the engine started with the process; null falls back to a normal engine.
    override fun provideFlutterEngine(context: Context): FlutterEngine? = ensureEngine(application)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeBridge.attach(application, flutterEngine)
    }

    // Closing the screen must not stop the engine: it keeps logging in the background.
    override fun shouldDestroyEngineWithHost(): Boolean = false
}
