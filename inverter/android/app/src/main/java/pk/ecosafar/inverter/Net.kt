package pk.ecosafar.inverter

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.InetAddress
import java.net.MalformedURLException
import java.net.NetworkInterface
import java.net.Proxy
import java.net.SocketTimeoutException
import java.net.URL

/** Talks to the box in the home Wi-Fi and to the owner's Google server, asks two free weather services about the sun, and talks to nobody else. */
object Net {
    class Reply(val status: Int, val text: String)

    /** The box's own Wi-Fi, while a new box is being set up. */
    @Volatile var box: Network? = null

    private val HOME = Regex("""(10|127)(\.\d{1,3}){3}|192\.168(\.\d{1,3}){2}|172\.(1[6-9]|2\d|3[01])(\.\d{1,3}){2}""")
    private val GOOGLE = setOf("script.google.com", "script.googleusercontent.com")
    private val WEATHER = setOf("api.open-meteo.com", "api.met.no")  // they are only asked, and learn nothing but the town's place on the map

    fun allowed(url: URL, method: String = "GET") = when (url.protocol) {
        "http" -> HOME.matches(url.host)
        "https" -> url.host in GOOGLE || (url.host in WEATHER && method == "GET")
        else -> false
    }

    /** One request. Status 0: no answer. Google answers with the address of the answer, which is fetched too. */
    fun call(context: Context, method: String, address: String, headers: Map<String, String> = emptyMap(), body: ByteArray? = null, ms: Int = 9000): Reply {
        try {
            var url = URL(address)
            var first = true
            repeat(5) {
                if (!allowed(url, if (first) method else "GET")) return Reply(0, "")
                val c = open(context, url)
                c.instanceFollowRedirects = false
                c.connectTimeout = minOf(ms, if (url.protocol == "http") 4000 else 10000)  // a box at home answers at once
                c.readTimeout = ms
                c.useCaches = false
                if (first) {
                    c.requestMethod = method
                    headers.forEach { (k, v) -> c.setRequestProperty(k, v) }
                    if (url.host in WEATHER) c.setRequestProperty("User-Agent", "home-solar-forecast/1")  // instead of the phone's make and model
                    if (method == "POST") {
                        val data = body ?: ByteArray(0)
                        c.doOutput = true
                        c.setFixedLengthStreamingMode(data.size)
                        c.outputStream.use { it.write(data) }
                    }
                }
                val status = c.responseCode
                val next = c.getHeaderField("Location")
                if (status in 301..303 && next != null) {
                    c.disconnect()
                    url = URL(url, next)
                    first = false
                    return@repeat
                }
                val stream = if (status < 400) c.inputStream else c.errorStream
                return Reply(status, stream?.use { it.readBytes().decodeToString() } ?: "")
            }
        } catch (_: IOException) {
            // no connection, or it broke off
        } catch (_: SecurityException) {
            // the Wi-Fi has gone at this moment
        }
        return Reply(0, "")
    }

    /** Boxes in this Wi-Fi: [{"id", "name", "ip"}]. They answer a call to everybody. */
    fun find(context: Context, ms: Int): JSONArray {
        val found = LinkedHashMap<String, JSONObject>()
        try {
            DatagramSocket().use { s ->
                (box ?: wifi(context))?.bindSocket(s)
                s.broadcast = true
                s.soTimeout = 250
                val question = "ECOINV?".toByteArray()
                val buffer = ByteArray(1000)
                val start = System.nanoTime()
                var asked = 0
                while (true) {
                    val past = (System.nanoTime() - start) / 1000000
                    if (past > ms || (found.isNotEmpty() && past > 1500)) break
                    if (past >= asked * 600) {
                        asked++
                        for (to in everybody()) try {
                            s.send(DatagramPacket(question, question.size, to, 4210))
                        } catch (_: IOException) {
                            // this network does not take it, the others may
                        }
                    }
                    try {
                        val p = DatagramPacket(buffer, buffer.size)
                        s.receive(p)
                        val b = JSONObject(String(buffer, 0, p.length)).put("ip", p.address.hostAddress)
                        if (b.optString("id").isNotEmpty()) found[b.getString("id")] = b
                    } catch (_: SocketTimeoutException) {
                        // nobody yet
                    } catch (_: JSONException) {
                        // not from a box
                    }
                }
            }
        } catch (_: IOException) {
            // no network at all
        }
        return JSONArray(found.values)
    }

    /** Sends the box its new program, as the form on its own page does. */
    fun sendFirmware(context: Context, base: String, pin: String, program: ByteArray): Reply {
        val mark = "ecosafar" + System.nanoTime()
        val out = ByteArrayOutputStream(program.size + 300)
        out.write("--$mark\r\nContent-Disposition: form-data; name=\"firmware\"; filename=\"EcoInverter-update.bin\"\r\nContent-Type: application/octet-stream\r\n\r\n".toByteArray())
        out.write(program)
        out.write("\r\n--$mark--\r\n".toByteArray())
        return call(context, "POST", "$base/api/update", mapOf("Content-Type" to "multipart/form-data; boundary=$mark", "X-Pin" to pin), out.toByteArray(), 90000)
    }

    // The box's own Wi-Fi has no internet, and Android would rather use mobile data then: so home addresses always go through the Wi-Fi.
    private fun open(context: Context, url: URL): HttpURLConnection {
        val through = if (url.protocol == "http") box ?: wifi(context) else null
        return (through?.openConnection(url, Proxy.NO_PROXY) ?: url.openConnection()) as HttpURLConnection
    }

    @Suppress("DEPRECATION")
    private fun wifi(context: Context): Network? {
        val m = context.getSystemService(ConnectivityManager::class.java)
        return m.allNetworks.firstOrNull {
            val c = m.getNetworkCapabilities(it)
            c != null && c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) && !c.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        }
    }

    private fun everybody(): Set<InetAddress> {
        val all = linkedSetOf(InetAddress.getByName("255.255.255.255"))
        for (n in NetworkInterface.getNetworkInterfaces()) {
            if (!n.isUp || n.isLoopback) continue
            n.interfaceAddresses.mapNotNullTo(all) { it.broadcast as? Inet4Address }
        }
        return all
    }

    /** Is this an address the app may use at all? For what the page hands over. */
    fun good(address: String) = try { allowed(URL(address)) } catch (_: MalformedURLException) { false }
}
