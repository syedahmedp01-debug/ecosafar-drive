package pk.ecosafar.inverter

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import android.os.SystemClock
import android.text.format.DateFormat
import android.util.Log
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** Every quarter of an hour, also with the app closed: has something happened that the owner wants to know? What do the widget's numbers say now? */
class Watch : JobService() {
    override fun onStartJob(p: JobParameters): Boolean {
        thread {
            try {
                val waited = awaitNetwork()
                var answered = look(this)
                if (!answered) {
                    Thread.sleep(3000)
                    answered = look(this)
                }
                Log.i("EcoInverter", "looked for news after $waited ms, " + if (answered) "answered" else "no answer")
            } finally {
                Widget.draw(this)
                looked.countDown()
                jobFinished(p, false)
            }
        }
        return true
    }

    /** Since Android 15 an app that is not on the screen has no network. Its job gets it back, but only a moment after it has begun. */
    private fun awaitNetwork(): Long {
        val start = SystemClock.elapsedRealtime()
        if (Build.VERSION.SDK_INT >= 29) {
            val open = CountDownLatch(1)
            val c = object : ConnectivityManager.NetworkCallback() {
                override fun onBlockedStatusChanged(n: Network, blocked: Boolean) { if (!blocked) open.countDown() }
            }
            val m = getSystemService(ConnectivityManager::class.java)
            m.registerDefaultNetworkCallback(c)
            open.await(20, TimeUnit.SECONDS)
            m.unregisterNetworkCallback(c)
        }
        return SystemClock.elapsedRealtime() - start
    }

    override fun onStopJob(p: JobParameters) = false

    companion object {
        private const val JOB = 1
        private const val NOW = 2
        private const val CHANNEL = "alerts"
        private const val SILENT = 1800

        @Volatile private var looked = CountDownLatch(0)  // open when no look is on its way

        fun store(context: Context) = context.getSharedPreferences("watch", MODE_PRIVATE)!!

        /** What the page knows: where the box is, the key to the server, which alerts are wanted, and every word in the owner's language. */
        fun page(context: Context) = try { store(context).getString("page", null)?.let(::JSONObject) } catch (_: JSONException) { null }

        fun remember(context: Context, json: String) {
            store(context).edit().putString("page", json).apply()
            plan(context)
            Widget.draw(context)
        }

        /** The time of the newest event the owner has seen in the app: no notification for it. */
        fun saw(context: Context, t: Long) {
            if (t > store(context).getLong("told", 0)) store(context).edit().putLong("told", t).apply()
        }

        /** Looks from time to time, as long as somebody wants to know: an alert is switched on, or the widget is on the home screen. */
        fun plan(context: Context) {
            val jobs = context.getSystemService(JobScheduler::class.java)
            val page = page(context) ?: return
            val alerts = page.optJSONObject("alerts") ?: JSONObject()
            val wanted = (Widget.placed(context) || alerts.keys().asSequence().any { alerts.optInt(it) == 1 }) && (page.optString("ip").isNotEmpty() || page.optString("server").isNotEmpty())
            val planned = jobs.allPendingJobs.any { it.id == JOB }
            if (!wanted) return jobs.cancel(JOB)
            if (planned) return
            jobs.schedule(job(context, JOB).setPeriodic(15 * 60 * 1000L).setPersisted(true).build())
        }

        /** Looks at once, for the widget. The result opens when it is done. */
        fun now(context: Context): CountDownLatch {
            val jobs = context.getSystemService(JobScheduler::class.java)
            val done = CountDownLatch(1)
            looked = done
            // Android has only so many urgent looks for an app in a day. After that it is a plain one, which may have to wait a little
            if (Build.VERSION.SDK_INT < 31 || jobs.schedule(job(context, NOW).setExpedited(true).build()) != JobScheduler.RESULT_SUCCESS) jobs.schedule(job(context, NOW).build())
            return done
        }

        // any network will do, also a home Wi-Fi whose internet is down: the box is in it
        private fun job(context: Context, id: Int) = JobInfo.Builder(id, ComponentName(context, Watch::class.java)).also {
            if (Build.VERSION.SDK_INT >= 28) it.setRequiredNetwork(NetworkRequest.Builder().removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN).build())
            else it.setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
        }

        /** false: neither the box nor the server has answered. */
        @Synchronized
        fun look(context: Context): Boolean {
            val keep = store(context)
            val page = page(context) ?: return true
            val alerts = page.optJSONObject("alerts") ?: return true
            val words = page.optJSONObject("words") ?: return true
            val say = words.optJSONObject("say") ?: return true  // the app is new and has not been opened yet
            val news = (atHome(context, page) ?: fromServer(context, page)) ?: return false
            Widget.keep(context, news.state, news.state.optLong("age") + news.seen)
            val edit = keep.edit()
            val told = keep.getLong("told", 0).let { if (it > 0) it else System.currentTimeMillis() / 1000 }  // the very first look only learns where to start
            val fresh = (0 until news.events.length()).mapNotNull { news.events.optJSONArray(it) }.filter { it.optLong(1) > told }.sortedBy { it.optLong(1) }
            edit.putLong("told", fresh.lastOrNull()?.optLong(1) ?: told)
            val lines = fresh.mapNotNullTo(ArrayList()) { inWords(context, it, alerts, words) }
            val silent = news.seen > SILENT
            if (silent != keep.getBoolean("silent", false)) {
                edit.putBoolean("silent", silent)
                if (alerts.optInt("lost") == 1) lines += if (silent) say.optString("silent").replace("{n}", "${news.seen / 60}") else say.optString("again")
            }
            edit.apply()
            if (lines.isNotEmpty()) show(context, news.name, lines.takeLast(8))
            return true
        }

