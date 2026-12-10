package pk.ecosafar.ecosafar_drive

import android.app.Application
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * Starts the Flutter engine when the process starts, with or without a screen,
 * so logging continues when the app is closed. If anything goes wrong here the
 * activity simply creates its own engine (normal Flutter start-up).
 */
class App : Application() {
    companion object {
        const val ENGINE_ID = "ecosafar_main"
    }

    override fun onCreate() {
        super.onCreate()
        CrashLog.install(this)
        ensureEngine(this)
    }
}

fun ensureEngine(app: Application): FlutterEngine? {
    return try {
        val cache = FlutterEngineCache.getInstance()
        cache.get(App.ENGINE_ID)?.let { return it }
        val engine = FlutterEngine(app)
        NativeBridge.attach(app, engine)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        cache.put(App.ENGINE_ID, engine)
        engine
    } catch (e: Throwable) {
        Log.e("EcoSafar", "background engine failed", e)
        CrashLog.write(app, "engine start failed", e)
        null
    }
}
