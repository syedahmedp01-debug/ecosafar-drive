package pk.ecosafar.inverter

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import java.io.Closeable
import java.io.IOException

/** An ESP32 at the phone's USB port: the S3's own port, or one of the serial chips on these boards (CH340, CH343, CH9102, CP210x). */
class UsbCable(manager: UsbManager, private val device: UsbDevice) : Cable, Closeable {
    private val kind = kindOf(device) ?: throw IOException("not an ESP32")
    override val direct = device.vendorId == 0x303A
    private val line: UsbDeviceConnection = manager.openDevice(device) ?: throw IOException("the phone does not open it")
    private val control: UsbInterface?
    private lateinit var input: UsbEndpoint
    private lateinit var output: UsbEndpoint
    private val buffer = ByteArray(4096)

    init {
        val all = (0 until device.interfaceCount).map { device.getInterface(it) }
        control = all.firstOrNull { it.interfaceClass == UsbConstants.USB_CLASS_COMM }
        val data = all.first { bulk(it, UsbConstants.USB_DIR_IN) != null && bulk(it, UsbConstants.USB_DIR_OUT) != null && (kind != Kind.CDC || it.interfaceClass == UsbConstants.USB_CLASS_CDC_DATA) }
        input = bulk(data, UsbConstants.USB_DIR_IN)!!
        output = bulk(data, UsbConstants.USB_DIR_OUT)!!
        try {
            for (i in listOfNotNull(control.takeIf { kind == Kind.CDC }, data)) if (!line.claimInterface(i, true)) throw IOException("another app holds it")
            begin()
            speed(115200)
            lines(dtr = false, rts = false)
        } catch (e: IOException) {
            line.close()
            throw e
        }
    }

    private fun bulk(i: UsbInterface, way: Int) = (0 until i.endpointCount).map { i.getEndpoint(it) }.firstOrNull { it.type == UsbConstants.USB_ENDPOINT_XFER_BULK && it.direction == way }

    private fun tell(type: Int, request: Int, value: Int, index: Int, data: ByteArray? = null) {
        if (line.controlTransfer(type, request, value, index, data, data?.size ?: 0, 1000) < 0) throw IOException("the cable is gone")
    }

    private fun begin() = when (kind) {
        Kind.CDC -> Unit
        Kind.CP210 -> {
            tell(0x41, 0x00, 1, 0)       // on
            tell(0x41, 0x03, 0x0800, 0)  // 8 bits, no parity, 1 stop bit
        }
        Kind.CH34 -> {
            tell(0x40, 0xA1, 0, 0)
            speed(115200)
            tell(0x40, 0x9A, 0x2518, 0x00C3)  // the same
            tell(0x40, 0xA1, 0x501F, 0xD90A)
        }
    }

    override fun speed(baud: Int) = when (kind) {
        Kind.CDC -> tell(0x21, 0x20, 0, control?.id ?: 0, little(baud) + byteArrayOf(0, 0, 8))
        Kind.CP210 -> tell(0x41, 0x1E, 0, 0, little(baud))
        Kind.CH34 -> {
            var factor = 1532620800 / baud
            var divisor = 3
            while (factor > 0xFFF0 && divisor > 0) { factor = factor shr 3; divisor-- }
            factor = 0x10000 - factor
            tell(0x40, 0x9A, 0x1312, (factor and 0xFF00) or divisor or 0x80)
            tell(0x40, 0x9A, 0x0F2C, factor and 0xFF)
        }
    }

    override fun lines(dtr: Boolean, rts: Boolean) {
        val d = if (dtr) 1 else 0
        val r = if (rts) 1 else 0
        when (kind) {
            Kind.CDC -> tell(0x21, 0x22, d or (r shl 1), control?.id ?: 0)
            Kind.CP210 -> tell(0x41, 0x07, d or (r shl 1) or 0x300, 0)
            Kind.CH34 -> tell(0x40, 0xA4, ((d shl 5) or (r shl 6)).inv() and 0xFFFF, 0)
        }
    }

    override fun send(b: ByteArray) {
        var at = 0
        while (at < b.size) {
            val n = line.bulkTransfer(output, b, at, b.size - at, 3000)
            if (n <= 0) throw IOException("the cable is gone")
            at += n
        }
    }

