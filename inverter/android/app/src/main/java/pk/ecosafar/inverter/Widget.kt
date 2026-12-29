package pk.ecosafar.inverter

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.util.Locale
import kotlin.concurrent.thread
import kotlin.math.abs
import kotlin.math.roundToInt

/** Sun, home, battery and grid on the home screen, as the last look found them. A touch opens the app, the arrow looks again. */
class Widget : AppWidgetProvider() {
    override fun onReceive(context: Context, i: Intent) {
        if (i.action != AGAIN) return super.onReceive(context, i)
        draw(context, true)
        val done = Watch.now(context)
        val r: PendingResult? = goAsync()
        thread {
            done.await(9, java.util.concurrent.TimeUnit.SECONDS)  // without any network the look waits, and nothing should turn for ever
            draw(context)
            r?.finish()
        }
    }

    /** Placed on the home screen, or the phone has started again. */
    override fun onUpdate(context: Context, m: AppWidgetManager, ids: IntArray) {
        draw(context)
        Watch.plan(context)
        Watch.now(context)
    }

    override fun onAppWidgetOptionsChanged(context: Context, m: AppWidgetManager, id: Int, o: Bundle) = draw(context)

    override fun onDisabled(context: Context) = Watch.plan(context)

    companion object {
        private const val AGAIN = "again"
        private const val OLD = 2400  // seconds: more than two looks have found nothing

        private fun manager(context: Context): AppWidgetManager? = AppWidgetManager.getInstance(context)
        private fun ids(context: Context) = manager(context)?.getAppWidgetIds(ComponentName(context, Widget::class.java)) ?: IntArray(0)
        fun placed(context: Context) = ids(context).isNotEmpty()

        /** The newest reading of the inverter, from the page or from a look in the background. age: seconds. */
        fun keep(context: Context, state: JSONObject, age: Long) {
            val live = state.optJSONObject("live") ?: return
            val r = JSONObject().put("at", System.currentTimeMillis() / 1000 - age).put("live", live).put("today", state.optJSONArray("today") ?: JSONArray()).put("name", state.optString("name"))
            Watch.store(context).edit().putString("reading", r.toString()).apply()
            draw(context)
        }

        fun draw(context: Context, busy: Boolean = false) {
            val m = manager(context) ?: return
            for (id in ids(context)) m.updateAppWidget(id, views(context, m.getAppWidgetOptions(id), busy))
        }

        internal fun views(context: Context, size: Bundle, busy: Boolean): RemoteViews {
            val width = size.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)  // as wide and as high as it is with the phone upright, 0: not known
            val height = size.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            val small = width in 1..219
            val v = RemoteViews(context.packageName, if (small) R.layout.widget_small else R.layout.widget)
            val now = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            v.setOnClickPendingIntent(android.R.id.background, PendingIntent.getActivity(context, 1, Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), now))
            v.setOnClickPendingIntent(R.id.again, PendingIntent.getBroadcast(context, 1, Intent(context, Widget::class.java).setAction(AGAIN), now))
            v.setViewVisibility(R.id.again, if (busy) View.INVISIBLE else View.VISIBLE)
            v.setViewVisibility(R.id.busy, if (busy) View.VISIBLE else View.GONE)

            val page = Watch.page(context)
            val words = page?.optJSONObject("words")
            val tile = words?.optJSONObject("tile")
            val reading = try { JSONObject(Watch.store(context).getString("reading", "") ?: "") } catch (_: JSONException) { null }
            val known = tile != null && reading != null
            v.setViewVisibility(R.id.numbers, if (known) View.VISIBLE else View.GONE)
            v.setViewVisibility(R.id.empty, if (known) View.GONE else View.VISIBLE)
            v.setTextViewText(R.id.name, context.getString(R.string.app_name))
            v.setTextViewText(R.id.time, "")
            if (tile == null || reading == null) return v

