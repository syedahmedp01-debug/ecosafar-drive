#!/bin/bash
# The Android app's own code against the real firmware and server script on this computer.  usage: phone.sh <folder for programs>
cd "$(dirname "$0")/.." || exit 1
OUT=$1
export SIM_PORT=$((9000 + $$ % 400)) SIM_SERVER=$((9400 + $$ % 400)) SIM_STORE=$OUT/phone.store
rm -f "$SIM_STORE" "$OUT/lines"
mkfifo "$OUT/lines"
exec 3<>"$OUT/lines"  # an input that stays open and empty
g++ -std=c++17 -O1 -DSIM_NET -I test/sim -o "$OUT/live" test/live.cpp || exit 1
node test/google.js "$SIM_SERVER" > /dev/null & G=$!
(while :; do "$OUT/live" twin 1 <&3; sleep .5; done) > "$OUT/phone.log" 2>&1 & B=$!  # started again after an update, as the ESP32 does
trap 'pkill -P $B; kill $B $G 2>/dev/null' EXIT
sleep 3
curl -s -X POST "localhost:$SIM_PORT/api/setup" -H 'X-Pin: 2468' -d 'ssid=Home&pass=secret12' || exit 1
echo
gradle -p android $GRADLE_OPTIONS --console=plain -q testReleaseUnitTest --rerun
R=$?
grep -h "update of" "$OUT/phone.log" | sort | uniq -c
python3 - <<'P'
import glob, xml.etree.ElementTree as E
for f in glob.glob('android/app/build/test-results/testReleaseUnitTest/*.xml'):
    for c in E.parse(f).getroot().iter('testcase'):
        bad = c.find('failure')
        print(f"{c.get('name'):34} {float(c.get('time')):5.1f} s  {'FAILED ' + bad.get('message', '')[:300] if bad is not None else 'skipped' if c.find('skipped') is not None else 'ok'}")
P
exit $R
