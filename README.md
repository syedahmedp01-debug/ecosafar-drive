# EcoSafar Drive (v2)

Customer app for EcoSafar EV conversions (Suzuki Mehran EV, 24S LiFePO4, JK BMS).

**Download the latest APK:**
https://github.com/syedahmedp01-debug/ecosafar-drive/releases/download/latest/EcoSafar-Drive.apk

## What it does
- Connects to the JK BMS over Bluetooth (both old and new JK Bluetooth modules, firmware 10 to 19+).
- Live pack, cells, temperatures, alarms and every JK protection setting (editing needs the admin password).
- Records trips with the phone's GPS, car on/off times, charging sessions, energy, cost and savings.
- Learns real consumption (Wh/km, km per Ah) and predicts range overall and by speed.
- Battery health: capacity (SOH), internal resistance trend at 25 °C, weak-cell detection, cycle life.
- Keeps running in the background (foreground service, restarts after reboot).
- Stores everything offline and uploads it to the EcoSafar Google Drive when there is internet
  (`cloud/EcoSafarFleet.gs`, setup in `cloud/SETUP.md`).
- Admin password set once during setup; it locks all settings and cannot be changed later.
- Customer consent screen before any data is shared.

## Build
Every push builds the APK on GitHub Actions and publishes it as the `latest` release.
The workflow runs the unit tests in `test/` (decoder checked against real JK frames).

## Layout
- `lib/bms/` JK protocol, frame assembler, Bluetooth connection manager, demo
- `lib/logic/engine.dart` trips, charging, range, health, alerts
- `lib/cloud/uploader.dart` offline queue and upload
- `lib/ui/` screens
- `tool/android/` background service, boot receiver, notifications (Kotlin) and resources
- `tool/make_icons.py` app icon and splash (`python3 tool/make_icons.py logo.png` for the real logo)
