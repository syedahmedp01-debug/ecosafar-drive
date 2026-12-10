package pk.ecosafar.ecosafar_drive

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import java.util.UUID

/**
 * EcoSafar's own Bluetooth LE link to a JK BMS.
 *
 * Newer JK modules (MAC 20:21:11:..) expose two characteristics that share the
 * UUID FFE1: handle 0x03 write-only and handle 0x05 notify. Libraries that find
 * characteristics by UUID always take the first one, so notifications are
 * never switched on and no data arrives. Android's own BluetoothGatt objects
 * are per handle, so here each one is picked by its properties.
 *
 * The link lives in the app process (kept alive by LoggerService) and keeps
 * itself up: direct connect with retries, then a filtered scan (refreshes
 * Android's device cache), then Android's background auto-connect, which
 * connects as soon as the BMS is in range. Every connection attempt has a
 * generation number, so late callbacks from old attempts are ignored.
 */
@SuppressLint("MissingPermission")
object BleLink {
    private val SVC: UUID = UUID.fromString("0000ffe0-0000-1000-8000-00805f9b34fb")
    private val CHR: UUID = UUID.fromString("0000ffe1-0000-1000-8000-00805f9b34fb")
    private val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    private const val PREFS = "ecosafar"

    /** Receives events on the main thread. */
    fun interface Listener {
        fun onEvent(e: Map<String, Any?>)
    }

    @Volatile var listener: Listener? = null

    private lateinit var app: Context
    private val thread = HandlerThread("EcoSafarBle").apply { start() }
    private val h = Handler(thread.looper)
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var inited = false

    // what we want to be connected to
    @Volatile private var mac: String? = null
    @Volatile private var name: String = ""
    @Volatile private var want = false

    // link state (touched only on the BLE thread, read anywhere)
    private var gatt: BluetoothGatt? = null
    private var rx: BluetoothGattCharacteristic? = null
    private var tx: BluetoothGattCharacteristic? = null
    @Volatile var state = "idle"
        private set
    @Volatile private var stateMsg = "Not connected"
    private var gen = 0
    private var attempt = 0
    private var refreshed = false
    private var lastStatus = 0
    @Volatile private var readyAt = 0L
    @Volatile private var lastRxAt = 0L
    @Volatile private var rxBytes = 0L
    @Volatile private var connects = 0
    @Volatile private var dual = false
    private var autoArmedAt = 0L

    // scanning
    @Volatile private var scanning = false
    private var scanForUser = false
    private val stopScanTask = Runnable { stopScanNow("done") }
    private var lastScanStart = 0L

    // waiting for the BMS with auto-connect: look for it with a scan now and then
    private val waitTick = object : Runnable {
        override fun run() {
            if (!want || state != "waiting") return
            if (!scanning) startScanNow(9000, user = false)
            h.postDelayed(this, 75_000)
        }
    }

    private val logLines = ArrayDeque<String>()

    // ------------------------------------------------------------------ public API (any thread)

    fun init(ctx: Context) {
        if (inited) return
        synchronized(this) {
            if (inited) return
            app = ctx.applicationContext
            val p = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            mac = p.getString("ble_mac", null)?.takeIf { it.isNotBlank() }
            name = p.getString("ble_name", "") ?: ""
            want = p.getBoolean("ble_want", false) && mac != null
            val f = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
            try {
                if (Build.VERSION.SDK_INT >= 33) app.registerReceiver(adapterReceiver, f, Context.RECEIVER_EXPORTED)
                else app.registerReceiver(adapterReceiver, f)
            } catch (e: Exception) {
                log("adapter receiver failed: ${e.message}")
            }
            inited = true
        }
    }

    /** Called when the service or app starts: reconnects to the saved BMS. */
    fun resume() = h.post {
        if (want && mac != null && gatt == null && state != "ready") {
            attempt = 0
            directConnect()
        }
    }

    fun setTarget(newMac: String?, newName: String?) = h.post {
        val m = newMac?.trim()?.uppercase()?.takeIf { it.isNotEmpty() }
        val changed = m != mac
        mac = m
        name = newName ?: ""
        want = m != null
        save()
        if (m == null) {
            closeGatt()
            setState("idle", "No BMS selected")
            return@post
        }
        if (changed || state != "ready") {
            closeGatt()
            attempt = 0
            refreshed = false
            directConnect()
        }
    }

