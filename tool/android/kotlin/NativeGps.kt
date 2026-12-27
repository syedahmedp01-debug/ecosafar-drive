package pk.ecosafar.ecosafar_drive

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * The phone's location, done natively inside the logging service (v2.5).
 *
 * Before, GPS came from a Flutter plugin that only works once its own helper service is bound to
 * an open screen. After a phone restart, or on phones that close apps hard (Xiaomi, Infinix…),
 * that never happened and the app recorded no location until it was force-stopped and opened.
 *
 * Now the logging service asks Android's LocationManager directly:
 *  - GPS every 2 s (the real track and speed) while the car is on, every 2 min while it is off
 *    ([setActive], v3: a phone that burns its battery on GPS all day closes the app sooner);
 *  - network location (mobile towers / Wi-Fi) every 15 s, used only when GPS has nothing for
 *    a minute, so EcoSafar still gets an approximate position (indoors, tunnels, weak GPS);
 *  - a watchdog every 30 s re-registers if fixes stop, and the reason is reported (diag()).
 * Fixes are kept while the Dart side is not listening yet and delivered when it connects.
 */
object NativeGps {
    private val h = Handler(Looper.getMainLooper())
    private var app: Context? = null
    private var sink: EventChannel.EventSink? = null
    private val queue = ArrayDeque<Map<String, Any?>>()
    var started = false
        private set
    var startedAt = 0L
    var gpsAt = 0L
    var netAt = 0L
    var restarts = 0
    var lastError = ""

    /** The car is on (or it is not known yet): GPS every 2 s. Otherwise every 2 min. */
    private var active = true
    private val gpsEvery get() = if (active) 2000L else 120_000L

    fun setActive(ctx: Context, on: Boolean) {
        if (on == active) return
        active = on
        if (started && permitted(ctx)) register(ctx)
    }

    /** True when the logging service runs with the "location" type (needed for GPS in the background). */
    @Volatile var fgsLocation = false

    private val gpsListener = object : LocationListener {
        override fun onLocationChanged(l: Location) {
            gpsAt = System.currentTimeMillis()
            emit(l, "gps")
        }

        override fun onProviderEnabled(p: String) {}
        override fun onProviderDisabled(p: String) {}
        @Deprecated("old API")
        override fun onStatusChanged(p: String?, s: Int, b: Bundle?) {}
    }

    private val netListener = object : LocationListener {
        override fun onLocationChanged(l: Location) {
            netAt = System.currentTimeMillis()
            // only when GPS has had nothing for a minute: better an approximate place than none
            if (System.currentTimeMillis() - gpsAt > 60_000 + 3 * gpsEvery) emit(l, "network")
        }

        override fun onProviderEnabled(p: String) {}
        override fun onProviderDisabled(p: String) {}
        @Deprecated("old API")
        override fun onStatusChanged(p: String?, s: Int, b: Bundle?) {}
    }

    private val watchdog = object : Runnable {
        override fun run() {
            val c = app
            if (started && c != null) {
                val now = System.currentTimeMillis()
                val since = maxOf(gpsAt, startedAt)
                if (now - since > 120_000 + 3 * gpsEvery) {
                    restarts++
                    Log.i("EcoSafar", "GPS: no fix for ${(now - since) / 1000} s, re-registering (${diagText(c)})")
                    register(c)
                }
            }
            if (started) h.postDelayed(this, 30_000)
        }
    }

