package pk.ecosafar.inverter

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.zip.Deflater

/** A cable to an ESP32: bytes both ways, its speed, and the two lines that restart the chip. */
interface Cable {
    val direct: Boolean  // the chip's own USB port, without a serial chip between
    fun send(b: ByteArray)
    fun receive(ms: Int): ByteArray  // empty when nothing came in time
    fun speed(baud: Int)
    fun lines(dtr: Boolean, rts: Boolean)
}

/**
 * Writes a program into a new ESP32 or ESP32-S3 through a cable, as Espressif's own esptool does without its helper program:
 * the chip's built-in loader takes packets framed by 0xC0. https://docs.espressif.com/projects/esptool/en/latest/esp32s3/advanced-topics/serial-protocol.html
 */
class Flasher(private val cable: Cable) {
    private var came = ByteArray(0)
    private var at = 0

    /** Brings the chip into its loader. With restart the cable's lines press its buttons BOOT and RESET, otherwise the owner has. */
    fun connect(restart: Boolean): Boolean {
        if (restart) reset()
        repeat(5) {
            forget()
            try {
                command(0x08, byteArrayOf(7, 7, 0x12, 0x20) + ByteArray(32) { 0x55 }, ms = 200)
                while (cable.receive(60).isNotEmpty()) { /* it answers this more than once */ }
                forget()
                return true
            } catch (_: Silence) { /* once more */ }
        }
        return false
    }

    /** "esp32", "esp32s3", or "" for one that this app has no program for. */
    fun chip(): String = when (command(0x0A, words(0x40001000)).first) {
        0x00F01D83 -> "esp32"
        9 -> "esp32s3".also { quietWatchdogs() }
        else -> ""
    }

    fun faster(baud: Int) {
        if (cable.direct) return
        command(0x0F, words(baud, 0))
        cable.speed(baud)
        Thread.sleep(60)
        while (cable.receive(20).isNotEmpty()) { /* what came while the speed changed */ }
        forget()
    }

    fun prepare() {
        check(0x0D, words(0, 0))
        check(0x0B, words(0, 4 shl 20, 64 shl 10, 4 shl 10, 256, 0xFFFF))
    }

    fun write(chip: String, address: Int, program: ByteArray, progress: (Int) -> Unit) {
        val data = even(program)
        val small = pack(data)
        val count = (small.size + BLOCK - 1) / BLOCK
        val begin = words((data.size + BLOCK - 1) / BLOCK * BLOCK, count, BLOCK, address)
        check(0x10, if (chip == "esp32") begin else begin + words(0), ms = 60000)  // it empties the memory first
        for (i in 0 until count) {
            val b = small.copyOfRange(i * BLOCK, minOf(small.size, (i + 1) * BLOCK))
            check(0x11, words(b.size, i, 0, 0) + b, b.fold(0xEF) { s, x -> s xor (x.toInt() and 255) }, 10000)
            progress(small.size / count * (i + 1))
        }
    }

    /** To be asked when everything is written: writing one part can still touch another. */
    fun verify(address: Int, program: ByteArray) {
        val data = even(program)
        val sum = check(0x13, words(address, data.size, 0, 0), ms = 30000).decodeToString()
        if (sum != MessageDigest.getInstance("MD5").digest(data).joinToString("") { "%02x".format(it) }) throw IOException("the memory holds something else")
    }

    fun start() {
        cable.lines(dtr = false, rts = true)
        Thread.sleep(100)
        cable.lines(dtr = false, rts = false)
    }

    private fun reset() {
        fun step(dtr: Boolean, rts: Boolean, ms: Long) { cable.lines(dtr, rts); if (ms > 0) Thread.sleep(ms) }
        if (cable.direct) {
            step(false, false, 100)
            step(true, false, 100)
            step(true, true, 0)
            step(false, true, 100)
            step(false, false, 100)
        } else {
            step(false, false, 0)
            step(true, true, 0)
            step(false, true, 100)  // RESET is held
            step(true, false, 50)   // BOOT is held, RESET let go
            step(false, false, 0)
        }
    }

    /** Through its own USB port the S3 would restart after some seconds. */
    private fun quietWatchdogs() {
        fun set(register: Int, value: Int) = check(0x09, words(register, value, -1, 0))
        set(0x600080B0, 0x50D83AA1)
        set(0x60008098, 0)
        set(0x600080B0, 0)
        set(0x600080B8, 0x8F1D312A.toInt())
        set(0x600080B4, 1 shl 31)
        set(0x600080B8, 0)
    }

    // ---------- packets ----------

    private class Silence : IOException("no answer")

    private fun check(op: Int, data: ByteArray, sum: Int = 0, ms: Int = 3000): ByteArray {
        val r = command(op, data, sum, ms).second
        if (r.size < 4 || r[r.size - 4].toInt() != 0) throw IOException("refused: $op " + r.joinToString(" "))
        return r.copyOf(r.size - 4)
    }

    private fun command(op: Int, data: ByteArray, sum: Int = 0, ms: Int = 3000): Pair<Int, ByteArray> {
        cable.send(frame(byteArrayOf(0, op.toByte(), data.size.toByte(), (data.size shr 8).toByte()) + words(sum) + data))
        val end = System.nanoTime() + ms * 1000000L
        while (true) {
            val p = packet(end)
            if (p.size >= 8 && p[0].toInt() == 1 && p[1].toInt() == op) return ByteBuffer.wrap(p, 4, 4).order(ByteOrder.LITTLE_ENDIAN).int to p.copyOfRange(8, p.size)
        }
    }

    private fun packet(end: Long): ByteArray {
        val out = ByteArrayOutputStream()
        var inside = false
        while (true) {
            val b = next(end)
            when {
                b == 0xC0 -> if (inside && out.size() > 0) return out.toByteArray() else inside = true
                !inside -> { /* the chip's own words while it starts */ }
                b == 0xDB -> out.write(if (next(end) == 0xDC) 0xC0 else 0xDB)
                else -> out.write(b)
            }
        }
    }

    private fun next(end: Long): Int {
        while (at == came.size) {
            val left = ((end - System.nanoTime()) / 1000000).toInt()
            if (left <= 0) throw Silence()
            came = cable.receive(left)
            at = 0
        }
        return came[at++].toInt() and 255
    }

    private fun forget() { came = ByteArray(0); at = 0 }

    private fun frame(b: ByteArray): ByteArray {
        val out = ByteArrayOutputStream(b.size + 32)
        out.write(0xC0)
        for (x in b) when (x.toInt() and 255) {
            0xC0 -> { out.write(0xDB); out.write(0xDC) }
            0xDB -> { out.write(0xDB); out.write(0xDD) }
            else -> out.write(x.toInt())
        }
        out.write(0xC0)
        return out.toByteArray()
    }

    companion object {
        private const val BLOCK = 1024
        private fun words(vararg w: Int): ByteArray = ByteBuffer.allocate(w.size * 4).order(ByteOrder.LITTLE_ENDIAN).also { b -> w.forEach(b::putInt) }.array()

        private fun even(program: ByteArray) = program.copyOf((program.size + 3) / 4 * 4).also { it.fill(-1, program.size) }

        private fun pack(data: ByteArray): ByteArray {
            val d = Deflater(9)
            d.setInput(data)
            d.finish()
            val out = ByteArrayOutputStream(data.size / 2)
            val b = ByteArray(1 shl 16)
            while (!d.finished()) out.write(b, 0, d.deflate(b))
            d.end()
            return out.toByteArray()
        }

        /** How many bytes write() reports in the end, about. */
        fun weight(program: ByteArray) = pack(program).size
    }
}