    fun connect() = h.post {
        if (mac == null) return@post
        want = true
        save()
        if (state == "ready" || state == "connecting" || state == "discovering") return@post
        closeGatt()
        attempt = 0
        directConnect()
    }

    /** Drops the link and connects again (used when data stops). */
    fun reconnect() = h.post {
        if (mac == null) return@post
        log("reconnect requested")
        want = true
        closeGatt()
        attempt = 0
        h.postDelayed({ if (gatt == null) directConnect() }, 800)
    }

    fun disconnect() = h.post {
        want = false
        save()
        closeGatt()
        h.removeCallbacks(waitTick)
        setState("idle", "Disconnected")
    }

    /** Queues a command for the BMS. False if there is no link. */
    fun write(v: ByteArray): Boolean {
        if (state != "ready") return false
        h.post {
            val c = tx ?: return@post
            val type = if (c.properties and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE != 0)
                BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE else BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            enqueue(Op.Write(c, v.copyOf(), type))
        }
        return true
    }

    /** Starts a scan for the device list. Returns an error message, or null. */
    fun startUserScan(ms: Long): String? {
        val err = scanProblem()
        if (err != null) return err
        h.post {
            if (scanning) {
                stopScanNow("restart")
            }
            startScanNow(ms, user = true)
        }
        return null
    }

    fun stopUserScan() = h.post { if (scanning) stopScanNow("stopped") }

    fun snapshot(): Map<String, Any?> = mapOf(
        "state" to state,
        "msg" to stateMsg,
        "mac" to mac,
        "name" to name,
        "want" to want,
        "adapterOn" to adapterOn(),
        "scanning" to scanning,
        "dual" to dual,
        "connects" to connects,
        "lastRxMs" to if (lastRxAt == 0L) -1L else SystemClock.elapsedRealtime() - lastRxAt,
        "rxBytes" to rxBytes,
        "lastStatus" to lastStatus,
        "log" to synchronized(logLines) { logLines.toList() },
    )

    fun adapterOn(): Boolean = try {
        adapter()?.isEnabled == true
    } catch (e: Exception) {
        false
    }

    // ------------------------------------------------------------------ connection