        private class News(val state: JSONObject, val events: JSONArray, val seen: Int) { val name: String = state.optString("name") }

        private fun atHome(context: Context, page: JSONObject): News? {
            val base = "http://" + page.optString("ip")
            if (!Net.good(base)) return null
            return try {
                val s = JSONObject(Net.call(context, "GET", "$base/api/state?now=${System.currentTimeMillis() / 1000}", ms = 4000).text)  // a box without internet takes its clock from the phone
                if (s.getString("id") != page.optString("id")) return null  // another house has a box at this address too
                News(s, JSONArray(Net.call(context, "GET", "$base/api/events").text), 0)
            } catch (_: JSONException) {
                null
            }
        }

        private fun fromServer(context: Context, page: JSONObject): News? {
            val url = page.optString("server")
            val token = page.optString("token")
            if (token.isEmpty() || !Net.good(url)) return null
            val ask = JSONObject().put("action", "state").put("quiet", 1).put("token", token).put("box", page.optString("box")).put("events", -1)
            return try {
                val r = JSONObject(Net.call(context, "POST", url, mapOf("Content-Type" to "text/plain"), ask.toString().toByteArray(), 40000).text)
                if (!r.optBoolean("ok")) return null
                News(r.optJSONObject("state") ?: JSONObject(), r.optJSONArray("events") ?: JSONArray(), r.optInt("seen"))
            } catch (_: JSONException) {
                null
            }
        }

        /** "7:30 pm", or as it is said in Urdu, with the part of the day before it. With the day when it is not today's. */
        fun clock(context: Context, words: JSONObject, t: Long): String {
            val c = Calendar.getInstance().apply { timeInMillis = t * 1000 }
            val day = c[Calendar.DAY_OF_YEAR] to c[Calendar.YEAR]
            val now = Calendar.getInstance()
            val hours = words.optJSONArray("hours")
            val time = if (hours == null) DateFormat.getTimeFormat(context).format(Date(t * 1000))
                else hours.optString(c[Calendar.HOUR_OF_DAY]) + String.format(Locale.US, "\u00a0%d:%02d", (c[Calendar.HOUR_OF_DAY] + 11) % 12 + 1, c[Calendar.MINUTE])
            return if (day == now[Calendar.DAY_OF_YEAR] to now[Calendar.YEAR]) time else "\u2066${c[Calendar.DAY_OF_MONTH]}/${c[Calendar.MONTH] + 1}\u2069 $time"
        }

        /** An event is [number, time, code, text], see 65-alerts.js. The sentences come from there too. null: not wanted. */
        private fun inWords(context: Context, e: JSONArray, alerts: JSONObject, words: JSONObject): String? {
            val text = e.optString(3)
            val f = text.split(' ')
            val code = e.optString(2)
            val (kind, sentence) = when (code) {
                "gridOff", "gridOn" -> "gridOff" to code
                "low" -> "low" to code
                "fault", "warn" -> "fault" to code
                "lost", "found" -> "lost" to code
                "off" -> if (f.last() == "battery") "low" to "empty" else if (f.last() == "grid") "gridOff" to "dark" else "lost" to "off"
                "units" -> "units" to if ((f[0].toFloatOrNull() ?: 0f) < (f.last().toFloatOrNull() ?: 0f)) "near" else "over"
                else -> return null
            }
            if (alerts.optInt(kind) != 1) return null
            return words.getJSONObject("say").optString(sentence).replace("{at}", clock(context, words, e.optLong(1))).replace("{from}", clock(context, words, f[0].toLongOrNull() ?: 0))
                .replace("{n}", f[0]).replace("{m}", f.last()).replace("{what}", words.optJSONObject(code)?.optString(text).orEmpty().ifEmpty { text }).ifEmpty { null }
        }

        private fun show(context: Context, name: String, lines: List<String>) {
            val m = context.getSystemService(NotificationManager::class.java)
            val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java).putExtra("tab", "bell").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val b = if (Build.VERSION.SDK_INT >= 26) {
                m.createNotificationChannel(NotificationChannel(CHANNEL, context.getString(R.string.alerts), NotificationManager.IMPORTANCE_HIGH).apply { description = context.getString(R.string.alerts_about) })
                Notification.Builder(context, CHANNEL)
            } else {
                @Suppress("DEPRECATION") Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL)
            }
            b.setSmallIcon(R.drawable.ic_alert).setColor(context.getColor(R.color.accent)).setContentTitle(name.ifEmpty { context.getString(R.string.app_name) })
                .setContentText(lines.last()).setStyle(Notification.BigTextStyle().bigText(lines.joinToString("\n"))).setContentIntent(open).setAutoCancel(true)
            m.notify((System.currentTimeMillis() / 1000).toInt(), b.build())  // each stays until it has been read
        }
    }
}
