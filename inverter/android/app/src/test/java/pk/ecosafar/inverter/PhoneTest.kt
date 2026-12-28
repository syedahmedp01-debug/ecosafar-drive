package pk.ecosafar.inverter

import android.app.Notification
import android.app.NotificationManager
import android.app.job.JobScheduler
import android.content.Context
import android.net.ConnectivityManager
import android.view.ViewGroup
import android.webkit.JavascriptInterface
import android.webkit.WebView
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import java.net.URL
import java.net.URLEncoder
import java.util.Calendar
import kotlin.concurrent.thread

/** The app's own code against the real firmware (test/live.cpp) and the real server script (test/google.js): see test/phone.sh. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 35])
class PhoneTest {
    private val app: Context get() = RuntimeEnvironment.getApplication()
    private val box = "http://127.0.0.1:" + System.getenv("SIM_PORT")
    private val server = "http://127.0.0.1:" + System.getenv("SIM_SERVER") + "/plain/exec"
    private val form = mapOf("Content-Type" to "application/x-www-form-urlencoded", "X-Pin" to "2468")

    private fun get(url: String) = Net.call(app, "GET", url).text
    private fun post(path: String, data: String, pin: String = "2468") = Net.call(app, "POST", box + path, form + ("X-Pin" to pin), data.toByteArray())
    private fun ask(vararg o: Pair<String, Any>) = JSONObject(Net.call(app, "POST", server, mapOf("Content-Type" to "text/plain"), JSONObject(o.toMap()).toString().toByteArray(), 20000).text)
    private fun tell(line: String) = get("$box/sim?line=" + URLEncoder.encode(line, "UTF-8"))
    private fun state() = JSONObject(get("$box/api/state"))
    private fun until(what: String, f: () -> Boolean) {
        repeat(120) { if (f()) return; Thread.sleep(250) }
        throw AssertionError("waited in vain: $what")
    }
    private fun shown() = app.getSystemService(NotificationManager::class.java).let { m ->
        shadowOf(m).allNotifications.map { it.extras.getCharSequence(Notification.EXTRA_BIG_TEXT).toString() }.also { m.cancelAll() }
    }

    /** Robolectric's Wi-Fi has no sockets, so the plain way is taken here. The emulator has a real one: test/emulator.js. */
    @Before
    fun noWifi() = shadowOf(app.getSystemService(ConnectivityManager::class.java)).clearAllNetworks()

    @Test
    fun onlyTheBoxGoogleAndTheWeather() {
        for (good in listOf("http://192.168.1.7/api/state", "http://10.0.2.2:8200/", "http://172.20.10.4/x", "https://script.google.com/macros/s/A/exec", "https://script.googleusercontent.com/macros/echo?k=1",
            "https://api.open-meteo.com/v1/forecast?latitude=31.5", "https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=31.5")) assertTrue(good, Net.allowed(URL(good)))
        for (bad in listOf("http://example.com/", "http://8.8.8.8/", "http://172.32.0.1/", "http://192.168.1.7.example.com/", "https://192.168.1.7/", "http://script.google.com/", "https://script.google.com.example.com/", "https://docs.google.com/",
            "http://api.met.no/", "https://met.no/", "ftp://192.168.1.7/", "file:///data/data/x")) assertFalse(bad, Net.allowed(URL(bad)))
        assertFalse("nothing is sent to the weather services", Net.allowed(URL("https://api.met.no/x"), "POST"))
        assertTrue(Net.allowed(URL("https://script.google.com/macros/s/A/exec"), "POST"))
        assertEquals(0, Net.call(app, "GET", "https://example.com/").status)
        assertEquals(0, Net.call(app, "GET", "no address").status)
        assertEquals(0, Net.call(app, "GET", "http://127.0.0.1:9/").status)
    }

    /** Every function the page calls exists on this side, and none is left over. */
    @Test
    fun pageAndAppKnowEachOther() {
        val js = File("../../app/js").listFiles()!!.joinToString("\n") { it.readText() }
        val called = (Regex("""\bPhone\.(\w+)\(""").findAll(js) + Regex("""\bnative\('(\w+)'""").findAll(js)).map { it.groupValues[1] }.toSortedSet()
        val there = MainActivity::class.java.declaredClasses.first { it.simpleName == "Bridge" }.declaredMethods.filter { it.isAnnotationPresent(JavascriptInterface::class.java) }.map { it.name }.toSortedSet()
        assertEquals(called, there)
    }

    @Test
    fun theWindow() {
        val web = webOf(Robolectric.buildActivity(MainActivity::class.java).setup().get())
        assertEquals("https://appassets.androidplatform.net/index.html", shadowOf(web).lastLoadedUrl)
        assertTrue(web.settings.javaScriptEnabled && web.settings.domStorageEnabled)
    }

    private fun webOf(a: MainActivity) = (a.window.decorView.findViewById<ViewGroup>(android.R.id.content).getChildAt(0) as ViewGroup).getChildAt(0) as WebView

    /** The page may go on for a while after the app has left the screen. What it learns then, the owner has not seen. */
    @Test
    fun seenOnlyOnTheScreen() {
        val window = Robolectric.buildActivity(MainActivity::class.java).setup()
        val page = shadowOf(webOf(window.get())).getJavascriptInterface("Native")
        val saw = page.javaClass.getMethod("saw", Double::class.javaPrimitiveType).apply { isAccessible = true }
        fun told() = app.getSharedPreferences("watch", Context.MODE_PRIVATE).getLong("told", 0)
        saw.invoke(page, 1.8e9)
        assertEquals("on the screen", 1800000000L, told())
        window.pause()
        saw.invoke(page, 1.9e9)
        assertEquals("behind the home screen", 1800000000L, told())
        window.resume()
        saw.invoke(page, 1.9e9)
        assertEquals("on the screen again", 1900000000L, told())
    }

    @Test
    fun boxAtHome() {
        needSim()
        assertEquals("A1B2C3", state().getString("id"))
        until("the inverter is found") { state().getBoolean("linked") }
        assertEquals(403, post("/api/set", "id=buzzer&value=0", "1111").status)
        assertTrue(post("/api/set", "id=buzzer&value=0").text.contains("\"ok\":true"))
        post("/api/set", "id=buzzer&value=1")
        val found = Net.find(app, 4000)
        assertEquals(1, found.length())
        val b = found.getJSONObject(0)
        assertTrue(found.toString(), b.getString("id") == "A1B2C3" && b.getString("name") == "My inverter" && b.getString("ip").count { it == '.' } == 3)
    }

    @Test
    fun updateOfTheBox() {
        needSim()
        assertEquals("pin", JSONObject(Net.sendFirmware(app, box, "1111", ByteArray(5000)).text).getString("code"))
        Thread.sleep(300)
        assertEquals("badfile", JSONObject(Net.sendFirmware(app, box, "2468", ByteArray(5000)).text).getString("code"))
        val program = app.assets.open("esp32.bin").use { it.readBytes() }
        assertTrue(program.size > 1000000 && app.assets.open("firmware.txt").use { it.readBytes().decodeToString() } == state().getString("fw"))
        assertEquals("done", JSONObject(Net.sendFirmware(app, box, "2468", program).text).getString("code"))
        Thread.sleep(1500)
        until("the box is back after its restart") { Net.call(app, "GET", "$box/api/state", ms = 1000).status == 200 }
    }

    @Test
    fun alertsAtHome() {
        needSim()
        val jobs = app.getSystemService(JobScheduler::class.java)
        fun page(alerts: String) = """{"alerts":$alerts,"words":${words("en")},"ip":"${box.substring(7)}","id":"A1B2C3"}"""
        val all = """{"gridOff":1,"low":1,"fault":1,"lost":1}"""
        tell("grid on")
        tell("soc 70")
        until("the grid is on") { state().getJSONObject("live").optDouble("gridV") > 100 }
        Thread.sleep(3000)
        Watch.remember(app, page(all))
        assertEquals(1, jobs.allPendingJobs.size)
        assertTrue(jobs.allPendingJobs[0].isPersisted && jobs.allPendingJobs[0].isPeriodic)
        Watch.look(app)
        assertEquals("the first look only learns where to start", emptyList<String>(), shown())
        val before = state().getInt("events")
        tell("grid off")
        until("the box has written it down") { state().getInt("events") > before }
        Watch.look(app)
        val first = shown()
        assertTrue(first.toString(), first.size == 1 && Regex("The grid went off at \\d+:\\d\\d.*").matches(first[0]))
        Watch.look(app)
        assertEquals("only once", emptyList<String>(), shown())
        tell("grid on")
        tell("soc 12")
        until("both are written down") { state().getInt("events") > before + 2 }
        Watch.look(app)
        val two = shown()
        assertTrue(two.toString(), two.size == 1 && two[0].contains("The grid came back at") && two[0].contains("The battery was down to 12 %") && two[0].lines().size == 2)
        Watch.remember(app, page("""{"gridOff":0,"low":1,"fault":1,"lost":1}"""))
        tell("grid off")
        until("written down") { state().getInt("events") > before + 3 }
        Watch.look(app)
        assertEquals("not wanted", emptyList<String>(), shown())
        Watch.remember(app, page(all))
        tell("grid on")
        until("written down") { state().getInt("events") > before + 4 }
        Watch.saw(app, System.currentTimeMillis() / 1000 + 5)
        Watch.look(app)
        assertEquals("the owner has seen it in the app", emptyList<String>(), shown())
        Watch.remember(app, page("""{"gridOff":0,"low":0,"fault":0,"lost":0}"""))
        assertEquals(0, jobs.allPendingJobs.size)
        Watch.remember(app, page(all).replace("A1B2C3", "FFFFFF"))
        Watch.look(app)
        assertEquals("a box in another house is not ours", emptyList<String>(), shown())
    }

    /** Without internet the box does not know the time, and nobody can be told when the grid went off. */
    @Test
    fun theBoxTakesThePhonesClock() {
        needSim()
        Watch.remember(app, """{"alerts":{"gridOff":1},"words":${words("en")},"ip":"${box.substring(7)}","id":"A1B2C3"}""")
        tell("noclock")
        Watch.look(app)
        assertEquals(System.currentTimeMillis() / 1000.0, state().getDouble("now"), 5.0)
    }

    @Test
    fun alertsFromFarAway() {
        needSim()
        val password = "Solar-2026"
        val token = ask("action" to if (ask("action" to "hello").getBoolean("ready")) "login" else "create", "password" to password).getString("token")
        val code = ask("action" to "add", "token" to token).getString("join")
        assertTrue(post("/api/config", "server=" + URLEncoder.encode("https://script.google.com/macros/s/TEST/exec", "UTF-8") + "&join=$code").text.contains("done"))
        until("the box is on the server") { state().getJSONObject("net").getString("state") == "ok" }
        Watch.remember(app, """{"alerts":{"gridOff":1,"low":1,"fault":1,"lost":1},"words":${words("en")},"ip":"","id":"A1B2C3","server":"$server","token":"$token","box":"A1B2C3"}""")
        Watch.look(app)
        shown()
        fun number() = ask("action" to "state", "token" to token, "box" to "A1B2C3", "events" to 0).getJSONObject("state").getInt("events")
        val before = number()
        tell("grid on")
        Thread.sleep(8000)
        val now = number()
        tell("grid off")
        until("the server knows at once") { number() > now }
        assertTrue(number() > before)
        Watch.look(app)
        val far = shown()
        assertTrue(far.toString(), far.size == 1 && far[0].contains("The grid went off at"))
        tell("grid on")
        val s = System.getenv("SIM_SERVER")
        get("http://127.0.0.1:$s/shift=3600")
        Watch.look(app)
        val silent = shown()
        assertTrue(silent.toString(), silent.size == 1 && silent[0].contains("The box has been silent for 60 minutes") || silent.toString().contains("61 minutes"))
        Watch.look(app)
        assertFalse(shown().toString().contains("silent"))
        get("http://127.0.0.1:$s/shift=-3600")
        Watch.remember(app, """{"alerts":{"gridOff":1},"words":${words("en")},"server":"$server","token":"wrong","box":"A1B2C3"}""")
        assertFalse("no answer for a phone the server does not know", Watch.look(app))
        assertEquals(emptyList<String>(), shown())
    }

    /** Every kind of news in both languages, from a box that is played here. */
    @Test
    fun everyAlert() {
        needSim()
        val c = Calendar.getInstance().apply { set(Calendar.HOUR_OF_DAY, 9); set(Calendar.MINUTE, 5); set(Calendar.SECOND, 0) }
        val morning = c.timeInMillis / 1000
        val evening = morning + 10 * 3600
        val news = listOf(
            listOf("gridOff", ""), listOf("gridOn", ""), listOf("low", "18"), listOf("fault", "7"), listOf("fault", "99"), listOf("warn", "overload"), listOf("lost", ""), listOf("found", ""),
            listOf("off", "$morning $evening battery"), listOf("off", "$morning $evening grid"), listOf("off", "$morning $evening power"), listOf("units", "181 200"), listOf("units", "200 200"), listOf("use", "9 9"), listOf("set", "app output 1 2"))
        val told = mapOf(
            "en" to listOf("The grid went off at 7:05 PM", "The grid came back at 7:05 PM", "The battery was down to 18 % at 7:05 PM", "Fault 7 at 7:05 PM: Overload for too long", "Fault 99 at 7:05 PM: 99", "Overload: too much is switched on, at 7:05 PM",
                "The inverter stopped answering at 7:05 PM", "The inverter answers again since 7:05 PM", "The battery was empty: everything was off from 9:05 AM to 7:05 PM", "No light: the box was off from 9:05 AM to 7:05 PM",
                "The box had no power from 9:05 AM to 7:05 PM", "181 units from the grid, your limit is 200", "Over your limit: 200 units from the grid"),
            "ur" to listOf("شام 7:05 پر لائٹ گئی", "شام 7:05 پر لائٹ آ گئی", "شام 7:05 پر بیٹری 18 % رہ گئی", "شام 7:05 پر خرابی 7: بہت دیر تک اوور لوڈ", "شام 7:05 پر خرابی 99: 99", "شام 7:05 پر: اوور لوڈ: بہت کچھ چل رہا ہے",
                "شام 7:05 پر انورٹر نے جواب دینا بند کر دیا", "شام 7:05 سے انورٹر پھر جواب دے رہا ہے", "بیٹری خالی ہو گئی تھی: صبح 9:05 سے شام 7:05 تک سب بند رہا", "لائٹ نہیں تھی: باکس صبح 9:05 سے شام 7:05 تک بند رہا",
                "باکس کو صبح 9:05 سے شام 7:05 تک بجلی نہیں ملی", "واپڈا کے 181 یونٹ ہو گئے، آپ کی حد 200 ہے", "حد سے اوپر: واپڈا کے 200 یونٹ"))
        for ((lang, lines) in told) {
            for ((i, half) in news.chunked(8).withIndex()) {  // a notification has room for eight
                app.getSharedPreferences("watch", Context.MODE_PRIVATE).edit().clear().putLong("told", 1).apply()
                val at = playedBox(STATE, JSONArray(half.mapIndexed { n, e -> JSONArray(listOf(n, evening + n, e[0], e[1])) }).toString())
                Watch.remember(app, """{"alerts":{"gridOff":1,"low":1,"fault":1,"lost":1,"units":1},"words":${words(lang)},"ip":"$at","id":"A1B2C3"}""")
                Watch.look(app)
                assertEquals(lines.chunked(8)[i].joinToString("\n"), plain(shown().single()))
            }
        }
        // yesterday's news say so
        app.getSharedPreferences("watch", Context.MODE_PRIVATE).edit().putLong("told", 1).apply()
        c.add(Calendar.DAY_OF_YEAR, -1)
        Watch.remember(app, """{"alerts":{"gridOff":1},"words":${words("ur")},"ip":"${playedBox(STATE, "[[1,${c.timeInMillis / 1000},\"gridOff\",\"\"]]")}","id":"A1B2C3"}""")
        Watch.look(app)
        assertEquals("${c[Calendar.DAY_OF_MONTH]}/${c[Calendar.MONTH] + 1} صبح 9:05 پر لائٹ گئی", plain(shown().single()))
    }
}