    private fun adapter(): BluetoothAdapter? =
        (app.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    private fun hasConnectPerm() = Build.VERSION.SDK_INT < 31 ||
        app.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED

    private fun directConnect() {
        val m = mac ?: return
        if (!want) return
        if (!hasConnectPerm()) {
            setState("noperm", "Allow Nearby devices (Bluetooth) for EcoSafar")
            return
        }
        val a = adapter()
        if (a == null || !a.isEnabled) {
            setState("off", "Bluetooth is off")
            return
        }
        val dev = scanned[m] ?: try {
            a.getRemoteDevice(m)
        } catch (e: Exception) {
            setState("error", "Saved BMS address is not valid")
            return
        }
        connectNow(dev, auto = false)
    }

    private fun connectNow(dev: BluetoothDevice, auto: Boolean) {
        closeGatt()
        val g = ++gen
        connects++
        refreshed = false
        if (auto) {
            autoArmedAt = SystemClock.elapsedRealtime()
            setState("waiting", "Waiting for the BMS (connects by itself when in range)")
            h.removeCallbacks(waitTick)
            h.postDelayed(waitTick, 20_000)
        } else {
            setState("connecting", "Connecting to ${label()}…")
        }
        log("connect ${dev.address} ${if (auto) "auto" else "direct #$attempt"}")
        val cb = callback(g)
        gatt = try {
            if (Build.VERSION.SDK_INT >= 26) {
                dev.connectGatt(app, auto, cb, BluetoothDevice.TRANSPORT_LE, BluetoothDevice.PHY_LE_1M_MASK, h)
            } else {
                dev.connectGatt(app, auto, cb, BluetoothDevice.TRANSPORT_LE)
            }
        } catch (e: SecurityException) {
            setState("noperm", "Allow Nearby devices (Bluetooth) for EcoSafar")
            null
        } catch (e: Exception) {
            log("connectGatt failed: ${e.message}")
            null
        }
        if (gatt == null) {
            if (state != "noperm") failAttempt(g, "could not start the connection")
            return
        }
        if (!auto) {
            h.postDelayed({
                if (g == gen && state == "connecting") {
                    log("no answer in 20 s")
                    failAttempt(g, "timeout")
                }
            }, 20_000)
        }
    }

    private fun failAttempt(g: Int, why: String) {
        if (g != gen) return
        closeGatt()
        attempt++
        log("attempt failed ($why)")
        scheduleRetry()
    }

    private fun scheduleRetry() {
        if (!want || mac == null) {
            setState("idle", "Not connected")
            return
        }
        if (!adapterOn()) {
            setState("off", "Bluetooth is off")
            return
        }
        val n = attempt
        when {
            n == 1 && mac != null && scanned[mac!!] == null -> {
                // not seen since the app started: a short search tells Android how to reach it
                setState("connecting", "Looking for ${label()}…")
                if (!startScanNow(10_000, user = false)) {
                    h.postDelayed({ if (gatt == null && want) directConnect() }, 1800)
                }
            }
            n <= 2 -> {
                setState("connecting", "Connecting to ${label()}… (try ${n + 1})")
                h.postDelayed({ if (gatt == null && want) directConnect() }, 1200L * n + 600)
            }
            n == 3 -> {
                setState("connecting", "Looking for ${label()}…")
                if (!startScanNow(10_000, user = false)) armAuto()
            }
            else -> {
                val since = SystemClock.elapsedRealtime() - autoArmedAt
                if (since < 15_000) {
                    setState("waiting", "Waiting for the BMS (connects by itself when in range)")
                    h.postDelayed({ if (gatt == null && want) armAuto() }, 15_000)
                } else {
                    armAuto()
                }
            }
        }
    }

    private fun armAuto() {
        val m = mac ?: return
        val a = adapter() ?: return
        val dev = scanned[m] ?: try {
            a.getRemoteDevice(m)
        } catch (e: Exception) {
            return
        }
        connectNow(dev, auto = true)
    }

    private fun callback(g: Int) = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gt: BluetoothGatt, status: Int, newState: Int) {
            h.post {
                if (g != gen) {
                    try {
                        gt.close()
                    } catch (_: Exception) {
                    }
                    return@post
                }
                lastStatus = status
                if (newState == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
                    h.removeCallbacks(waitTick)
                    if (scanning && !scanForUser) stopScanNow("connected")
                    setState("discovering", "Connected, opening data channel…")
                    log("link up")
                    h.postDelayed({ if (g == gen) enqueue(Op.Discover()) }, 650)
                } else {
                    val wasReady = state == "ready"
                    log("link down, status $status ${statusName(status)}")
                    closeGatt()
                    if (wasReady) {
                        attempt = 0
                        emit(mapOf("e" to "lost"))
                    } else {
                        attempt++
                    }
                    scheduleRetry()
                }
            }
        }

        override fun onServicesDiscovered(gt: BluetoothGatt, status: Int) {
            h.post {
                if (g != gen) return@post
                opDone()
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    log("service discovery failed, status $status")
                    failAttempt(g, "discovery")
                    return@post
                }
                pickChannels(g, gt)
            }
        }

        override fun onDescriptorWrite(gt: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) {
            h.post {
                if (g != gen) return@post
                val op = busy
                opDone()
                if (status != BluetoothGatt.GATT_SUCCESS) log("notify switch-on status $status (continuing)")
                if (op is Op.Desc) ready(g)
            }
        }

        override fun onCharacteristicWrite(gt: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            h.post {
                if (g != gen) return@post
                if (status != BluetoothGatt.GATT_SUCCESS) log("command write status $status")
                opDone()
            }
        }

        @Deprecated("Android 12 and older")
        override fun onCharacteristicChanged(gt: BluetoothGatt, c: BluetoothGattCharacteristic) {
            @Suppress("DEPRECATION")
            val v = c.value?.copyOf() ?: return
            h.post { onRx(g, v) }
        }

