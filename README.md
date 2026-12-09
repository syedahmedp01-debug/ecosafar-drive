# EcoSafar Drive

Android app for the EcoSafar Mehran EV: JK BMS live data, range, trips, charging, battery health.

## Build the APK (free, no PC setup)
1. Create a new **private** repository on GitHub and upload everything in this folder (keep the `.github` folder).
2. Open the **Actions** tab. The "Build APK" job starts by itself (about 8 minutes).
3. When it is green, open the run and download **EcoSafar-Drive-APK** under Artifacts.
4. Unzip it, copy `app-release.apk` to your phone and install it (allow "install unknown apps").

## Build on your own PC (optional)
Install Flutter 3.27, then in this folder:
```
flutter create . --platforms android --org pk.ecosafar --project-name ecosafar_drive
python3 tool/patch_android.py
flutter build apk --release
```

## First use
- Open the app, tap **Demo** to see every screen with a simulated car.
- Tap **Scan**, then pick your JK BMS. The app remembers it and reconnects by itself.
- Settings > Raw data viewer: check that voltage, current and SOC match the JK app.
  If not, change "Data layout" and check again.

## Files
- `lib/jk_protocol.dart`  JK Bluetooth protocol and data decoding
- `lib/bms_service.dart`  Bluetooth connection + demo simulator
- `lib/gps_service.dart`  speed and distance from phone GPS
- `lib/engine.dart`       trips, km/Ah, range, charging, capacity, resistance, life
- `lib/db.dart`           storage on the phone + settings
- `lib/screens/`          Live, Usage, Charging, Health, Settings
