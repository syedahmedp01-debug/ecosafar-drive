package pk.ecosafar.inverter

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.window.OnBackInvokedDispatcher
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicBoolean

/**
 * The app is one web page, the same that the box and the server show (inverter/app). This is its window on the phone,
 * and what a web page can not do: find the box, join its Wi-Fi, stay awake for alerts, bring the box a new version.
 */
class MainActivity : Activity() {
    private lateinit var frame: FrameLayout
    private lateinit var web: WebView
    private val pool = Executors.newCachedThreadPool()
    @Volatile private var edges = 0 to 0  // the height of the status bar and of the navigation bar, in the page's pixels
    private var joining: ConnectivityManager.NetworkCallback? = null
    @Volatile private var onScreen = false

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(saved: Bundle?) {
        super.onCreate(saved)
        web = WebView(this)
        web.setBackgroundColor(getColor(R.color.page))
        web.overScrollMode = View.OVER_SCROLL_NEVER
        web.settings.javaScriptEnabled = true
        web.settings.domStorageEnabled = true
        web.settings.textZoom = minOf(web.settings.textZoom, 120)
        web.webViewClient = Client()
        web.addJavascriptInterface(Bridge(), "Native")
        frame = FrameLayout(this)
        frame.addView(web)
        setContentView(frame)
        fullScreen()
        if (Build.VERSION.SDK_INT >= 33) onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, ::back)
        web.loadUrl(PAGE + if (intent.getStringExtra("tab") == "bell") "#bell" else "")
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.getStringExtra("tab") == "bell") web.evaluateJavascript("window.goBack&&(S.link&&!S.screen?showTab('bell'):location.hash='#bell')", null)
    }

    override fun onResume() {
        super.onResume()
        onScreen = true
        web.onResume()
    }

    override fun onPause() {
        onScreen = false
        web.onPause()
        super.onPause()
    }

    override fun onDestroy() {
        leaveBox()
        frame.removeAllViews()
        web.destroy()
        pool.shutdown()
        super.onDestroy()
    }

    @Deprecated("for Android 12 and older")
    @Suppress("DEPRECATION")
    @SuppressLint("GestureBackNavigation")
    override fun onBackPressed() = back()

    private fun back() = web.evaluateJavascript("!!(window.goBack&&goBack())") { if (it != "true") moveTaskToBack(true) }

    // ---------- the page reaches under the status bar and the navigation bar, and is told how far ----------

    @Suppress("DEPRECATION")  // the newer way does not exist on older phones, and the other way round
    private fun fullScreen() {
        if (Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false)
            window.isNavigationBarContrastEnforced = false
            window.attributes = window.attributes.also { it.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS }  // no black bar beside the camera
        } else {
            window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
            if (Build.VERSION.SDK_INT < 27) window.navigationBarColor = Color.BLACK  // its signs can not be made dark there
        }
        frame.setOnApplyWindowInsetsListener { v, i ->
            val all: IntArray
            val keyboard: Int
            if (Build.VERSION.SDK_INT >= 30) {
                val b = i.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                all = intArrayOf(b.left, b.top, b.right, b.bottom)
                keyboard = i.getInsets(WindowInsets.Type.ime()).bottom
            } else {
                all = intArrayOf(i.systemWindowInsetLeft, i.systemWindowInsetTop, i.systemWindowInsetRight, i.stableInsetBottom)
                keyboard = i.systemWindowInsetBottom.let { if (it > all[3]) it else 0 }
            }
            v.setPadding(all[0], 0, all[2], keyboard)
            val d = resources.displayMetrics.density
            edges = (all[1] / d).toInt() to if (keyboard > 0) 0 else (all[3] / d).toInt()
            web.evaluateJavascript("window.setEdges&&setEdges(${edges.first},${edges.second})", null)  // a page that is not there yet asks by itself
            i
        }
    }

    private fun bars(light: Boolean) {
        if (Build.VERSION.SDK_INT >= 30) {
            val both = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
            window.insetsController?.setSystemBarsAppearance(if (light) both else 0, both)
            val dark = resources.getBoolean(R.bool.night)
            val nav = WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
            window.insetsController?.setSystemBarsAppearance(if (dark) 0 else nav, nav)
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_LAYOUT_STABLE or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                or (if (light) View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR else 0)
                or (if (Build.VERSION.SDK_INT >= 27 && !resources.getBoolean(R.bool.night)) View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR else 0))
        }
    }

    // ---------- only our own page is ever shown ----------

    private inner class Client : WebViewClient() {
        override fun shouldInterceptRequest(view: WebView, r: WebResourceRequest): WebResourceResponse {
            if (r.url.toString().substringBefore('#') == PAGE) return WebResourceResponse("text/html", "utf-8", assets.open("index.html"))
            return WebResourceResponse("text/plain", "utf-8", 404, "Not found", emptyMap(), "".byteInputStream())
        }

        override fun shouldOverrideUrlLoading(view: WebView, r: WebResourceRequest): Boolean {
            if (r.url.scheme == "https") start(Intent(Intent.ACTION_VIEW, r.url))  // links open in the browser
            return true
        }

        override fun onRenderProcessGone(view: WebView, d: RenderProcessGoneDetail): Boolean {  // Android took its memory away
            recreate()
            return true
        }
    }

    private fun start(i: Intent) {
        try { startActivity(i) } catch (_: ActivityNotFoundException) { /* no app for it */ }
    }

    // ---------- a new box: join its own Wi-Fi without leaving the app (Android 10 and newer) ----------

    private fun joinBox(id: Int) {
        if (Build.VERSION.SDK_INT < 29) return done(id, Net.Reply(0, ""))
        leaveBox()
        val m = getSystemService(ConnectivityManager::class.java)
        val once = AtomicBoolean()
        val c = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(n: Network) {
                Net.box = n
                if (once.compareAndSet(false, true)) done(id, Net.Reply(200, "true"))
            }

            override fun onUnavailable() {
                if (once.compareAndSet(false, true)) done(id, Net.Reply(0, ""))
            }

            override fun onLost(n: Network) {
                if (Net.box == n) Net.box = null
            }
        }
        joining = c
        val wifi = WifiNetworkSpecifier.Builder().setSsid("EcoSafar-Inverter").setWpa2Passphrase("solar12345").build()
        m.requestNetwork(NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI).removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(wifi).build(), c, 90000)
    }

    private fun leaveBox() {
        joining?.let { getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(it) }
        joining = null
        Net.box = null
    }

    // ---------- what the page can ask for: see 30-links.js ----------

    private fun done(id: Int, r: Net.Reply) {
        val text = JSONObject.quote(r.text).replace("\u2028", "\\u2028").replace("\u2029", "\\u2029")
        runOnUiThread { if (!isDestroyed) web.evaluateJavascript("nativeDone($id,${r.status},$text)", null) }
    }

    private val firmware by lazy { assets.open("firmware.txt").use { it.readBytes().decodeToString().trim() } }

    private val programming = AtomicBoolean()

    private fun tellCable(step: String, percent: Int) = runOnUiThread { if (!isDestroyed) web.evaluateJavascript("cableSays('$step',$percent)", null) }

    private fun stayAwake(on: Boolean) = runOnUiThread { if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }

    /** The page may still ask for something while its window is being closed. */
    private fun work(f: () -> Unit) {
        try { pool.execute(f) } catch (_: RejectedExecutionException) { /* nobody is waiting for it any more */ }
    }

    @Suppress("unused")  // called by the page
    private inner class Bridge {
        @JavascriptInterface
        fun request(id: Int, method: String, url: String, headers: String, body: String, ms: Int) = work {
            val h = JSONObject(headers)
            done(id, Net.call(this@MainActivity, method, url, h.keys().asSequence().associateWith { h.getString(it) }, body.toByteArray(), ms))
        }

        @JavascriptInterface
        fun find(id: Int, ms: Int) = work { done(id, Net.Reply(200, Net.find(this@MainActivity, ms).toString())) }

        @JavascriptInterface
        fun firmware() = firmware

        @JavascriptInterface
        fun sendFirmware(id: Int, base: String, pin: String, chip: String) = work {
            done(id, Net.sendFirmware(this@MainActivity, base, pin, assets.open(if (chip == "esp32s3") "esp32s3.bin" else "esp32.bin").use { it.readBytes() }))
        }

        /** Programs a new ESP32 at the phone's USB port. */
        @JavascriptInterface
        fun program(id: Int) = work {
            if (!programming.compareAndSet(false, true)) return@work done(id, Net.Reply(0, "busy"))
            stayAwake(true)
            try {
                var last = "" to 0
                val (ok, text) = UsbCable.program(this@MainActivity) { step, percent -> if (last != step to percent) { last = step to percent; tellCable(step, percent) } }
                done(id, Net.Reply(if (ok) 200 else 0, text))
            } finally {
                stayAwake(false)
                programming.set(false)
            }
        }

        @JavascriptInterface
        fun hasUsb() = packageManager.hasSystemFeature(PackageManager.FEATURE_USB_HOST)

        @JavascriptInterface
        fun canJoin() = Build.VERSION.SDK_INT >= 29 && packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI)

        @JavascriptInterface
        fun joinBox(id: Int) = runOnUiThread { this@MainActivity.joinBox(id) }

        @JavascriptInterface
        fun leaveBox() = runOnUiThread { this@MainActivity.leaveBox() }

        @JavascriptInterface
        fun remember(json: String) = Watch.remember(this@MainActivity, json)

        /** Only the owner's own look counts: the page may still be running for a while after the app has left the screen. */
        @JavascriptInterface
        fun saw(t: Double) { if (onScreen) Watch.saw(this@MainActivity, t.toLong()) }

        /** The newest reading, for the widget. */
        @JavascriptInterface
        fun live(json: String) = JSONObject(json).let { Widget.keep(this@MainActivity, it, it.optLong("age")) }

        @JavascriptInterface
        fun canPin() = Build.VERSION.SDK_INT >= 26 && getSystemService(AppWidgetManager::class.java)?.isRequestPinAppWidgetSupported == true

        /** The phone asks the owner and puts the widget on the home screen. */
        @JavascriptInterface
        fun pinWidget() = runOnUiThread { if (Build.VERSION.SDK_INT >= 26) getSystemService(AppWidgetManager::class.java)?.requestPinAppWidget(ComponentName(this@MainActivity, Widget::class.java), null, null) }

        @JavascriptInterface
        fun askNotify() = runOnUiThread {
            if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }

        @JavascriptInterface
        fun edges() = "${edges.first} ${edges.second}"

        @JavascriptInterface
        fun bars(light: Boolean) = runOnUiThread { this@MainActivity.bars(light) }

        @JavascriptInterface
        fun share(text: String) = runOnUiThread { start(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null)) }

        @JavascriptInterface
        fun copy(text: String) = runOnUiThread { getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("EcoSafar", text)) }

        @JavascriptInterface
        fun wifiSettings() = runOnUiThread { start(Intent(Settings.ACTION_WIFI_SETTINGS)) }
    }

    private companion object {
        const val PAGE = "https://appassets.androidplatform.net/index.html"
    }
}
