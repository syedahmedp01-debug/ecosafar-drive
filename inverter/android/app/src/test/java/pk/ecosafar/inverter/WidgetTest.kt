package pk.ecosafar.inverter

import android.app.Application
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.net.ConnectivityManager
import android.net.Network
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.View.MeasureSpec
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.widget.TextView
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadow.api.Shadow
import java.io.File

/** The widget on the home screen, with the words the page gives it: see test/phone.sh. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 35])
class WidgetTest {
    private val app: Context get() = RuntimeEnvironment.getApplication()
    private val widgets: AppWidgetManager get() = app.getSystemService(AppWidgetManager::class.java)
    private val jobs: JobScheduler get() = app.getSystemService(JobScheduler::class.java)
    private var id = 0
    private fun place() { id = shadowOf(widgets).createWidget(Widget::class.java, R.layout.widget_start) }
    private fun <T : View> part(n: Int): T = shadowOf(widgets).getViewFor(id).findViewById(n)
    private fun text(n: Int) = plain(part<TextView>(n).text.toString())
    private fun texts(vararg n: Int) = n.map(::text)
    private fun seen(n: Int) = part<View>(n).visibility == View.VISIBLE
    private fun page(ip: String, lang: String = "en", alerts: String = "{}") = Watch.remember(app, """{"alerts":$alerts,"words":${words(lang)},"ip":"$ip","id":"A1B2C3"}""")
    private fun size(width: Int, height: Int) = widgets.updateAppWidgetOptions(id, Bundle().apply {
        putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, width)
        putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, height)
    })

    @Before
    fun noWifi() = shadowOf(app.getSystemService(ConnectivityManager::class.java)).clearAllNetworks()

    @Test
    fun fromEmptyToFull() {
        needSim()
        place()
        assertTrue("says what to do", seen(R.id.empty) && !seen(R.id.numbers))
        assertNull("nothing to look at yet", jobs.getPendingJob(1))
        page(playedBox(STATE))
        assertNotNull("without any alert the phone looks for the widget alone", jobs.getPendingJob(1))
        Watch.look(app)
        assertTrue(seen(R.id.numbers) && !seen(R.id.empty) && seen(R.id.today))
        assertEquals(listOf("My inverter", "1.7 kW", "257 W", "80 %", "On", "Solar", "Home", "Charging", "Grid", "Today 5.2 units from the sun"),
            texts(R.id.name, R.id.solar, R.id.home, R.id.batt, R.id.grid, R.id.solar_name, R.id.home_name, R.id.batt_name, R.id.grid_name, R.id.today))
        assertTrue(text(R.id.time), Regex("\\d+:\\d\\d [AP]M").matches(text(R.id.time)))
        assertEquals(80, part<ProgressBar>(R.id.level).progress)
        assertEquals(View.LAYOUT_DIRECTION_LTR, part<View>(android.R.id.background).layoutDirection)

        page(playedBox(STATE), "ur")  // the language is changed in the app
        assertEquals(listOf("میرا انورٹر", "1.7 kW", "257 W", "80 %", "چالو", "سولر", "گھر", "چارجنگ", "واپڈا", "آج سورج سے 5.2 یونٹ"),
            texts(R.id.name, R.id.solar, R.id.home, R.id.batt, R.id.grid, R.id.solar_name, R.id.home_name, R.id.batt_name, R.id.grid_name, R.id.today))
        assertTrue(text(R.id.time), Regex("(صبح|دوپہر|شام|رات) \\d+:\\d\\d").matches(text(R.id.time)))
        assertEquals(View.LAYOUT_DIRECTION_RTL, part<View>(android.R.id.background).layoutDirection)
        assertEquals("دوبارہ دیکھیں", part<View>(R.id.again).contentDescription)

        size(150, 200)
        assertEquals("narrow", listOf("1.7 kW", "257 W", "80 %", "چالو"), texts(R.id.solar, R.id.home, R.id.batt, R.id.grid))
        assertNull("it has no place for the name", shadowOf(widgets).getViewFor(id).findViewById(R.id.name))
    }

    @Test
    fun otherNumbers() {
        needSim()
        place()
        page("")
        fun keep(live: String, age: Long = 0, name: String = "Upper floor") = Widget.keep(app, JSONObject("""{"name":"$name","live":$live,"today":[0,0,0]}"""), age)
        keep("""{"solarW":0,"loadW":999.6,"battV":48.25,"battW":-1025,"gridV":0}""")  // a battery whose per cent the inverter does not say
        assertEquals(listOf("Upper floor", "0 W", "1.0 kW", "48.3 V", "Off", "In use", "Today 0.0 units from the sun"), texts(R.id.name, R.id.solar, R.id.home, R.id.batt, R.id.grid, R.id.batt_name, R.id.today))
        keep("""{"solarW":12,"soc":55,"battW":10}""", 3000)
        assertEquals(listOf("–", "Battery", "Off"), texts(R.id.home, R.id.batt_name, R.id.grid))
        assertTrue(text(R.id.time), text(R.id.time).startsWith("Last seen "))
        Widget.keep(app, JSONObject("""{"name":"x"}"""), 0)
        assertEquals("a box without its inverter changes nothing", "12 W", text(R.id.solar))
    }

    /** A touch on the arrow: Android runs the look, the wheel turns until the new numbers are there. */
    @Test
    fun lookAgain() {
        needSim()
        place()
        page(playedBox(STATE))
        jobs.cancelAll()
        assertTrue(seen(R.id.again) && !seen(R.id.busy))
        part<View>(R.id.again).performClick()
        val sent = shadowOf(app as Application).broadcastIntents.last()  // Robolectric has no part that starts the app's receivers
        assertEquals(Widget::class.java.name, sent.component!!.className)
        Widget().onReceive(app, sent)
        assertTrue("it is busy", seen(R.id.busy) && !seen(R.id.again))
        val job = jobs.getPendingJob(2)!!
        assertTrue("at once", !job.isPeriodic && (Build.VERSION.SDK_INT < 31 || job.isExpedited))
        val service = Robolectric.buildService(Watch::class.java).create().get()
        assertTrue(service.onStartJob(Shadow.newInstanceOf(JobParameters::class.java)))
        repeat(200) {
            if (Build.VERSION.SDK_INT >= 29) shadowOf(app.getSystemService(ConnectivityManager::class.java)).networkCallbacks.toList().forEach { it.onBlockedStatusChanged(Shadow.newInstanceOf(Network::class.java), false) }
            if (!shadowOf(service).isJobFinished) Thread.sleep(50)
        }
        assertTrue(shadowOf(service).isJobFinished)
        assertTrue("the new numbers are there", !seen(R.id.busy) && seen(R.id.again) && text(R.id.batt) == "80 %")
    }

    /** How it looks, for whoever changes it: SHOTS=<folder> test/phone.sh ... The first picture is also the one in the phone's list of widgets (res/drawable-nodpi/widget_preview.png). */
    @Test
    @Config(sdk = [35], qualifiers = "xhdpi")
    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun pictures() {
        needSim()
        place()
        val folder = System.getenv("SHOTS")?.let(::File)
        for (night in listOf(false, true)) {
            RuntimeEnvironment.setQualifiers(if (night) "+night" else "+notnight")
            assertEquals(night, app.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES)
            for (lang in listOf("en", "ur")) {
                page("", lang)
                for ((width, height) in listOf(320 to 190, 280 to 150, 250 to 110, 150 to 190)) {
                    Widget.keep(app, JSONObject(STATE), 60)
                    val v = shown(width, height)
                    val name = "widget-$lang-${if (night) "night" else "day"}-$width-$height"
                    for (n in listOf(R.id.solar, R.id.home, R.id.batt, R.id.grid, R.id.batt_name, R.id.today, R.id.time)) v.findViewById<TextView?>(n).let { t ->
                        if (t != null && t.visibility == View.VISIBLE && t.width > 0) assertTrue("$name: no room for ${plain(t.text.toString())}", t.layout.getEllipsisCount(0) == 0 && t.layout.lineCount == 1)
                    }
                    v.findViewById<View>(R.id.numbers).let { n -> assertTrue("$name: cut off", n.top >= 0 && (n.parent as ViewGroup).let { p -> p.getChildAt(p.childCount - 1).bottom <= p.height }) }
                    folder?.let { picture(v, File(it, "$name.png")) }
                }
            }
        }
    }

    private fun shown(width: Int, height: Int): View {
        val d = app.resources.displayMetrics.density
        val v = Widget.views(app, Bundle().apply { putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, width); putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, height) }, false).apply(app, FrameLayout(app))
        v.measure(MeasureSpec.makeMeasureSpec((width * d).toInt(), MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec((height * d).toInt(), MeasureSpec.EXACTLY))
        v.layout(0, 0, v.measuredWidth, v.measuredHeight)
        return v
    }

    private fun picture(v: View, to: File) {
        val b = Bitmap.createBitmap(v.width, v.height, Bitmap.Config.ARGB_8888)
        b.eraseColor(Color.TRANSPARENT)
        v.draw(Canvas(b))
        to.outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }
}