        override fun onCharacteristicChanged(gt: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
            val v = value.copyOf()
            h.post { onRx(g, v) }
        }
    }

    private fun onRx(g: Int, v: ByteArray) {
        if (g != gen || v.isEmpty()) return
        lastRxAt = SystemClock.elapsedRealtime()
        rxBytes += v.size
        emit(mapOf("e" to "rx", "d" to v))
    }

    private fun pickChannels(g: Int, gt: BluetoothGatt) {
        val svc = gt.getService(SVC)
        if (svc == null) {
            val all = gt.services.joinToString { shortUuid(it.uuid) }
            if (!refreshed) {
                refreshed = true
                log("FFE0 not found ($all), clearing Android's Bluetooth cache")
                refreshCache(gt)
                h.postDelayed({ if (g == gen) enqueue(Op.Discover()) }, 1200)
                return
            }
            log("FFE0 not found ($all)")
            closeGatt()
            setState("error", "This device is not a JK BMS (no FFE0 service)")
            h.postDelayed({ if (want && gatt == null && state == "error") { attempt = 0; directConnect() } }, 60_000)
            return
        }
        val chars = svc.characteristics
        for (c in chars) log("channel ${shortUuid(c.uuid)} handle ${c.instanceId} props 0x${Integer.toHexString(c.properties)}")
        val notifyBits = BluetoothGattCharacteristic.PROPERTY_NOTIFY or BluetoothGattCharacteristic.PROPERTY_INDICATE
        val writeBits = BluetoothGattCharacteristic.PROPERTY_WRITE or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE
        val ffe1 = chars.filter { it.uuid == CHR }
        val r = ffe1.firstOrNull { it.properties and notifyBits != 0 } ?: chars.firstOrNull { it.properties and notifyBits != 0 }
        val w = ffe1.firstOrNull { it !== r && it.properties and writeBits != 0 }
            ?: ffe1.firstOrNull { it.properties and writeBits != 0 }
            ?: chars.firstOrNull { it.properties and writeBits != 0 }
        if (r == null || w == null) {
            log("no usable FFE1 channels")
            closeGatt()
            setState("error", "JK data channel not found on this device")
            return
        }
        rx = r
        tx = w
        dual = r !== w
        log("data from handle ${r.instanceId}, commands to handle ${w.instanceId}" + if (dual) " (two FFE1 channels)" else "")
        if (!gt.setCharacteristicNotification(r, true)) log("setCharacteristicNotification returned false")
        val d = r.getDescriptor(CCCD)
        if (d == null) {
            log("no CCCD on the data channel, notifications assumed on")
            ready(g)
            return
        }
        val v = if (r.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY != 0)
            BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE else BluetoothGattDescriptor.ENABLE_INDICATION_VALUE
        enqueue(Op.Desc(d, v))
    }

    private fun ready(g: Int) {
        if (g != gen) return
        attempt = 0
        readyAt = SystemClock.elapsedRealtime()
        lastRxAt = 0L
        setState("ready", "Connected · ${label()}")
        log("data channel open")
    }

    private fun closeGatt() {
        val old = gatt
        gatt = null
        rx = null
        tx = null
        ops.clear()
        busy = null
        gen++
        if (old != null) {
            try {
                old.disconnect()
            } catch (_: Exception) {
            }
            try {
                old.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun refreshCache(gt: BluetoothGatt): Boolean = try {
        gt.javaClass.getMethod("refresh").invoke(gt) as? Boolean ?: false
    } catch (e: Exception) {
        false
    }

    // ------------------------------------------------------------------ one GATT operation at a time

    private sealed class Op(val timeoutMs: Long) {
        class Discover : Op(15_000)
        class Desc(val d: BluetoothGattDescriptor, val v: ByteArray) : Op(6_000)
        class Write(val c: BluetoothGattCharacteristic, val v: ByteArray, val type: Int) : Op(3_000)
    }

    private val ops = ArrayDeque<Op>()
    private var busy: Op? = null
    private var writeFails = 0

    private fun enqueue(op: Op) {
        if (op is Op.Write && ops.size > 20) {
            log("command queue full, dropping")
            return
        }
        ops.addLast(op)
        pump()
    }

    private fun opDone() {
        busy = null
        pump()
    }

    @Suppress("DEPRECATION")
    private fun pump() {
        if (busy != null) return
        val op = ops.removeFirstOrNull() ?: return
        val gt = gatt ?: run {
            ops.clear()
            return
        }
        busy = op
        val g = gen
        val ok = try {
            when (op) {
                is Op.Discover -> gt.discoverServices()
                is Op.Desc -> if (Build.VERSION.SDK_INT >= 33) {
                    gt.writeDescriptor(op.d, op.v) == BluetoothStatusCodes.SUCCESS
                } else {
                    op.d.value = op.v
                    gt.writeDescriptor(op.d)
                }
                is Op.Write -> if (Build.VERSION.SDK_INT >= 33) {
                    gt.writeCharacteristic(op.c, op.v, op.type) == BluetoothStatusCodes.SUCCESS
                } else {
                    op.c.writeType = op.type
                    op.c.value = op.v
                    gt.writeCharacteristic(op.c)
                }
            }
        } catch (e: Exception) {
            log("GATT call failed: ${e.message}")
            false
        }
        if (!ok) {
            busy = null
            when (op) {
                is Op.Write -> {
                    writeFails++
                    log("command not sent ($writeFails)")
                    if (writeFails >= 5) {
                        writeFails = 0
                        failAttempt(g, "commands keep failing")
                    } else {
                        h.postDelayed({ pump() }, 150)
                    }
                }
                else -> failAttempt(g, "GATT busy")
            }
            return
        }
        if (op is Op.Write) writeFails = 0
        h.postDelayed({
            if (busy === op && g == gen) {
                log("GATT operation timed out")
                busy = null
                if (op is Op.Write) pump() else failAttempt(g, "GATT timeout")
            }
        }, op.timeoutMs)
    }

    // ------------------------------------------------------------------ scanning

    private fun scanProblem(): String? {
        val a = adapter() ?: return "This phone has no Bluetooth"
        if (!a.isEnabled) return "Bluetooth is off. Turn it on and try again."
        if (Build.VERSION.SDK_INT >= 31) {
            if (app.checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN) != PackageManager.PERMISSION_GRANTED)
                return "Allow Nearby devices (Bluetooth) for EcoSafar"
        } else {
            if (app.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED)
                return "Allow Location for EcoSafar (Android needs it to find Bluetooth devices)"
            if (!locationOn()) return "Turn on Location (GPS). Android needs it to find Bluetooth devices."
        }
        return null
    }

    private fun locationOn(): Boolean = try {
        val lm = app.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        if (Build.VERSION.SDK_INT >= 28) lm.isLocationEnabled
        else lm.isProviderEnabled(LocationManager.GPS_PROVIDER) || lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
    } catch (e: Exception) {
        true
    }

    private val scanCb = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, r: ScanResult) {
            h.post { onScan(r) }
        }

        override fun onBatchScanResults(results: MutableList<ScanResult>) {
            h.post { results.forEach { onScan(it) } }
        }

        override fun onScanFailed(errorCode: Int) {
            h.post {
                scanning = false
                val msg = when (errorCode) {
                    SCAN_FAILED_ALREADY_STARTED -> null
                    SCAN_FAILED_APPLICATION_REGISTRATION_FAILED -> "Android refused the scan. Wait 30 seconds and try again."
                    else -> "Scan failed (code $errorCode)"
                }
                log("scan failed $errorCode")
                if (scanForUser) emit(mapOf("e" to "scanEnd", "err" to msg))
                if (!scanForUser && want && state == "connecting") armAuto()
            }
        }
    }

    private val lastSeen = HashMap<String, Long>()

    /** Devices seen in a scan, by MAC. They carry the right address type (public or random). */
    private val scanned = HashMap<String, BluetoothDevice>()

    private fun onScan(r: ScanResult) {
        if (!scanning) return
        val dev = r.device ?: return
        val addr = dev.address ?: return
        val rec = r.scanRecord
        val nm = (rec?.deviceName ?: try {
            dev.name
        } catch (_: SecurityException) {
            null
        } ?: "").trim()
        val hasSvc = rec?.serviceUuids?.any { it.uuid == SVC } == true
        scanned[addr.uppercase()] = dev
        if (addr.equals(mac, ignoreCase = true) && want && gatt == null || addr.equals(mac, ignoreCase = true) && want && state == "waiting") {
            log("BMS seen (${r.rssi} dBm), connecting")
            if (!scanForUser) stopScanNow("found")
            attempt = 0
            connectNow(dev, auto = false)
        }
        if (!scanForUser) return
        val now = SystemClock.elapsedRealtime()
        if (now - (lastSeen[addr] ?: 0L) < 700) return
        lastSeen[addr] = now
        val up = nm.uppercase()
        emit(mapOf("e" to "scan", "mac" to addr, "name" to nm, "rssi" to r.rssi,
            "jk" to (hasSvc || up.startsWith("JK") || up.contains("BMS"))))
    }

    private fun startScanNow(ms: Long, user: Boolean): Boolean {
        val a = adapter() ?: return false
        if (scanProblem() != null) return false
        val scanner = a.bluetoothLeScanner ?: return false
        val now = SystemClock.elapsedRealtime()
        if (!user && now - lastScanStart < 8_000) return false
        val settings = ScanSettings.Builder()
            .setScanMode(if (user) ScanSettings.SCAN_MODE_LOW_LATENCY else ScanSettings.SCAN_MODE_BALANCED)
            .build()
        val filters = if (user || mac == null) null else listOf(ScanFilter.Builder().setDeviceAddress(mac).build())
        return try {
            scanner.startScan(filters, settings, scanCb)
            scanning = true
            scanForUser = user
            lastScanStart = now
            lastSeen.clear()
            h.removeCallbacks(stopScanTask)
            h.postDelayed(stopScanTask, ms)
            log(if (user) "searching for Bluetooth devices" else "looking for the saved BMS")
            true
        } catch (e: Exception) {
            log("scan could not start: ${e.message}")
            false
        }
    }

    private fun stopScanNow(why: String) {
        h.removeCallbacks(stopScanTask)
        if (!scanning) return
        scanning = false
        try {
            adapter()?.bluetoothLeScanner?.stopScan(scanCb)
        } catch (_: Exception) {
        }
        val forUser = scanForUser
        scanForUser = false
        if (forUser) emit(mapOf("e" to "scanEnd", "err" to null))
        else if (why == "done" && want && gatt == null && state == "connecting") {
            log("BMS not seen, waiting for it")
            armAuto()
        }
    }

    // ------------------------------------------------------------------ adapter on/off

    private val adapterReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            val s = i.getIntExtra(BluetoothAdapter.EXTRA_STATE, -1)
            h.post {
                when (s) {
                    BluetoothAdapter.STATE_ON -> {
                        log("Bluetooth turned on")
                        if (want && mac != null) {
                            attempt = 0
                            h.postDelayed({ if (gatt == null) directConnect() }, 1500)
                        } else {
                            setState("idle", "Not connected")
                        }
                    }
                    BluetoothAdapter.STATE_TURNING_OFF, BluetoothAdapter.STATE_OFF -> {
                        if (state != "off") log("Bluetooth turned off")
                        val wasReady = state == "ready"
                        closeGatt()
                        scanning = false
                        if (wasReady) emit(mapOf("e" to "lost"))
                        setState("off", "Bluetooth is off")
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ helpers

    private fun label() = name.ifBlank { mac ?: "BMS" }

    private fun save() {
        app.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("ble_mac", mac ?: "")
            .putString("ble_name", name)
            .putBoolean("ble_want", want)
            .apply()
    }

    private fun setState(s: String, msg: String) {
        val changed = s != state || msg != stateMsg
        state = s
        stateMsg = msg
        if (changed) {
            emit(mapOf("e" to "state", "state" to s, "msg" to msg, "mac" to mac, "name" to name, "dual" to dual))
        }
    }

    private fun emit(e: Map<String, Any?>) {
        val l = listener ?: return
        main.post {
            try {
                l.onEvent(e)
            } catch (_: Exception) {
            }
        }
    }

    fun log(s: String) {
        val t = java.text.SimpleDateFormat("HH:mm:ss", java.util.Locale.US).format(java.util.Date())
        val line = "$t  $s"
        synchronized(logLines) {
            logLines.addLast(line)
            while (logLines.size > 200) logLines.removeFirst()
        }
        android.util.Log.i("EcoSafarBle", s)
        emit(mapOf("e" to "log", "m" to line))
    }

    private fun shortUuid(u: UUID): String {
        val s = u.toString()
        return if (s.endsWith("-0000-1000-8000-00805f9b34fb")) s.substring(4, 8).uppercase() else s
    }

    private fun statusName(s: Int) = when (s) {
        0 -> "(normal)"
        8 -> "(link timeout, BMS out of range)"
        19 -> "(BMS closed the link)"
        22 -> "(phone closed the link)"
        34 -> "(no response)"
        62 -> "(could not establish)"
        133 -> "(GATT error 133, common on Android, retrying)"
        147 -> "(connection timeout)"
        else -> ""
    }
}
