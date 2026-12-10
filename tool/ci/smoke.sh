#!/bin/bash
# Usage: smoke.sh <api> <apk>   (runs inside the emulator job)
API=$1
APK=$2
mkdir -p shots
adb wait-for-device
adb install -r -g "$APK" || { echo "INSTALL FAILED"; exit 1; }
adb logcat -c
python3 tool/ci/ui.py "$API" 2>&1 | tee shots/steps.txt
code=${PIPESTATUS[0]}
adb logcat -d -b crash > shots/crash.txt
adb logcat -d > shots/logcat_full.txt
grep -E "flutter|AndroidRuntime|EcoSafar|BMS:|FATAL|ForegroundService" shots/logcat_full.txt | tail -400 > shots/log.txt
echo "================ CRASH BUFFER ================"
head -120 shots/crash.txt
echo "================ APP LOG ================"
grep -E "flutter|EcoSafar|AndroidRuntime" shots/log.txt | tail -120
exit $code
