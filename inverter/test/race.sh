#!/bin/bash
# The firmware's three tasks at the same time, hammered from outside, under the race detector.  usage: race.sh <folder for programs> [seconds]
cd "$(dirname "$0")" || exit 1
OUT=$1; SECS=${2:-20}; BOX=$((8600 + $$ % 300)); SRV=$((BOX + 300))
g++ -std=c++17 -g -O1 -fsanitize=thread -DSIM_THREADS -DSIM_NET -I sim -o "$OUT/tasks" tasks.cpp -lpthread || exit 1
node google.js $SRV > /dev/null & G=$!
SIM_PORT=$BOX SIM_SERVER=$SRV "$OUT/tasks" $((SECS + 6)) > "$OUT/race.log" 2>&1 & T=$!
trap 'kill $G 2>/dev/null' EXIT
sleep 3
P() { curl -s -m 8 "$@"; }
post() { P -X POST localhost:$BOX/api/$1 -H 'X-Pin: 2468' "${@:2}" > /dev/null; }
ask() { P -X POST localhost:$SRV/run -d "$1"; }
post setup -d 'ssid=Home&pass=secret12'
TOK=$(ask '{"action":"create","password":"Solar-2026"}' | sed 's/.*token":"\([^"]*\).*/\1/')
CODE=$(ask "{\"action\":\"add\",\"token\":\"$TOK\"}" | sed 's/.*join":"\([^"]*\).*/\1/')
post config --data-urlencode "server=https://script.google.com/macros/s/TEST/exec" --data-urlencode "join=$CODE"
END=$((SECONDS + SECS))
(while [ $SECONDS -lt $END ]; do for u in state settings history events report scan spare "hours?from=1" "events?from=1" "days?from=1&to=1899999999" "history?after=1&until=1899999999"; do P "localhost:$BOX/api/$u" > /dev/null; done; done) & A=$!
(i=0; while [ $SECONDS -lt $END ]; do i=$((i + 1)); post set -d "id=output&value=$((i % 3))"; post timers -d "timers=1+127+$((i % 1000))+output+2"; post copy -d "do=restore"; post config -d "low=$((i % 50))&clock=$((i % 2))&home=price%3D$i"; post copy -d "do=save"; done) & B=$!
(i=0; while [ $SECONDS -lt $END ]; do i=$((i + 1)); ask "{\"action\":\"order\",\"token\":\"$TOK\",\"box\":\"A1B2C3\",\"do\":\"set\",\"id\":\"charger\",\"value\":$((i % 3 + 1))}" > /dev/null; ask "{\"action\":\"state\",\"token\":\"$TOK\",\"box\":\"A1B2C3\"}" > "$OUT/race.last"; sleep .5; done) & C=$!
wait $A $B $C
LINKED=$(P localhost:$BOX/api/state | grep -c '"state":"ok"')
wait $T; CODE=$?
RACES=$(grep -c 'WARNING: ThreadSanitizer' "$OUT/race.log")
echo "races: $RACES, on the server: $LINKED, exit $CODE"
[ "$RACES" = 0 ] && [ "$LINKED" = 1 ] && [ $CODE = 0 ]
