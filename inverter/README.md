# EcoSafar Inverter

An ESP32 on the RS232 port of a solar inverter, with an app and a server of your own. Made for the
**Ziewnic Diamond PV8500 (6.5 kW)** and for inverters of the same type (Ziewnic, Inverex and other copies of the
Axpert, InfiniSolar V and SMG families).

- **Live:** solar, battery, grid and home, every few seconds.
- **Every numbered setting** the inverter offers over its port, by its number: 01 SBU / SUB / USB, 16 CSO / OSO / SNU,
  12, 13, 26, 27, 29, equalizing 30 to 36 and the rest. After each change the setting is read back. The app says
  "Done" only when the inverter shows the new value.
- **Battery:** how much is left and until when it lasts tonight, units given and taken each day, its true size next to the
  one on its label, and reminders for flooded batteries: water, equalizing, too many deep nights.
- **Sun:** how many units today and tomorrow will bring and in which hours, learned from your own panels and the weather
  service. Which way the panels face and what turning them would bring, dirt, shade, clouds.
- **Can I run it now?** Iron, water pump, AC: from the sun, the battery or the grid, or better at another hour.
- **Load shedding:** a diary, the usual hours, the next one. **Report of the month** with units and rupees, and an alert before the
  grid units pass your limit.
- **Its own memory:** a reading every minute and everything that happened, kept in the ESP32 itself without a memory card. Without
  internet or light nothing is lost: later it goes to your server with the right time, and with the likely reason for the gap.
- **Timers** (for example battery during peak hours), a **saved copy** of all settings, **history** and savings,
  **alerts** for load shedding, low battery and faults.
- **In Urdu or English**, with a **widget** for the phone's home screen.
- **At home** without internet, **from anywhere** through your own free Google server. No subscription.

