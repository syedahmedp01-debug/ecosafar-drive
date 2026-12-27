#!/bin/bash
# Usage: smoke.sh <api> <apk>   (runs inside the emulator job)
# On API 34 (only) a simulated JK BMS joins the emulator's Bluetooth (netsim) and the
# UI test connects to it for real.
API=$1
APK=$2
mkdir -p shots
adb wait-for-device
# CI emulators are slow: the Pixel Launcher keeps raising "isn't responding"
# dialogs that swallow taps and key presses. Crashes of our app are still
# caught (process check + crash buffer).
adb shell settings put global hide_error_dialogs 1
adb shell settings put global anr_show_background 0
adb shell settings put secure immersive_mode_confirmations confirmed # no "Viewing full screen" hint over the driving display
adb install -r -g "$APK" || { echo "INSTALL FAILED"; exit 1; }
ADMIN_APK="$(dirname "$APK")/admin-release.apk"
[ -f "$ADMIN_APK" ] && { adb install -r -g "$ADMIN_APK" || { echo "ADMIN INSTALL FAILED"; exit 1; }; }
# test copy of the EcoSafar Fleet cloud script (the phone reaches it at 10.0.2.2:8787)
node tool/ci/gs_fake.js serve 8787 test-key-123 > shots/server.log 2>&1 &
adb logcat -c
UIARGS="$API"
if [ "$API" = 34 ]; then
  adb shell cmd bluetooth_manager enable >/dev/null 2>&1
  sleep 3
  python3 tool/ci/fake_jk.py --transport android-netsim --profile new --seconds 2400 > shots/fake_jk.log 2>&1 &
  for i in $(seq 1 20); do grep -q "advertising as" shots/fake_jk.log && break; sleep 1; done
  cat shots/fake_jk.log
  if grep -q "advertising as" shots/fake_jk.log; then UIARGS="$API --ble"; else echo "SIMULATED BMS DID NOT START"; exit 1; fi
fi
timeout 2400 python3 tool/ci/ui.py $UIARGS 2>&1 | tee shots/steps.txt
code=${PIPESTATUS[0]}
pkill -f fake_jk.py || true
pkill -f gs_fake.js || true
timeout 120 adb logcat -d -b crash > shots/crash.txt
timeout 180 adb logcat -d > shots/logcat_full.txt
grep -E "flutter|AndroidRuntime|EcoSafar|BMS:|FATAL|ForegroundService" shots/logcat_full.txt | tail -600 > shots/log.txt
echo "================ CRASH BUFFER ================"
head -120 shots/crash.txt
echo "================ BLUETOOTH LINK LOG ================"
grep -E "EcoSafarBle" shots/logcat_full.txt | tail -80
echo "================ SIMULATED BMS LOG (tail) ================"
[ -f shots/fake_jk.log ] && tail -40 shots/fake_jk.log
echo "================ TEST CLOUD SERVER LOG (tail) ================"
tail -25 shots/server.log
echo "================ APP LOG ================"
grep -E "flutter|EcoSafar|AndroidRuntime" shots/log.txt | grep -v EcoSafarBle | tail -120
exit $code
