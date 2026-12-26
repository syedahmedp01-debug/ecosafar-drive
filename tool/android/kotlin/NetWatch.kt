package pk.ecosafar.ecosafar_drive

import android.app.Application
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

/**
 * Data reaches EcoSafar without anybody opening the app or refreshing (v3):
 *  - the moment the phone gets internet, the Dart side is told and uploads what is waiting;
 *  - a job kept by Android itself ([SyncJob]) runs about every 15 minutes when there is internet,
 *    also after a restart of the phone. If the phone had closed the app, the job starts it again.
 */
object NetWatch {
    private val h = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var waiting: String? = null
    private var watching = false
    private const val JOB = 7501

    fun attach(app: Application, engine: FlutterEngine) {
        EventChannel(engine.dartExecutor.binaryMessenger, "ecosafar/wake").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                sink = events
                waiting?.let { events.success(it) }
                waiting = null
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
        watch(app)
        schedule(app)
    }

    /** "net" = internet is back, "job" = Android's own 15-minute job. */
    fun tell(what: String) {
        h.post {
            val s = sink
            if (s != null) s.success(what) else waiting = what
        }
    }

    fun online(ctx: Context): Boolean = try {
        val cm = ctx.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        if (Build.VERSION.SDK_INT >= 23) {
            cm.getNetworkCapabilities(cm.activeNetwork)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
        } else true
    } catch (_: Exception) {
        true
    }

    private fun watch(app: Application) {
        if (watching || Build.VERSION.SDK_INT < 24) return
        try {
            val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                private var ok = false
                override fun onCapabilitiesChanged(n: Network, c: NetworkCapabilities) {
                    // "validated" = the internet really works, not only the Wi-Fi
                    val now = c.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                    if (now && !ok) tell("net")
                    ok = now
                }

                override fun onLost(n: Network) {
                    ok = false
                }
            })
            watching = true
        } catch (e: Exception) {
            Log.w("EcoSafar", "NET: watch: ${e.message}")
        }
    }

    fun schedule(ctx: Context) {
        try {
            val js = ctx.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
            if (Build.VERSION.SDK_INT >= 24 && js.getPendingJob(JOB) != null) return
            val b = JobInfo.Builder(JOB, ComponentName(ctx, SyncJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPersisted(true)
                .setPeriodic(15 * 60_000L)
            js.schedule(b.build())
            Log.i("EcoSafar", "NET: 15-minute job set")
        } catch (e: Exception) {
            Log.w("EcoSafar", "NET: job: ${e.message}")
        }
    }
}

/** Runs about every 15 minutes when there is internet, even if the phone had closed the app. */
class SyncJob : JobService() {
    override fun onStartJob(p: JobParameters?): Boolean {
        val on = getSharedPreferences("ecosafar", Context.MODE_PRIVATE).getBoolean("autostart", false)
        if (!on) return false // setup not finished
        if (SystemClock.elapsedRealtime() < 10 * 60_000L) BootReceiver.mark(applicationContext)
        Revive.now(applicationContext, "15-minute job")
        ensureEngine(application) // the job itself started the process: the Dart side uploads
        NetWatch.tell("job")
        // keep the process awake for the upload, then tell Android that the job is over
        Handler(Looper.getMainLooper()).postDelayed({
            try {
                jobFinished(p, false)
            } catch (_: Exception) {
            }
        }, 45_000)
        return true
    }

    override fun onStopJob(p: JobParameters?): Boolean = false
}
