# The phone app

A small Android app (Android 7 and newer) around the same page that the box and the server show (`../app`). It adds what a web page can't do:

- `Net.kt` finds the box in the home Wi-Fi and talks to it, through the Wi-Fi even when Android prefers mobile data. It speaks
  plain http to home addresses only, and https to the owner's Google server and two weather services only.
- `Watch.kt` looks about every 15 minutes for news and notifies, also with the app closed and after a restart of the phone.
- `Widget.kt` shows sun, home, battery and grid on the home screen: what `Watch.kt` or the page has seen last. A touch on the arrow looks again.
  The words of the notifications and of the widget come from the page (`phoneWords()` in `80-start.js`), so they are in the app's language.
- `UsbCable.kt` and `Flasher.kt` program a new ESP32 or ESP32-S3 at the phone's USB port.
- `MainActivity.kt` is the window: joining the box's own Wi-Fi during setup, the back button, sending the box a new program.

## Build

```
python3 ../build.py              the page, into app/src/main/assets
pio run -d ..                    the box's program
python3 ../pack.py               puts it into the assets too
gradle assembleRelease           app/build/outputs/apk/release/app-release.apk
```

Needs JDK 17 or newer, Gradle 8.13 or newer and the Android SDK (`ANDROID_HOME`). There is no Gradle wrapper.
The version is the one in `EcoInverter.ino`; `BUILD_NUMBER` gives the version code.

**Signing:** with `ECOSAFAR_STORE_FILE` and `ECOSAFAR_STORE_PASSWORD` it gets the EcoSafar key (GitHub does this), otherwise the debug key of
this computer. An app signed with another key can't be installed over it: the old one has to be removed first.

## Test

`../test/phone.sh <folder>` runs `PhoneTest.kt` and `WidgetTest.kt`: this code on Android 7 and 15 (Robolectric) against the real firmware and server
script. With `SHOTS=<folder>` it draws the widget in every size, language and light; `widget-en-day-320-190.png` is also `res/drawable-nodpi/widget_preview.png`.
With `QEMU=<qemu-system-xtensa of Espressif>` it also programs two emulated boards, whose loader is the ROM of the real chips.
`../test/emulator.js` drives the finished APK on an emulator. `node icon.js` draws the icons again.
