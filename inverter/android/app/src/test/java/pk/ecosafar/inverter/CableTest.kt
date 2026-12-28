package pk.ecosafar.inverter

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.File
import java.net.Socket
import java.net.SocketTimeoutException

/** The part that programs a new board, against the ROM of real chips on Espressif's emulator: see test/phone.sh. */
class CableTest {
    private class Plug(port: Int, override val direct: Boolean) : Cable {
        private val s = Socket("127.0.0.1", port).apply { tcpNoDelay = true }
        private val b = ByteArray(4096)
        val pressed = mutableListOf<Pair<Boolean, Boolean>>()
        override fun send(b: ByteArray) = s.getOutputStream().run { write(b); flush() }
        override fun receive(ms: Int): ByteArray = try { s.soTimeout = maxOf(ms, 1); val n = s.getInputStream().read(b); b.copyOf(maxOf(n, 0)) } catch (_: SocketTimeoutException) { ByteArray(0) }
        override fun speed(baud: Int) = Unit
        override fun lines(dtr: Boolean, rts: Boolean) { pressed += dtr to rts }
    }

    private fun program(port: String?, chip: String, direct: Boolean) {
        assumeTrue("run it with test/phone.sh and QEMU", port != null)
        val plug = Plug(port!!.toInt(), direct)
        val f = Flasher(plug)
        assertTrue("the loader answers", f.connect(true))
        assertTrue("both buttons are let go", plug.pressed.last() == false to false && (true to false) in plug.pressed && (false to true) in plug.pressed)
        assertEquals(chip, f.chip())
        f.prepare()
        if (direct) f.faster(460800)  // the emulated plain ESP32 can not change its speed, esptool fails there too
        val seen = mutableListOf<Int>()
        val parts = listOf(0 to "$chip-start", 0x10000 to chip).map { (at, name) -> at to File("src/main/assets/$name.bin").readBytes() }
        for ((at, image) in parts) {
            seen.clear()
            f.write(chip, at, image) { seen += it }
            assertTrue("$seen", seen == seen.sorted() && seen.last() in Flasher.weight(image) * 8 / 10..Flasher.weight(image))
        }
        for ((at, image) in parts) f.verify(at, image)
    }

    /** Both at once, the emulator is as slow as a real cable. */
    @Test
    fun bothBoards() {
        val bad = java.util.Collections.synchronizedList(mutableListOf<Throwable>())
        listOf({ program(System.getenv("SIM_ESP32"), "esp32", false) }, { program(System.getenv("SIM_ESP32S3"), "esp32s3", true) })
            .map { kotlin.concurrent.thread { try { it() } catch (e: Throwable) { bad += e } } }.forEach { it.join() }
        bad.firstOrNull()?.let { throw it }
    }
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 35])
class NoCableTest {
    @Test
    fun nothingPluggedIn() {
        val said = mutableListOf<String>()
        assertEquals(false to "none", UsbCable.program(RuntimeEnvironment.getApplication()) { s, _ -> said += s })
        assertEquals(listOf("look"), said)
    }
}
