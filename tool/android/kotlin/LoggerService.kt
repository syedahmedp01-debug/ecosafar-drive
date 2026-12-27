package pk.ecosafar.ecosafar_drive

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.PowerManager

@Suppress("DEPRECATION")
fun notificationBuilder(ctx: Context, channel: String): Notification.Builder =
    if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, channel) else Notification.Builder(ctx)

/** Opens the app, on [page] if one is given (see MainActivity.page). */
fun openAppIntent(ctx: Context, code: Int, page: String = ""): PendingIntent {
    val open = Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP).putExtra("page", page)
    val flags = if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE else PendingIntent.FLAG_UPDATE_CURRENT
    return PendingIntent.getActivity(ctx, code, open, flags)
}

/** Foreground service that keeps the app process (and its Bluetooth and GPS) alive. */
class LoggerService : Service() {
    companion object {
        const val CHANNEL = "ecosafar_logging"
        const val ID = 1001
        @Volatile var running = false
        @Volatile var title = "EcoSafar Drive"
        @Volatile var text = "Logging battery and trips"
        @Volatile private var charge = -1 // 0-100 while the car charges next to the phone, else -1
        private var wakeLock: PowerManager.WakeLock? = null

        /** Foreground-service types this phone allows right now (Android 14 checks permissions first). */
        fun allowedTypes(ctx: Context): Int {
            if (Build.VERSION.SDK_INT < 29) return 0
            var type = 0
            val bt = Build.VERSION.SDK_INT < 31 ||
                ctx.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
            if (bt) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
            val loc = ctx.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                ctx.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
            if (loc) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            return type
        }

        /** Returns false when Android would not allow the service (missing permission or app in background). */
        fun start(ctx: Context, t: String, x: String): Boolean {
            title = t
            text = x
            if (running) {
                update(ctx, t, x)
                return true
            }
            if (Build.VERSION.SDK_INT >= 29 && allowedTypes(ctx) == 0) return false
            val i = Intent(ctx, LoggerService::class.java)
            return try {
                if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
                true
            } catch (_: Exception) {
                false // Android refused (app in background); it starts next time the app opens
            }
        }

        fun update(ctx: Context, t: String, x: String, percent: Int = -1) {
            title = t
            text = x
            charge = percent
            if (!running) return
            val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            try {
                nm.notify(ID, build(ctx))
            } catch (_: Exception) {
            }
        }

        fun stop(ctx: Context) {
            PhoneHealth.stopHeartbeat(ctx, true) // stopped on purpose: not a gap to report
            ctx.stopService(Intent(ctx, LoggerService::class.java))
        }

        /** App on screen: if the service runs without location (e.g. after a restart), start it again
         *  with location now that Android allows it. It then keeps GPS in the background. */
        fun upgrade(ctx: Context) {
            if (!running || NativeGps.fgsLocation || !NativeGps.permitted(ctx) || Build.VERSION.SDK_INT < 29) return
            try {
                ctx.startForegroundService(Intent(ctx, LoggerService::class.java))
                android.util.Log.i("EcoSafar", "GPS: service upgraded to location")
            } catch (_: Exception) {
            }
        }

        @Synchronized
        fun setWakeLock(ctx: Context, on: Boolean) {
            if (on) {
                if (wakeLock?.isHeld == true) return
                val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
                val wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ecosafar:logging")
                wl.setReferenceCounted(false)
                wl.acquire(6 * 60 * 60 * 1000L)
                wakeLock = wl
            } else {
                wakeLock?.let { if (it.isHeld) it.release() }
                wakeLock = null
            }
        }

        fun build(ctx: Context): Notification {
            if (Build.VERSION.SDK_INT >= 26) {
                val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                if (nm.getNotificationChannel(CHANNEL) == null) {
                    val ch = NotificationChannel(CHANNEL, "Battery & trip logging", NotificationManager.IMPORTANCE_LOW)
                    ch.description = "Shown while EcoSafar Drive records the battery and trips"
                    ch.setShowBadge(false)
                    nm.createNotificationChannel(ch)
                }
            }
            val b = notificationBuilder(ctx, CHANNEL)
                .setContentTitle(title)
                .setContentText(text)
                .setSmallIcon(R.drawable.ic_stat_ecosafar)
                .setColor(0xFF6ABF00.toInt())
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .setContentIntent(openAppIntent(ctx, 0, if (charge >= 0) "charging" else ""))
            if (charge >= 0) charging(b)
            if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            return b.build()
        }

        /** A charge has a beginning and an end: a bar shows how far it is. From Android 16 on it is a
         *  "live update", with the percentage in the status bar and on the locked screen. */
        private fun charging(b: Notification.Builder) {
            if (Build.VERSION.SDK_INT < 36) {
                b.setProgress(100, charge, false)
                return
            }
            b.setStyle(Notification.ProgressStyle().setProgress(charge)
                .addProgressSegment(Notification.ProgressStyle.Segment(100).setColor(0xFF6ABF00.toInt())))
            b.setShortCriticalText("$charge%")
            b.addExtras(Bundle().apply { putBoolean("android.requestPromotedOngoing", true) })
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = build(this)
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                val all = allowedTypes(this)
                try {
                    startForeground(ID, n, all)
                    NativeGps.fgsLocation = all and ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION != 0
                } catch (_: Exception) {
                    // e.g. started after a restart without "Location: all the time": Bluetooth logging only
                    // until the app is opened once (MainActivity then upgrades the service, see upgrade())
                    startForeground(ID, n, all and ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
                    NativeGps.fgsLocation = false
                    android.util.Log.w("EcoSafar", "GPS: service started without location (background permission?)")
                }
            } else {
                startForeground(ID, n)
                NativeGps.fgsLocation = true
            }
            running = true
            Radios.watch(this)
            NativeGps.start(this)
            PhoneHealth.startHeartbeat(this)
        } catch (e: Exception) {
            CrashLog.write(this, "service could not start", e)
            running = false
            stopSelf()
            return START_NOT_STICKY
        }
        ensureEngine(application) // after a restart by the system, make sure the Dart side runs
        try {
            BleLink.init(application)
            BleLink.resume() // keep the BMS link up even before the Dart side is ready
        } catch (e: Exception) {
            CrashLog.write(this, "Bluetooth resume failed", e)
        }
        try {
            Revive.arm(this) // come back by itself if the phone closes the app
        } catch (e: Exception) {
            android.util.Log.w("EcoSafar", "revive arm: ${e.message}")
        }
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        Radios.stop()
        NativeGps.stop()
        PhoneHealth.stopHeartbeat(this, false)
        setWakeLock(this, false)
        super.onDestroy()
    }
}