> **It runs on a real PV8500** since December 2026, with an ESP32-S3 and a 20 kΩ resistor. The box knows the three languages
> these inverters use (PI30, PI18, Modbus) and tries them all; while it searches it only asks questions and changes nothing.
> What is new in version 3 has been tested on a computer with pretend inverters and homes, see [Tests](#tests).

## What you need

| | |
|---|---|
| ESP32 board | the plain ESP32 (ESP32-WROOM-32, "DevKit", 30 or 38 pins), or the ESP32-S3 (usually two USB ports, marked UART and OTG) |
| Cut LAN cable | one end with its plug, under 2 m |
| **One resistor, 47 kΩ** | yellow, violet, orange. 20 kΩ to 68 kΩ also works. A few rupees, or from any old circuit board |
| USB phone charger, 5 V | powers the ESP32 |

No MAX3232 board and nothing else. (If you have one, it also works: the box notices it.)

**Why the resistor can't be left out:** the inverter's sending wire rests at -5 to -12 V. An ESP32 pin takes 0 to 3.3 V.
The resistor keeps the current so small that the pin is safe. Everything else the MAX3232 did, the ESP32 does itself.

**Downloads**

| | |
|---|---|
| [EcoSafar-Inverter.apk](https://github.com/syedahmedp01-debug/ecosafar-drive/releases/download/inverter-latest/EcoSafar-Inverter.apk) | the phone app, Android 7 and newer |
| [EcoInverter-full.bin](https://github.com/syedahmedp01-debug/ecosafar-drive/releases/download/inverter-latest/EcoInverter-full.bin) | the program for a new plain ESP32, only needed with a computer |
| [EcoInverter-S3-full.bin](https://github.com/syedahmedp01-debug/ecosafar-drive/releases/download/inverter-latest/EcoInverter-S3-full.bin) | the same for an ESP32-S3 |
| [EcoInverter-update.bin](https://github.com/syedahmedp01-debug/ecosafar-drive/releases/download/inverter-latest/EcoInverter-update.bin) | an update for a box that already works, without the app ([for the S3](https://github.com/syedahmedp01-debug/ecosafar-drive/releases/download/inverter-latest/EcoInverter-S3-update.bin)) |

## 1. Program the ESP32

**With the phone (easiest).** The Android app carries the program for both boards and chooses the right one:

1. No wire on the ESP32 except USB. Connect it to the phone: USB-C to USB-C, or an OTG adapter and a data cable.
   Two USB ports on the board? Take the one marked **UART** or **COM**.
2. Open the app: **Program a new ESP32 with this phone**, then **Program it**, and tap OK when Android asks.
3. If it asks for help: hold **BOOT**, press **RESET** (RST, EN) once, let go of BOOT.
4. After "The ESP32 is ready" unplug it.

The phone sees no ESP32? Try the board's other port and another cable. Oppo, Realme, Vivo and OnePlus phones have a switch
"OTG connection" in their settings.

**With a computer**, with no wire on the ESP32 except USB:

1. Download `EcoInverter-full.bin`, for an ESP32-S3 `EcoInverter-S3-full.bin`.
2. Open [espressif.github.io/esptool-js](https://espressif.github.io/esptool-js/) in Chrome or Edge.
3. Baudrate **460800**, then **Connect**, and choose the ESP32 (CP210x, CH340 or "USB Serial").
   If it stays at "Connecting...", hold the **BOOT** button on the ESP32 until it goes on.
4. It shows the chip, for example "Connected to device: ESP32-D0WD-V3". D0WD, U4WDH and PICO are all the plain ESP32: go on.
   An **ESP32-S3** needs the file with S3 in its name. Only if it says ESP32-**S2, C3, C6** or H2, use the Arduino way below.
5. Flash Address: replace `0x1000` by **`0x0`**. File: the one from step 1. Then **Program**.
6. After "Leaving..." unplug it.

*Arduino IDE:* install the boards "esp32 by Espressif Systems", open `EcoInverter/EcoInverter.ino`, choose your board and
the partition scheme "Minimal SPIFFS (1.9MB APP with OTA/190KB SPIFFS)", then Upload. No extra libraries.
On an S2 the two wires go to GPIO 16 and 17, on a C3 or C6 to GPIO 4 and 5. Those boards can't measure the wires as described
in step 3, so check them with a multimeter first.

## 2. Put it into your Wi-Fi

Plug the ESP32 into the phone charger, still without wires.

**With the Android app** (`EcoSafar-Inverter.apk`): open it, **Set up a new box**, choose your home Wi-Fi (2.4 GHz), type its
password and choose a **PIN**. The PIN is asked before every change. The app then finds the box by itself.

**Without the app:** on the phone join the Wi-Fi `EcoSafar-Inverter`, password `solar12345`, and open `http://192.168.4.1`.
Afterwards the same page is at `http://inverter.local` in your home Wi-Fi. In Chrome choose "Add to Home screen".

The app now says "Looking for the inverter" and "nothing felt" for both pins. That is right.

## 3. Connect the wires

![Wiring](wiring.svg)

> **ESP32-S3:** use **GPIO 1** instead of 32 and **GPIO 3** instead of 33, everywhere below, also on boards with a camera. [Its own picture](wiring-s3.svg), with a 20 kΩ resistor.

| RJ45 contact | Colour (T-568B) | Goes to |
|---|---|---|
| **8** ground | brown | ESP32 **GND** |
| **1** the inverter sends | white-orange | **resistor**, then ESP32 **GPIO 32** (D32) |
| **2** the inverter listens | orange | ESP32 **GPIO 33** (D33) |
| 3, 4, 5, 6, 7 | the rest | nothing. Tape each one by itself, some can carry 12 V |

Count the contacts: gold side facing you, cable down, 1 is on the left. A cable that came with the inverter often has other colours.

- Only the port marked **RS232** or **COM**. Not BMS, not parallel. Never into a router, switch or laptop.
- Do not open the inverter. Its inside stays dangerous after it is switched off.
- While the ESP32 is wired to the inverter, power it only from the phone charger, not from a computer.

**Do it in this order:**

1. **If you have a multimeter, first of all, without the ESP32:** put the plug into the RS232 port of the running inverter. Meter on
   DC volts, black probe on wire 8, red probe on wire 1, then on wire 2.
   - Wire 1 has **-5 to -12 V** and wire 2 about 0 V: right.
   - Wire 2 has the negative voltage: the two are the other way round, and the resistor goes into wire 2.
   - Both have about 0 V: go on, a few inverters rest at 0 V.
   - One of them has more than 1 V, positive: stop. This port is wired differently.
2. With the inverter running, connect wire **8** to GND and wire **1**, through the resistor, to GPIO 32. The ESP32 measures the
   wire. The app must say **"wire felt"** for pin 32.
3. Only then connect wire **2** to GPIO 33. Within a minute the app shows your inverter.

| Pin 32 says after step 2 | Meaning |
|---|---|
| wire felt | right, go on |
| no voltage on it | Is the inverter on? If it is, your port has 1 and 2 the other way round. Take wire 1 off, put the resistor into wire **2** and connect that one to GPIO 32. When the app says "wire felt", wire **1** goes to GPIO 33 without a resistor. If wire 2 has no voltage either, put the resistor back into wire **1** and go on with step 3: a few inverters rest at 0 V |
| nothing felt | no contact, or the inverter is off. Check the resistor, the plug and GND. Still nothing: stop, the port is wired differently |
| positive voltage | this wire carries a supply voltage. Take it off at once |

If you happen to have a 1 kΩ resistor (brown, black, red), put it into the wire on GPIO 33. It isn't needed, but it protects that
pin too if two wires are ever mixed up.

## 4. From anywhere: your own server

Free, in your own Google account, once, about 10 minutes: [cloud/SETUP.md](cloud/SETUP.md).

## 5. Tell it about your home

**More, For your home:** the town, the size of the panels in kW, the size of the battery in Ah, the price of a unit, the limit of units
and the day on which the meter is read. The app works without them; with them it knows more. What it can find out, it finds out by
itself: which way the panels face, how much they give on a clear day, how large the battery really is.

- **Sun:** with the size of your panels the forecast starts on the first day. Which way they face shows after about a week of sunny days,
  dirt after about ten.
- **Battery:** its true size shows when it has once given more than half of its charge, for example on an evening without grid. Every deep
  use makes it surer.
- The forecast comes from Open-Meteo or MET Norway, both free. They are asked for the town's place on the map and get nothing else.

**How long it remembers:** about 9 months with a reading every minute on a board with 16 MB of flash, 3 months with 8 MB, and 12 days
with a reading every five minutes with 4 MB. Then the oldest goes. What has reached your server stays in your Google Sheet.

## The settings

The inverter decides which of these it has. The app shows only those, with the values the inverter accepts.

| Group | Programs |
|---|---|
| Power | **01** output priority (USB, SUB, SBU), **16** charger priority (CSO, SNU, OSO), 04 power saving, 38 selling to the grid, solar priority, hours in which the grid may charge or run the home |
| Charging | **02** total current, **05** battery type, **11** grid charging current, **26** bulk voltage, **27** float voltage, 32 time at bulk voltage, 41 discharge current |
| Battery limits | **12** back to grid, **13** back to battery, **29** switch off, in volts or percent |
| Equalizing | **30** on/off, 31 voltage, 33 time, 34 give up after, 35 repeat every, **36** now |
| Second output | on/off, 60 off at, 61 time on battery, 62 hours |
| Input and output | 03 grid range (APL, UPS), 06 and 07 restart, 09 frequency, 10 voltage, 23 bypass on overload, 28 parallel mode |
| Screen, sound, lights | 18 beeper, 19, 20, 22, 51 to 55 |
| Records | 25 fault log, 37 energy counters to 0, 93 and 94 log, factory settings |

The numbers are those of the usual Axpert manuals; a few models number the lights and the log differently. Only two things
are left to the inverter's own screen: the colours of its light ring, and the clock, which the box sets by itself.

Settings that can harm a battery (05, 26, 27, 29, 30, 31 ...) ask once more before they are sent. Values that don't fit together,
like a float voltage above the bulk voltage, are not sent at all. The first time the box reads your inverter it keeps a copy of all
settings as it found them. **Settings, Saved copy, Put them back** returns to them.

## If it does not work

| The app says | Do this |
|---|---|
| No box in this Wi-Fi | Is the phone in the same Wi-Fi as the box? Some routers have a guest Wi-Fi that hides devices from each other. The box needs 2.4 GHz |
| No wire is felt | Is the inverter on? Then plug, resistor, GND |
| A wire is felt, but no voltage on it | the inverter is off, or the resistor is in the wrong wire, see step 3 |
| Both wires are felt, but the inverter does not answer | Is the inverter on? Is the plug in RS232/COM and not in BMS? |
| Something answers, but not in a language this box knows | **More, Copy the report**, and send it: it shows exactly what the inverter says |
| Wrong PIN, forgotten PIN, new router | hold BOOT on the ESP32 for 5 seconds: Wi-Fi and PIN are erased, history and server stay |

## Update from an older version

Wi-Fi, PIN, timers and the units of every day stay. Only the curve of the last two days starts anew: older versions kept it
until the next power cut.

1. **The phone app:** install the new `EcoSafar-Inverter.apk` over the old one and open it once.
2. **The box:** at home, in the app, **More**, then "Version ... is ready". It takes about a minute, and the inverter runs on. In a browser choose
   `EcoInverter-update.bin` there, for an ESP32-S3 `EcoInverter-S3-update.bin`. Leave the box switched on for three minutes after that: if the
   new version crashes or gets stuck in this time, the box goes back to the old one by itself.
3. **The server**, if you have one: [paste the newer script](cloud/SETUP.md#later).

The order does not matter. Until all three are new, the app says what is still missing for the new pages.

## Safety of the network

At home the connection is not encrypted: anyone in your Wi-Fi can see the readings, and changes need the PIN (five wrong
tries lock it for a minute). **Never open a router port to the box.** Through the server everything is encrypted, and the
Wi-Fi password and the PIN never leave the box.

## For developers

| | |
|---|---|
| `EcoInverter/` | the ESP32's program. `wires.h` the direct connection, `pi30.h` `pi18.h` `smg.h` the three languages, `engine.h` readings, energy, events, timers, `flashlog.h` the memory of months, `battery.h` counts what goes in and out of the battery, `cloud.h` the server link, `trial.h` the way back from a bad update |
| `app/` | the app: one page without a framework. `build.py` puts it into the box, the server and the phone app. It is written in English; `22-urdu.js` is the table for Urdu |
| `cloud/EcoInverter.gs` | the server, a Google Apps Script. Its database is a Google Sheet |
| `android/` | the phone app around the page: finding the box, home or away, notifications, the widget, updates |
| `test/` | see below |

After a change in `app/` or `cloud/`: `python3 build.py`. The firmware: `pio run -d .`, then `python3 pack.py`, which writes `out/`.

### Tests

`test/run.sh` runs everything that needs no hardware:

- the protocol code against documented replies, and the whole firmware against seven pretend inverters: every setting with every
  kind of value, refused and ignored changes, lost cables, power cuts, wrong wires,
- the server script with stand-ins for Google's services that are as strict about limits as the real ones,
- the app in a browser against the real firmware and server: at home, from far away, load shedding, faults, sign-in,
- what the app learns about sun, panels and battery, against pretend homes of which the truth is known,
- every page, form and message in Urdu: no text without its translation, every line in the right order,
- the phone app's own code against both, on Android 7 and 15,
- the firmware's three tasks under a race detector.

`test/emulated/run.py` runs the firmware's engine as a real ESP32 program on Espressif's emulator, also through a bad update,
`test/emulator.js` the finished phone app on an Android emulator. GitHub does all of it after every push that touches this folder.

**What no test here can show:** the electrical side, Wi-Fi reception, and how other inverters answer.

`GET /api/spare` in the home Wi-Fi tells another device, for example a water heater, how much power is to spare at the moment.