    fun attach(ctx: Context, engine: FlutterEngine) {
        app = ctx.applicationContext
        val m = engine.dartExecutor.binaryMessenger
        MethodChannel(m, "ecosafar/gps").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> result.success(start(ctx.applicationContext))
                "stop" -> {
                    stop()
                    result.success(true)
                }
                "active" -> {
                    setActive(ctx.applicationContext, call.argument<Boolean>("on") ?: true)
                    result.success(true)
                }
                "diag" -> result.success(diag(ctx.applicationContext))
                else -> result.notImplemented()
            }
        }
        EventChannel(m, "ecosafar/gps/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                sink = events
                while (queue.isNotEmpty()) events.success(queue.removeFirst())
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
    }

    private fun emit(l: Location, prov: String) {
        val m = mapOf(
            "t" to l.time, "lat" to l.latitude, "lon" to l.longitude,
            "spd" to (if (l.hasSpeed()) l.speed.toDouble() else -1.0),
            "acc" to (if (l.hasAccuracy()) l.accuracy.toDouble() else 999.0),
            "hdg" to (if (l.hasBearing()) l.bearing.toDouble() else 0.0),
            "prov" to prov
        )
        h.post {
            val s = sink
            if (s != null) s.success(m) else {
                queue.addLast(m)
                while (queue.size > 600) queue.removeFirst()
            }
        }
    }

    fun permitted(ctx: Context): Boolean =
        ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            ctx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    /** Starts (or restarts) location updates. Returns a short status. */
    fun start(ctx: Context): String {
        app = ctx.applicationContext
        if (!permitted(ctx)) {
            lastError = "no permission"
            return "no_permission"
        }
        val r = register(ctx)
        if (!started) {
            started = true
            startedAt = System.currentTimeMillis()
            h.removeCallbacks(watchdog)
            h.postDelayed(watchdog, 30_000)
        }
        return r
    }

    @SuppressLint("MissingPermission")
    private fun register(ctx: Context): String {
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        try {
            lm.removeUpdates(gpsListener)
            lm.removeUpdates(netListener)
        } catch (_: Exception) {
        }
        var ok = "started"
        try {
            if (lm.allProviders.contains(LocationManager.GPS_PROVIDER)) {
                lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, gpsEvery, 0f, gpsListener, Looper.getMainLooper())
                lm.getLastKnownLocation(LocationManager.GPS_PROVIDER)?.let {
                    if (System.currentTimeMillis() - it.time < 120_000) emit(it, "gps")
                }
            } else ok = "no_gps_hardware"
        } catch (e: Exception) {
            lastError = "gps: ${e.message}"
            ok = "gps_error"
            Log.w("EcoSafar", "GPS register: ${e.message}")
        }
        try {
            if (lm.allProviders.contains(LocationManager.NETWORK_PROVIDER)) {
                lm.requestLocationUpdates(LocationManager.NETWORK_PROVIDER, if (active) 15_000L else 300_000L, 0f, netListener, Looper.getMainLooper())
            }
        } catch (e: Exception) {
            Log.w("EcoSafar", "network location: ${e.message}")
        }
        Log.i("EcoSafar", "GPS: $ok (${diagText(ctx)})")
        return ok
    }

    fun stop() {
        started = false
        h.removeCallbacks(watchdog)
        val c = app ?: return
        try {
            val lm = c.getSystemService(Context.LOCATION_SERVICE) as LocationManager
            lm.removeUpdates(gpsListener)
            lm.removeUpdates(netListener)
        } catch (_: Exception) {
        }
    }

    /** Everything that decides whether location can work right now. */
    fun diag(ctx: Context): Map<String, Any?> {
        val lm = ctx.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
        val now = System.currentTimeMillis()
        val bg = Build.VERSION.SDK_INT < 29 ||
            ctx.checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED
        return mapOf(
            "fine" to (ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED),
            "coarse" to (ctx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED),
            "background" to bg,
            "gpsOn" to safe { lm.isProviderEnabled(LocationManager.GPS_PROVIDER) },
            "netOn" to safe { lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER) },
            "locationOn" to Radios.locOn(ctx),
            "service" to LoggerService.running,
            "serviceLocation" to fgsLocation,
            "started" to started,
            "gpsAgeS" to (if (gpsAt == 0L) -1 else ((now - gpsAt) / 1000).toInt()),
            "netAgeS" to (if (netAt == 0L) -1 else ((now - netAt) / 1000).toInt()),
            "restarts" to restarts,
            "powerSave" to PhoneHealth.powerSaveReallyOn(ctx, pm),
            "unrestricted" to (Build.VERSION.SDK_INT < 23 || safe { pm.isIgnoringBatteryOptimizations(ctx.packageName) }),
            "brand" to Build.MANUFACTURER,
            "error" to lastError
        )
    }

    fun diagText(ctx: Context): String = diag(ctx).entries.joinToString(" ") { "${it.key}=${it.value}" }

    private fun safe(f: () -> Boolean): Boolean = try {
        f()
    } catch (_: Exception) {
        false
    }
}
