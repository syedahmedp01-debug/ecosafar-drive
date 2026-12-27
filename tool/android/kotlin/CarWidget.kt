package pk.ecosafar.ecosafar_drive

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * The car on the phone's home screen: battery, range, what it is doing, and when that was read. The app
 * sends new values ([show]); the last ones are kept, so the widget is right after a restart too.
 */
class CarWidget : AppWidgetProvider() {
    override fun onUpdate(ctx: Context, mgr: AppWidgetManager, ids: IntArray) = draw(ctx, mgr, ids)
    override fun onAppWidgetOptionsChanged(ctx: Context, mgr: AppWidgetManager, id: Int, o: Bundle?) = draw(ctx, mgr, intArrayOf(id))

    companion object {
        private fun prefs(ctx: Context) = ctx.getSharedPreferences("car_widget", Context.MODE_PRIVATE)
        private fun me(ctx: Context) = ComponentName(ctx, CarWidget::class.java)

        /** Keeps and shows new values. Returns how many widgets there are. */
        fun show(ctx: Context, v: Map<*, *>): Int {
            prefs(ctx).edit().putString("v", JSONObject(v).toString()).apply()
            val mgr = AppWidgetManager.getInstance(ctx) ?: return 0
            val ids = mgr.getAppWidgetIds(me(ctx))
            if (ids.isNotEmpty()) draw(ctx, mgr, ids)
            return ids.size
        }

        /** Android's own question "Add to home screen?". False when this launcher can't do that. */
        fun add(ctx: Context): Boolean {
            if (Build.VERSION.SDK_INT < 26) return false
            val mgr = AppWidgetManager.getInstance(ctx) ?: return false
            return mgr.isRequestPinAppWidgetSupported && mgr.requestPinAppWidget(me(ctx), null, null)
        }

        private fun draw(ctx: Context, mgr: AppWidgetManager, ids: IntArray) {
            val v = try {
                JSONObject(prefs(ctx).getString("v", "{}") ?: "{}")
            } catch (_: Exception) {
                JSONObject()
            }
            for (id in ids) {
                try {
                    val r = if (Build.VERSION.SDK_INT >= 31) {
                        // Android picks the one that fits while the widget is made larger or smaller
                        RemoteViews(mapOf(
                            SizeF(100f, 40f) to view(ctx, v, false, false), SizeF(200f, 40f) to view(ctx, v, true, false),
                            SizeF(100f, 104f) to view(ctx, v, false, true), SizeF(200f, 104f) to view(ctx, v, true, true)))
                    } else {
                        val o = mgr.getAppWidgetOptions(id)
                        view(ctx, v, o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250) >= 200, o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 60) >= 104)
                    }
                    mgr.updateAppWidget(id, r)
                } catch (e: Exception) {
                    android.util.Log.w("EcoSafar", "WIDGET: ${e.message}")
                }
            }
        }

        private fun view(ctx: Context, v: JSONObject, wide: Boolean, tall: Boolean): RemoteViews {
            val r = RemoteViews(ctx.packageName, R.layout.car_widget)
            val soc = if (v.has("soc")) v.optInt("soc").coerceIn(0, 100) else -1
            val state = v.optString("state", "")
            r.setTextViewText(R.id.w_soc, if (soc < 0) "–" else "$soc")
            r.setTextViewText(R.id.w_km, if (v.has("km")) "${v.optInt("km")} km" else "")
            // three bars in three colours, only one of them is shown (works on every Android)
            val use = if (soc in 0..12) R.id.w_red else if (soc in 13..25) R.id.w_amber else R.id.w_green
            for (b in intArrayOf(R.id.w_green, R.id.w_amber, R.id.w_red)) {
                r.setViewVisibility(b, if (b == use) View.VISIBLE else View.GONE)
                r.setProgressBar(b, 100, soc.coerceAtLeast(0), false)
            }
            r.setViewVisibility(R.id.w_bolt, if (v.optBoolean("charging")) View.VISIBLE else View.GONE)
            r.setTextViewText(R.id.w_state, state.ifEmpty { if (wide) "No car connected yet" else "No car yet" })
            val at = v.optLong("at", 0L)
            r.setTextViewText(R.id.w_at, if (at > 0) SimpleDateFormat("EEE HH:mm", Locale.ENGLISH).format(Date(at)) else "")
            r.setViewVisibility(R.id.w_at, if (wide) View.VISIBLE else View.GONE)
            val more = v.optString("more", "")
            r.setTextViewText(R.id.w_more, more)
            r.setViewVisibility(R.id.w_more, if (tall && more.isNotEmpty()) View.VISIBLE else View.GONE)
            r.setContentDescription(android.R.id.background, if (soc < 0) "EcoSafar" else "EcoSafar. Battery $soc percent, ${v.optInt("km")} kilometres. $state")
            r.setOnClickPendingIntent(android.R.id.background, openAppIntent(ctx, 5, if (v.optBoolean("charging")) "charging" else ""))
            return r
        }
    }
}