    override fun receive(ms: Int): ByteArray {
        val n = line.bulkTransfer(input, buffer, buffer.size, maxOf(ms, 1))
        return if (n > 0) buffer.copyOf(n) else ByteArray(0)
    }

    override fun close() = line.close()

    private enum class Kind { CDC, CP210, CH34 }

    companion object {
        private fun little(x: Int) = ByteArray(4) { (x shr (8 * it)).toByte() }

        private fun kindOf(d: UsbDevice): Kind? = when {
            d.vendorId == 0x10C4 -> Kind.CP210
            d.vendorId == 0x1A86 && d.productId in listOf(0x7523, 0x7522, 0x5523) -> Kind.CH34
            d.vendorId in listOf(0x303A, 0x1A86) && (0 until d.interfaceCount).any { d.getInterface(it).interfaceClass == UsbConstants.USB_CLASS_CDC_DATA } -> Kind.CDC
            else -> null
        }

        private fun plugged(m: UsbManager) = m.deviceList.values.firstOrNull { kindOf(it) != null }

        private fun waitFor(ms: Long, f: () -> Boolean): Boolean {
            val end = System.nanoTime() + ms * 1000000
            while (!f()) { if (System.nanoTime() > end) return false; Thread.sleep(250) }
            return true
        }

        /**
         * Programs the ESP32 at the phone's USB port. say("write", 40) goes to the page. The answer is the kind of chip, or why it did not
         * work: none, permission, boot, chip, write.
         */
        fun program(context: Context, say: (String, Int) -> Unit): Pair<Boolean, String> {
            val m = context.getSystemService(Context.USB_SERVICE) as? UsbManager ?: return false to "none"
            val end = System.nanoTime() + 180L * 1000000000
            var tries = 0
            var broken = 0
            say("look", 0)
            while (System.nanoTime() < end) {
                // after RESET the S3's own port goes away for a moment and comes back as a new device
                if (!waitFor(if (tries == 0) 3000 else 20000) { plugged(m) != null }) return false to "none"
                val device = plugged(m) ?: continue
                if (!m.hasPermission(device)) {
                    say("ask", 0)
                    m.requestPermission(device, PendingIntent.getBroadcast(context, 0, Intent("pk.ecosafar.inverter.USB").setPackage(context.packageName), PendingIntent.FLAG_IMMUTABLE))
                    if (!waitFor(45000) { m.hasPermission(device) || plugged(m)?.deviceName != device.deviceName }) return false to "permission"
                    if (!m.hasPermission(device)) continue
                }
                var writing = false
                try {
                    UsbCable(m, device).use { cable ->
                        val f = Flasher(cable)
                        val restart = tries++ < 4 || broken > 0
                        say(if (restart) "look" else "boot", 0)
                        if (f.connect(restart)) {
                            val chip = f.chip()
                            if (chip.isEmpty()) return false to "chip"
                            writing = true
                            write(context, f, chip, broken == 0) { say("write", it) }
                            f.start()
                            return true to chip
                        }
                    }
                } catch (_: Exception) {  // the cable moved, or an answer was lost: from the beginning, and slower
                    if (writing && ++broken > 2) return false to "write"
                    Thread.sleep(500)
                }
            }
            return false to if (broken > 0) "write" else "boot"
        }

        private fun write(context: Context, f: Flasher, chip: String, fast: Boolean, say: (Int) -> Unit) {
            fun part(name: String) = context.assets.open(name).use { it.readBytes() }
            val head = part("$chip-start.bin")
            val program = part("$chip.bin")
            val whole = Flasher.weight(head) + Flasher.weight(program)
            f.prepare()
            if (fast) f.faster(460800)
            say(0)
            // In this order: the other way round the plain ESP32's loader spoils some bytes of the program while it writes the beginning.
            f.write(chip, 0, head) { say(it * 99 / whole) }
            f.write(chip, 0x10000, program) { say((whole - Flasher.weight(program) + it) * 99 / whole) }
            f.verify(0, head)
            f.verify(0x10000, program)
        }
    }
}
