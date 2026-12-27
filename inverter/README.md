# EcoSafar Inverter

An ESP32 on the communication port of a **Ziewnic Diamond PV8500 (6.5 kW)**. It shows solar, battery, grid
and home power and changes four settings, from an app the ESP32 serves itself: `http://inverter.local`.
No cloud, no account, no subscription.

## Read this first

- **The port that looks like an internet (LAN) socket is not internet.** It is an RS232 serial port on an RJ45
  socket. RS232 uses up to +/-12 V and some inverters also put 12 V on the socket. The ESP32 takes 3.3 V.
  **Wired directly, the ESP32 can burn.** A MAX3232 board must sit between them.
- **Never plug this port into a router, switch or laptop.**
- Only use the communication port. Do not open the inverter: its inside stays dangerous after switching off.
- **Not confirmed on a real PV8500.** Shops list RS232 for this model and an RS232 Wi-Fi dongle lists it as supported, but no protocol document for it was found.
  The app expects PI30, common on this type of inverter. The ESP32 first only asks questions; settings
  appear after the inverter answered correctly in PI30.

## Parts

| Part | Note |
|---|---|
| ESP32 DevKit (ESP32-WROOM-32, 38 or 30 pins) | not a WROVER: it needs GPIO 16 and 17 itself |
| MAX3232 board (RS232 to TTL) | must work on 3.3 V |
| LAN cable you can cut | any |
| 5 V USB phone charger and cable | powers the ESP32 |
| Multimeter | to check the pins before connecting |

## Wiring

The RJ45 pins below come from the [esphome-pipsolar](https://github.com/syssi/esphome-pipsolar) project for
PI30 inverters, **so check them on yours first**. Colours are for a T-568B cable.

![Wiring](wiring.svg)

| Inverter RJ45 | Colour | MAX3232 board with DB9 socket | Board without DB9 |
|---|---|---|---|
| pin 1 (inverter sends) | white-orange | DB9 pin 3 | `RIN` |
| pin 2 (inverter listens) | orange | DB9 pin 2 | `TOUT` |
| pin 8 (ground) | brown | DB9 pin 5 | `GND` |
| pins 3, 4, 5, 6, 7 | | **connect nothing, insulate each wire.** Some can carry 12 V | |

| MAX3232 board, ESP32 side | ESP32 |
|---|---|
| `VCC` | `3V3` (not 5V) |
| `GND` | `GND` |
| `TXD` and `RXD` | GPIO 16 and GPIO 17, either way round |

The ESP32 finds out by itself which of the last two the board sends on. It cannot do that for wires 1 and 2:
some boards have DB9 pins 2 and 3 the other way round. If the app says the inverter does not answer, swap those two.

### Check with the multimeter, before the inverter cable touches the board

1. Cable in the inverter, inverter on, other end cut and no wires touching. Meter on DC volts, black lead on pin 8.
2. Pin 1 should show about **-5 to -12 V**: that is the inverter's sending wire.
3. Pin 2 should show about 0 V.
4. If another pin shows the negative voltage, the pinout is different. Stop, note the voltage of every pin and ask.

## Flash the ESP32

**Arduino IDE:** install the "esp32 by Espressif Systems" boards, open `EcoInverter/EcoInverter.ino`, choose
"ESP32 Dev Module", press Upload. No extra libraries.
**PlatformIO:** `pio run -d inverter -t upload`

## First start

1. Power the ESP32 from the USB charger. On the phone join the Wi-Fi `EcoSafar-Inverter`, password `solar12345`.
2. Open `http://192.168.4.1`. Under "Wi-Fi and PIN" enter the home Wi-Fi (2.4 GHz) and choose a PIN.
3. Put the phone back on the home Wi-Fi and open `http://inverter.local`, or the address the page shows.
4. Chrome menu, "Add to Home screen": it then opens like an app.

`http://inverter.local/?demo` shows the app with made-up numbers (PIN 123456) and never talks to the inverter.
Forgot the PIN or changed the router: hold the BOOT button for 5 seconds; Wi-Fi and PIN are erased.

## If it says "No inverter found"

- **"Does not feel the MAX3232 board":** its 3V3, GND or data wires are loose.
- **No answer on all lines:** check that the inverter is on, then the cable, then swap wires 1 and 2 at the MAX3232 board.
- **Letters or numbers on any line:** the inverter speaks another protocol. Send a screenshot; those lines say which.

## What it can change

Output source priority, charger source priority, highest total charging current, highest grid charging current.
The two currents only offer values the inverter lists itself. After each change the setting is read back, and
the app says "Done" only when the inverter shows the new value. Battery type and battery voltages are left out
on purpose: a wrong value there can damage a battery.

The inverter reports no grid watts in PI30, so the app shows grid voltage only.

## Safety of the network

It works on the home Wi-Fi only. The connection is not encrypted: anyone on that Wi-Fi can see the readings, and
changes need the PIN (five wrong tries lock it for a minute). **Do not open a router port to it.**

## Test

`g++ -std=c++11 -Wall -Wextra -o /tmp/pi30_test inverter/test/pi30_test.cpp && /tmp/pi30_test`
checks the protocol code against captured replies of real PI30 inverters.

`g++ -std=c++17 -Wall -I inverter/test/sim -o /tmp/fw_test inverter/test/firmware_test.cpp && /tmp/fw_test`
runs the whole firmware against a pretend inverter: wire order, settings, PIN, switched off, other protocol.
