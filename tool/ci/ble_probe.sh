#!/bin/bash
# Probe: does the emulator's Bluetooth (netsim) see a Bumble virtual JK BMS?
set -x
echo "XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR TMPDIR=$TMPDIR"
ls -la "${XDG_RUNTIME_DIR:-/tmp}" | grep -i -E "netsim|android" ; ls /tmp | grep -i -E "netsim|android"
find / -name 'netsim*.ini' 2>/dev/null | head
pgrep -a netsim | head; pgrep -a -f netsimd | head
adb shell settings get global bluetooth_on
adb shell cmd bluetooth_manager enable; sleep 8
adb shell settings get global bluetooth_on
adb shell dumpsys bluetooth_manager | head -30
python3 tool/ci/fake_jk.py --transport android-netsim --profile new --seconds 150 > fake.log 2>&1 &
sleep 15; cat fake.log
for n in /usr/local/lib/android/sdk/emulator/netsim "$ANDROID_HOME/emulator/netsim" "$ANDROID_SDK_ROOT/emulator/netsim"; do [ -x "$n" ] && { "$n" devices -v; "$n" devices; break; }; done
for k in 1 2 3; do adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; if adb shell cat /sdcard/u.xml | grep -q "isn't responding"; then python3 - <<'PY'
import re, subprocess
x = subprocess.run(['adb','shell','cat','/sdcard/u.xml'],capture_output=True,text=True).stdout
m = re.search(r'text="Wait"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', x)
print('ANR wait', m)
if m:
    a,b,c,d = map(int, m.groups()); subprocess.run(['adb','shell','input','tap',str((a+c)//2),str((b+d)//2)])
PY
sleep 2; fi; done
adb shell am start -a android.settings.BLUETOOTH_SETTINGS; sleep 4
adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb shell cat /sdcard/u.xml | grep -o 'text="[^"]*"' | head -30
# tap "Pair new device"
python3 - <<'PY'
import re, subprocess
x = subprocess.run(['adb','shell','cat','/sdcard/u.xml'],capture_output=True,text=True).stdout
m = re.search(r'text="Pair new device"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', x)
print('pair button', m)
if m:
    a,b,c,d = map(int, m.groups()); subprocess.run(['adb','shell','input','tap',str((a+c)//2),str((b+d)//2)])
PY
sleep 20
adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb shell cat /sdcard/u.xml | grep -o 'text="[^"]*"' | head -40
mkdir -p shots; adb exec-out screencap -p > shots/probe_pair.png
adb shell dumpsys bluetooth_manager | grep -i -E "JK|20:21:11|scan|LE" | head -30
sleep 5; cat fake.log
echo PROBE DONE
