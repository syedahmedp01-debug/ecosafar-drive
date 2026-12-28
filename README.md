# EcoSafar Drive (v3)

Customer app for EcoSafar EV conversions (Suzuki Mehran EV, 24S LiFePO4, JK BMS).

**Download the latest APK:**
https://github.com/syedahmedp01-debug/ecosafar-drive/releases/download/latest/EcoSafar-Drive.apk

## What it does
- Connects to the JK BMS over Bluetooth (both old and new JK Bluetooth modules, firmware 10 to 19+).
- Records trips, charges and battery readings in the background, goes on after the phone closed or
  froze the app, and finds charges nobody saw from the BMS's own counter.
- Counts what really goes in and out: true percentage (no false 100 %), true capacity and health next
  to what the BMS says, health expected for the age and use.
- Stores every cell's voltage and resistance at every percent, and shows how each cell changes.
- Joins interrupted charges into one session and marks the times without data in its curves.
- Colours the route by speed, removes GPS jumps, and splits each trip's energy into tyres, air,
  brakes, standing and the rest.
- Range by speed and "Can I reach" on the map, savings and CO2 against petrol.
- Insights: what the car's own readings show, each with the numbers behind it, worked out on the phone.
- Driving display for the dashboard or mirrored in the windscreen.
- Every JK protection setting (editing needs the admin password).
- Keeps everything offline and uploads it to the EcoSafar Google Drive when there is internet
  (`cloud/EcoSafarFleet.gs`, setup in `cloud/SETUP.md`).
- Admin password set once during setup; it locks all settings and cannot be changed later.
- Customer consent screen before any data is shared.

## Build
A push to `main` builds both APKs on GitHub Actions and publishes them as the `latest` release. For a
test build of another branch start the workflow by hand (Actions, Run workflow): it builds the APK,
runs it on emulated phones and keeps the APK and the screenshots as artifacts, without publishing.

`flutter test` replays drives, charges and phone dropouts through the real engine and opens every
screen on narrow and wide phones.

## Layout
- `lib/bms/` JK protocol, frame assembler, Bluetooth connection manager, demo
- `lib/logic/engine*.dart` trips, charging, range, health, alerts, and what survives a restart
- `lib/logic/battery_analysis.dart` capacity, true percentage, sessions, places (same method as the server)
- `lib/logic/track.dart` GPS cleaning, brake and air energy; `insights.dart` findings
- `lib/cloud/uploader.dart` offline queue and upload
- `lib/ui/drive/` the look: scene, charts, map; `lib/ui/screens/` the tabs; `lib/ui/pages/` the pages behind them
- `tool/android/` background service, boot receiver, notifications (Kotlin) and resources
- `tool/make_icons.py` app icon and splash (`python3 tool/make_icons.py logo.png` for the real logo)

## Inverter
`inverter/` is a separate project: an ESP32 directly on the RS232 port of a Ziewnic solar inverter, with its own app (phone and
browser), every numbered setting, and a free Google server ([inverter/README.md](inverter/README.md)). It has its own workflow and
its own release, `inverter-latest`; nothing in it is built into the EcoSafar Drive apps.
