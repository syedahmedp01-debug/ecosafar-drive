package pk.ecosafar.ecosafar_drive

import android.app.Application
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

object NativeBridge {
    private val attached = java.util.Collections.newSetFromMap(java.util.WeakHashMap<FlutterEngine, Boolean>())

    fun attach(app: Application, engine: FlutterEngine) {
        synchronized(attached) {
            if (!attached.add(engine)) return // same engine (background start, then the screen): already wired
        }
        try {
            BleChannel.attach(app, engine)
            NativeGps.attach(app, engine)
            NetWatch.attach(app, engine)
        } catch (e: Throwable) {
            CrashLog.write(app, "Bluetooth channel failed", e)
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "ecosafar/native").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "startService" -> {
                        val ok = LoggerService.start(app, call.argument<String>("title") ?: "EcoSafar Drive", call.argument<String>("text") ?: "")
                        result.success(ok)
                    }
                    "updateService" -> {
                        LoggerService.update(app, call.argument<String>("title") ?: "EcoSafar Drive", call.argument<String>("text") ?: "", call.argument<Int>("percent") ?: -1)
                        result.success(true)
                    }
                    "stopService" -> {
                        LoggerService.stop(app)
                        result.success(true)
                    }
                    "serviceRunning" -> result.success(LoggerService.running)
                    "health" -> result.success(PhoneHealth.state(app))
                    "downtime" -> result.success(PhoneHealth.downtime(app))
                    "carSupported" -> result.success(CarCompanion.supported(app))
                    "carPaired" -> result.success(CarCompanion.isAssociated(app, call.argument<String>("mac") ?: ""))
                    "pairCar" -> CarCompanion.associate(app, call.argument<String>("mac") ?: "", call.argument<String>("name") ?: "") {
                        try {
                            result.success(it)
                        } catch (_: Exception) {
                        }
                    }
                    "openAppInfo" -> {
                        CarCompanion.openAppInfo(app)
                        result.success(true)
                    }
                    "online" -> result.success(NetWatch.online(app))
                    "share" -> {
                        // Android's own list of apps to send a text with
                        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, call.argument<String>("text") ?: "")
                        (MainActivity.current ?: app).startActivity(Intent.createChooser(send, call.argument<String>("title")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    }
                    "widget" -> result.success(CarWidget.show(app, call.arguments as? Map<*, *> ?: emptyMap<String, Any>()))
                    "addWidget" -> result.success(CarWidget.add(app))
                    "takePage" -> {
                        result.success(MainActivity.page)
                        MainActivity.page = null
                    }
                    "screen" -> {
                        // the driving display: screen stays on, full screen, brightness for mirror mode
                        MainActivity.screen(call.argument<Boolean>("on") ?: false, (call.argument<Double>("bright") ?: -1.0).toFloat())
                        result.success(true)
                    }
                    "takeCrash" -> result.success(CrashLog.take(app))
                    "deviceInfo" -> result.success(CrashLog.device())
                    "setWakeLock" -> {
                        LoggerService.setWakeLock(app, call.argument<Boolean>("on") ?: false)
                        result.success(true)
                    }
                    "setAutostart" -> {
                        app.getSharedPreferences("ecosafar", Context.MODE_PRIVATE).edit()
                            .putBoolean("autostart", call.argument<Boolean>("on") ?: false).apply()
                        result.success(true)
                    }
                    "alert" -> {
                        Alerts.show(app, call.argument<Int>("id") ?: 1, call.argument<String>("title") ?: "", call.argument<String>("body") ?: "")
                        result.success(true)
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        if (Build.VERSION.SDK_INT >= 23) {
                            val pm = app.getSystemService(Context.POWER_SERVICE) as PowerManager
                            result.success(pm.isIgnoringBatteryOptimizations(app.packageName))
                        } else {
                            result.success(true)
                        }
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        if (Build.VERSION.SDK_INT >= 23) {
                            // The Play Store build does not have this permission (Play policy): there the
                            // app opens its own "App info" page, where the user picks Battery: Unrestricted.
                            val i = if (declares(app, "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"))
                                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:" + app.packageName))
                            else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + app.packageName))
                            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            try {
                                app.startActivity(i)
                            } catch (_: Exception) {
                            }
                        }
                        result.success(true)
                    }
                    "openAutostartSettings" -> result.success(openAutostart(app))
                    "hasAutostartScreen" -> result.success(autostartTarget(app) != null)
                    "takeBootStart" -> result.success(BootReceiver.take(app))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("native", e.message, null)
            }
        }
    }

    private fun declares(ctx: Context, perm: String): Boolean = try {
        @Suppress("DEPRECATION")
        ctx.packageManager.getPackageInfo(ctx.packageName, PackageManager.GET_PERMISSIONS)
            .requestedPermissions?.contains(perm) == true
    } catch (_: Exception) {
        false
    }

    /** Autostart screens of phone brands common in Pakistan. */
    private val targets = listOf(
        "com.transsion.phonemaster" to "com.cyin.himgr.autostart.AutoStartActivity",
        "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
        "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
        "com.coloros.safecenter" to "com.coloros.safecenter.startupapp.StartupAppListActivity",
        "com.oppo.safe" to "com.oppo.safe.permission.startup.StartupAppListActivity",
        "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
        "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity",
        "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        "com.samsung.android.lool" to "com.samsung.android.sm.ui.battery.BatteryActivity"
    )

    /** The first brand autostart screen that exists on this phone (none on Google Pixel). */
    private fun autostartTarget(ctx: Context): Intent? {
        for ((pkg, cls) in targets) {
            val i = Intent().setComponent(ComponentName(pkg, cls)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                if (ctx.packageManager.resolveActivity(i, 0) != null) return i
            } catch (_: Exception) {
            }
        }
        return null
    }

    private fun openAutostart(ctx: Context): Boolean {
        val i = autostartTarget(ctx) ?: return false
        return try {
            ctx.startActivity(i)
            true
        } catch (_: Exception) {
            false
        }
    }
}
