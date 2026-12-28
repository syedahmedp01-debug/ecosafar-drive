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
import java.util.Date
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/** Every quarter of an hour, also with the app closed: has something happened that the owner wants to know? */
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
        private const val CHANNEL = "alerts"
        private const val SILENT = 1800

        private fun store(context: Context) = context.getSharedPreferences("watch", MODE_PRIVATE)

        /** What the page knows: where the box is, the key to the server, which alerts are wanted, and the words for faults. */
        fun remember(context: Context, json: String) {
            store(context).edit().putString("page", json).apply()
            plan(context, JSONObject(json))
        }

        /** The time of the newest event the owner has seen in the app: no notification for it. */
        fun saw(context: Context, t: Long) {
            if (t > store(context).getLong("told", 0)) store(context).edit().putLong("told", t).apply()
        }

        private fun plan(context: Context, page: JSONObject) {
            val jobs = context.getSystemService(JobScheduler::class.java)
            val alerts = page.optJSONObject("alerts") ?: JSONObject()
            val wanted = alerts.keys().asSequence().any { alerts.optInt(it) == 1 } && (page.optString("ip").isNotEmpty() || page.optString("server").isNotEmpty())
            val planned = jobs.allPendingJobs.any { it.id == JOB }
            if (!wanted) return jobs.cancel(JOB)
            if (planned) return
            val job = JobInfo.Builder(JOB, ComponentName(context, Watch::class.java)).setPeriodic(15 * 60 * 1000L).setPersisted(true)
            // any network will do, also a home Wi-Fi whose internet is down: the box is in it
            if (Build.VERSION.SDK_INT >= 28) job.setRequiredNetwork(NetworkRequest.Builder().removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN).build())
            else job.setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            jobs.schedule(job.build())
        }

        /** false: neither the box nor the server has answered. */
        fun look(context: Context): Boolean {
            val keep = store(context)
            val page = try { JSONObject(keep.getString("page", null) ?: return true) } catch (_: JSONException) { return true }
            val alerts = page.optJSONObject("alerts") ?: return true
            val news = (atHome(context, page) ?: fromServer(context, page)) ?: return false
            val told = keep.getLong("told", 0)
            val fresh = (0 until news.events.length()).mapNotNull { news.events.optJSONArray(it) }.filter { it.optLong(1) > told }
            val edit = keep.edit()
            fresh.maxOfOrNull { it.optLong(1) }?.let { edit.putLong("told", it) }
            val lines = ArrayList<String>()
            // the very first look only learns where to start
            if (told > 0) fresh.sortedBy { it.optLong(1) }.mapNotNullTo(lines) { inWords(context, it, alerts, page.optJSONObject("words")) }
            val silent = news.seen > SILENT
            if (silent != keep.getBoolean("silent", false)) {
                edit.putBoolean("silent", silent)
                if (alerts.optInt("lost") == 1) lines += if (silent) "The box has been silent for ${news.seen / 60} minutes. No power there, or no internet." else "The box answers again."
            }
            edit.apply()
            if (lines.isNotEmpty()) show(context, news.name, lines.takeLast(8))
            return true
        }

        private class News(val name: String, val events: JSONArray, val seen: Int)

        private fun atHome(context: Context, page: JSONObject): News? {
            val base = "http://" + page.optString("ip")
            if (!Net.good(base)) return null
            return try {
                val s = JSONObject(Net.call(context, "GET", "$base/api/state?now=${System.currentTimeMillis() / 1000}", ms = 4000).text)  // a box without internet takes its clock from the phone
                if (s.getString("id") != page.optString("id")) return null  // another house has a box at this address too
                News(s.optString("name"), JSONArray(Net.call(context, "GET", "$base/api/events").text), 0)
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
                News(r.optJSONObject("state")?.optString("name") ?: "", r.optJSONArray("events") ?: JSONArray(), r.optInt("seen"))
            } catch (_: JSONException) {
                null
            }
        }

        /** An event is [number, time, code, text], see 65-alerts.js. null: not wanted. */
        private fun inWords(context: Context, e: JSONArray, alerts: JSONObject, words: JSONObject?): String? {
            val text = e.optString(3)
            val at = DateFormat.getTimeFormat(context).format(Date(e.optLong(1) * 1000))
            fun word(kind: String) = words?.optJSONObject(kind)?.optString(text).orEmpty().ifEmpty { text }
            val (kind, line) = when (e.optString(2)) {
                "gridOff" -> "gridOff" to "The grid went off at $at"
                "gridOn" -> "gridOff" to "The grid came back at $at"
                "low" -> "low" to "The battery was down to $text % at $at"
                "fault" -> "fault" to "Fault $text at $at: ${word("fault")}"
                "warn" -> "fault" to "${word("warn")}, at $at"
                "lost" -> "lost" to "The inverter stopped answering at $at"
                "found" -> "lost" to "The inverter answers again since $at"
                else -> return null
            }
            return line.takeIf { alerts.optInt(kind) == 1 }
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
