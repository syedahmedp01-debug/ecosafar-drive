package pk.ecosafar.ecosafar_drive

import android.annotation.SuppressLint
import android.app.Application
import android.bluetooth.BluetoothAdapter
import android.content.Intent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/** Flutter channels for BleLink: "ecosafar/ble" (calls) and "ecosafar/ble/events". */
object BleChannel {
    @SuppressLint("MissingPermission")
    fun attach(app: Application, engine: FlutterEngine) {
        BleLink.init(app)
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "ecosafar/ble").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "snapshot" -> result.success(BleLink.snapshot())
                    "setTarget" -> {
                        BleLink.setTarget(call.argument<String>("mac"), call.argument<String>("name"))
                        result.success(true)
                    }
                    "connect" -> {
                        BleLink.connect()
                        result.success(true)
                    }
                    "reconnect" -> {
                        BleLink.reconnect()
                        result.success(true)
                    }
                    "disconnect" -> {
                        BleLink.disconnect()
                        result.success(true)
                    }
                    "write" -> result.success(BleLink.write(call.argument<ByteArray>("data") ?: ByteArray(0)))
                    "startScan" -> result.success(BleLink.startUserScan((call.argument<Int>("ms") ?: 12000).toLong()))
                    "stopScan" -> {
                        BleLink.stopUserScan()
                        result.success(true)
                    }
                    "adapterOn" -> result.success(BleLink.adapterOn())
                    "requestEnable" -> {
                        try {
                            app.startActivity(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        } catch (e: Exception) {
                            BleLink.log("could not open the Bluetooth prompt: ${e.message}")
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("ble", e.message, null)
            }
        }
        EventChannel(messenger, "ecosafar/ble/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                BleLink.listener = BleLink.Listener { e -> events.success(e) }
                BleLink.resume()
            }

            override fun onCancel(arguments: Any?) {
                BleLink.listener = null
            }
        })
    }
}
