#!/bin/bash
# Every test that runs on a computer without an inverter, an ESP32 or a phone.  usage: run.sh [folder for programs and logs]
# Needs g++, node with playwright, and for the phone app gradle and ANDROID_HOME (left out when they are missing).
cd "$(dirname "$0")/.." || exit 1
OUT=${1:-$(mktemp -d)}
mkdir -p "$OUT/phone" "$OUT/shots"
python3 build.py --check && python3 build.py > /dev/null || exit 1  # the second writes the phone app's page, which is not in git
g++ -std=c++17 -O1 -Wall -Wextra -I test/sim -o "$OUT/firmware_test" test/firmware_test.cpp && g++ -std=c++17 -O1 -Wall -DSIM_NET -I test/sim -o "$OUT/live" test/live.cpp || exit 1
declare -A RUNS
start() { local n=$1; shift; "$@" > "$OUT/$n.log" 2>&1 & RUNS[$n]=$!; }
start firmware "$OUT/firmware_test"
start server node test/server_test.js
start learning node test/learn_test.js
start races test/race.sh "$OUT"
start browser node test/e2e.js "$OUT/live" "$OUT/shots"
start phone-page node test/phone_page.js "$OUT/live" "$OUT/shots"
start urdu node test/urdu_test.js "$OUT/shots"
[ -n "$ANDROID_HOME" ] && start phone-app test/phone.sh "$OUT/phone"
BAD=0
for n in "${!RUNS[@]}"; do
  if wait "${RUNS[$n]}"; then echo "ok      $n: $(grep -E 'checks passed|^races' "$OUT/$n.log" | tail -1)"; else BAD=1; echo "FAILED  $n"; tail -60 "$OUT/$n.log" | sed 's/^/        /'; fi
done
exit $BAD
