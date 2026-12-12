package pk.ecosafar.ecosafar_drive

import android.app.Activity
import android.bluetooth.le.ScanFilter
import android.companion.AssociationInfo
import android.companion.AssociationRequest
import android.companion.BluetoothLeDeviceFilter
import android.companion.CompanionDeviceManager
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log

/**
 * Pairs the app with the car's BMS through Android's own "companion device" system.
 *
 * With the association (one "Allow" tap), Android itself:
 *  - removes battery optimisation for the app (no "Unrestricted" setting needed),
 *  - lets it use data and start its logging service from the background,
 *  - on Android 12+, wakes the app when the car's BMS comes in range (CarPresenceService),
 *    even if the phone had closed it.
 * The app's own Bluetooth link to the BMS is unchanged.
 */
object CarCompanion {
    private const val REQ = 7201
    private val h = Handler(Looper.getMainLooper())
    private var pending: ((String) -> Unit)? = null
    private var pendingMac = ""

    private fun cdm(ctx: Context): CompanionDeviceManager? =
        if (Build.VERSION.SDK_INT >= 26) ctx.getSystemService(CompanionDeviceManager::class.java) else null

    fun supported(ctx: Context): Boolean =
        Build.VERSION.SDK_INT >= 26 &&
            ctx.packageManager.hasSystemFeature("android.software.companion_device_setup")

    /** MAC addresses this app is associated with. */
    fun associations(ctx: Context): List<String> {
        val m = cdm(ctx) ?: return emptyList()
        return try {
            if (Build.VERSION.SDK_INT >= 33) {
                m.myAssociations.mapNotNull { it.deviceMacAddress?.toString()?.uppercase() }
            } else {
                @Suppress("DEPRECATION")
                m.associations.map { it.uppercase() }
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    fun isAssociated(ctx: Context, mac: String): Boolean = associations(ctx).contains(mac.uppercase())

    /**
     * Shows Android's "Allow EcoSafar Drive to access <BMS>?" dialog for this BMS.
     * [done] gets "ok", "already", "unsupported", "no_screen", "cancelled" or an error text.
     * The BMS must be advertising (not connected to any phone) while Android looks for it.
     */
    fun associate(ctx: Context, mac: String, name: String, done: (String) -> Unit) {
        val m = cdm(ctx)
        if (m == null || !supported(ctx)) return done("unsupported")
        if (isAssociated(ctx, mac)) {
            observe(ctx, mac)
            return done("already")
        }
        val act = MainActivity.current ?: return done("no_screen")
        val req = AssociationRequest.Builder()
            .addDeviceFilter(
                BluetoothLeDeviceFilter.Builder()
                    .setScanFilter(ScanFilter.Builder().setDeviceAddress(mac.uppercase()).build())
                    .build()
            )
            .setSingleDevice(true)
            .build()
        pending = done
        pendingMac = mac.uppercase()
        // Android gives up by itself if it can't find the BMS; this is a safety net
        h.postDelayed({ finish("timeout") }, 60_000)
        Log.i("EcoSafar", "CAR: asking to pair with $name $mac")
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                m.associate(req, act.mainExecutor, object : CompanionDeviceManager.Callback() {
                    override fun onAssociationPending(intentSender: IntentSender) {
                        launch(act, intentSender)
                    }

                    override fun onAssociationCreated(associationInfo: AssociationInfo) {
                        observe(ctx, pendingMac)
                        finish("ok")
                    }

                    override fun onFailure(error: CharSequence?) {
                        finish(error?.toString() ?: "failed")
                    }
                })
            } else {
                @Suppress("DEPRECATION")
                m.associate(req, object : CompanionDeviceManager.Callback() {
                    @Deprecated("API < 33")
                    override fun onDeviceFound(chooserLauncher: IntentSender) {
                        launch(act, chooserLauncher)
                    }

                    override fun onFailure(error: CharSequence?) {
                        finish(error?.toString() ?: "failed")
                    }
                }, h)
            }
        } catch (e: Exception) {
            finish("error: ${e.message}")
        }
    }

    private fun launch(act: Activity, s: IntentSender) {
        try {
            @Suppress("DEPRECATION")
            act.startIntentSenderForResult(s, REQ, null, 0, 0, 0)
        } catch (e: Exception) {
            finish("error: ${e.message}")
        }
    }

    /** From MainActivity.onActivityResult: the user answered the dialog. */
    fun onResult(ctx: Context, requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQ) return false
        if (resultCode == Activity.RESULT_OK) {
            // Android 13+ also calls onAssociationCreated; older versions only report here
            if (Build.VERSION.SDK_INT < 33) {
                observe(ctx, pendingMac)
                finish("ok")
            }
        } else {
            finish("cancelled")
        }
        return true
    }

    private fun finish(r: String) {
        val cb = pending ?: return
        pending = null
        h.removeCallbacksAndMessages(null)
        Log.i("EcoSafar", "CAR: pairing result $r")
        h.post { cb(r) }
    }

    /** Android 12+: wake the app (CarPresenceService) when this BMS comes in range. */
    fun observe(ctx: Context, mac: String) {
        if (Build.VERSION.SDK_INT < 31 || mac.isEmpty()) return
        try {
            @Suppress("DEPRECATION")
            cdm(ctx)?.startObservingDevicePresence(mac.uppercase())
            Log.i("EcoSafar", "CAR: watching for $mac")
        } catch (e: Exception) {
            Log.w("EcoSafar", "CAR: presence watch failed: ${e.message}")
        }
    }

    /** Re-applies presence watching for every association (after an update or a restart). */
    fun observeAll(ctx: Context) {
        for (mac in associations(ctx)) observe(ctx, mac)
    }

    fun openAppInfo(ctx: Context) {
        try {
            ctx.startActivity(
                Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                    .setData(android.net.Uri.parse("package:" + ctx.packageName))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (_: Exception) {
        }
    }
}
