package pk.ecosafar.ecosafar_drive

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.os.Build

object Alerts {
    private const val CHANNEL = "ecosafar_alerts"

    fun show(ctx: Context, id: Int, title: String, body: String) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
            val ch = NotificationChannel(CHANNEL, "Battery alerts", NotificationManager.IMPORTANCE_HIGH)
            ch.description = "Low battery, temperature and BMS protection alerts"
            nm.createNotificationChannel(ch)
        }
        val b = notificationBuilder(ctx, CHANNEL)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setSmallIcon(R.drawable.ic_stat_ecosafar)
            .setColor(0xFF6ABF00.toInt())
            .setAutoCancel(true)
            .setContentIntent(openAppIntent(ctx, 1))
        try {
            nm.notify(2000 + id.mod(1000), b.build())
        } catch (_: SecurityException) {
        }
    }
}