/** What test/phone_words.js took out of the page: the words it gives the app, in both languages. */
internal fun words(lang: String) = File(System.getenv("SIM_WORDS"), "words-$lang.json").readText()

internal fun needSim() = assumeTrue("run it with test/phone.sh", System.getenv("SIM_PORT") != null)

/** Without the signs that keep a number and its unit together and in the right order. */
internal fun plain(t: String) = t.replace(Regex("[\u2066-\u2069]"), "").replace('\u00a0', ' ')

internal const val STATE = """{"id":"A1B2C3","name":"My inverter","age":2,"live":{"solarW":1660,"loadW":257,"soc":80,"battV":52.3,"battW":1390,"gridV":225,"gridW":0},"today":[1700,5240,0]}"""

/** A box with exactly this state and these events. Its address on this computer. */
internal fun playedBox(state: String, events: String = "[]"): String {
    val s = ServerSocket(0, 5, InetAddress.getByName("127.0.0.1"))
    thread(isDaemon = true) {
        while (true) s.accept().use { c ->
            val lines = c.getInputStream().bufferedReader()
            val asked = lines.readLine() ?: ""
            while (!lines.readLine().isNullOrEmpty()) { /* the rest of the question */ }
            val text = (if (asked.contains("/api/state")) state else events).toByteArray()
            c.getOutputStream().write("HTTP/1.1 200 OK\r\nContent-Length: ${text.size}\r\nConnection: close\r\n\r\n".toByteArray() + text)
        }
    }
    return "127.0.0.1:${s.localPort}"
}