            val urdu = words.has("hours")
            v.setInt(android.R.id.background, "setLayoutDirection", if (urdu) View.LAYOUT_DIRECTION_RTL else View.LAYOUT_DIRECTION_LTR)
            // as much as there is room for, the less important first to go
            val scale = context.resources.configuration.fontScale
            val word = (if (urdu) 24 else 18) * scale
            val room = 100 + 2 * word  // what everything but the numbers takes of the height
            val number = when {  // so that "1.7 kW" fits, and larger where there is room
                small || width == 0 -> 18 * scale
                else -> minOf(maxOf(18 * scale, (height - room) / 1.34f), 24 * scale, (width - 32) / 4 / 3.4f)
            }
            val top = 58 + 1.34f * number  // the border, the first line and one line of numbers
            fun room(id: Int, needs: Float) = v.setViewVisibility(id, if (height == 0 || height >= needs) View.VISIBLE else View.GONE)
            val names = listOf(R.id.solar_name, R.id.home_name, R.id.batt_name, R.id.grid_name)
            if (small) {
                for (n in names) v.setViewVisibility(n, if (width >= 54 + 94 * scale) View.VISIBLE else View.GONE)
                room(R.id.row_home, top + 48 * scale)
                room(R.id.row_grid, top + 72 * scale)
                room(R.id.level, top + 72 * scale + 14)
            } else {
                for (n in listOf(R.id.solar, R.id.home, R.id.batt, R.id.grid)) v.setTextViewTextSize(n, TypedValue.COMPLEX_UNIT_DIP, number)
                for (n in names) room(n, top + 22 + word)
                room(R.id.level, top + 36 + word)
                room(R.id.today, top + 42 + 2 * word)
            }
            val live = reading.getJSONObject("live")
            val soc = live.optDouble("soc")
            val batt = live.optDouble("battW", 0.0)
            val there = live.optDouble("gridV", 0.0) > 90
            val at = Watch.clock(context, words, reading.optLong("at"))
            val old = System.currentTimeMillis() / 1000 - reading.optLong("at") > OLD
            v.setTextViewText(R.id.name, reading.optString("name").let { if (it.isEmpty() || it == "My inverter") tile.optString("mine") else it })
            v.setTextViewText(R.id.time, if (old) tile.optString("old").replace("{at}", at) else at)
            v.setContentDescription(R.id.again, tile.optString("again"))
            v.setTextViewText(R.id.solar, watt(live.optDouble("solarW")))
            v.setTextViewText(R.id.home, watt(live.optDouble("loadW")))
            v.setTextViewText(R.id.batt, if (soc.isNaN()) amount("%.1f", live.optDouble("battV"), "V") else amount("%.0f", soc, "%"))
            v.setProgressBar(R.id.level, 100, if (soc.isNaN()) 0 else soc.roundToInt(), false)
            v.setTextViewText(R.id.grid, tile.optString(if (there) "on" else "off"))
            v.setTextViewText(R.id.solar_name, tile.optString("solar"))
            v.setTextViewText(R.id.home_name, tile.optString("home"))
            v.setTextViewText(R.id.batt_name, tile.optString(if (batt > 40) "charging" else if (batt < -40) "giving" else "batt"))
            v.setTextViewText(R.id.grid_name, tile.optString("grid"))
            v.setTextViewText(R.id.today, tile.optString("today").replace("{n}", String.format(Locale.US, "%.1f", (reading.getJSONArray("today").optDouble(1, 0.0)) / 1000)))
            return v
        }

        private fun watt(w: Double) = if (abs(w) < 999.5) amount("%.0f", w, "W") else amount("%.1f", w / 1000, "kW")

        /** A number and its unit read from left to right, in Urdu too. */
        private fun amount(form: String, n: Double, unit: String) = if (n.isNaN()) "–" else "\u2066" + String.format(Locale.US, form, n) + "\u00a0" + unit + "\u2069"
    }
}
