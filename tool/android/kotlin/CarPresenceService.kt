package pk.ecosafar.ecosafar_drive

import android.companion.AssociationInfo
import android.companion.CompanionDeviceService
import android.companion.DevicePresenceEvent
import android.util.Log
import androidx.annotation.RequiresApi

/**
 * Android 12+: Android binds this service when the paired car's BMS comes in range, even if the
 * phone had closed EcoSafar Drive. It restarts logging (allowed for companion-device apps).
 */
@RequiresApi(31)
class CarPresenceService : CompanionDeviceService() {
    private fun near(why: String) {
        Log.i("EcoSafar", "CAR: $why")
        Revive.now(applicationContext, "car nearby")
    }

    @Deprecated("Android 12")
    override fun onDeviceAppeared(address: String) = near("BMS in range ($address)")

    // Android 12 declares this one abstract: it must exist, or Android 12 crashes calling it
    @Deprecated("Android 12")
    override fun onDeviceDisappeared(address: String) {
    }

    @RequiresApi(33)
    @Deprecated("Android 13-15")
    override fun onDeviceAppeared(associationInfo: AssociationInfo) =
        near("BMS in range (${associationInfo.deviceMacAddress})")

    @RequiresApi(36)
    override fun onDevicePresenceEvent(event: DevicePresenceEvent) {
        if (event.event == DevicePresenceEvent.EVENT_BLE_APPEARED ||
            event.event == DevicePresenceEvent.EVENT_BT_CONNECTED
        ) near("BMS in range (event ${event.event})")
    }
}
