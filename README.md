# EcoSafar Drive (v3)

Customer app for EcoSafar EV conversions (Suzuki Mehran EV, 24S LiFePO4, JK BMS).

**Download the latest APK:**
https://github.com/syedahmedp01-debug/ecosafar-drive/releases/download/latest/EcoSafar-Drive.apk

## What it does
- Connects to the JK BMS over Bluetooth (both old and new JK Bluetooth modules, firmware 10 to 19+).
- Records trips, charges and battery readings in the background, goes on after the phone closed or
  froze the app, and finds charges nobody saw from the BMS's own counter.
- Counts what really goes in and out: true percentage (no false 100 %), true capacity and health next
  to what the BMS says, health expected for the age and use.
- Stores every cell's voltage and resistance at every percent, and shows how each cell changes.
- Joins interrupted charges into one session and marks the times without data in its curves.
- Colours the route by speed, removes GPS jumps, and splits each trip's energy into tyres, air,
  brakes, standing and the rest.
- Range that learns from the car's own trips and, while driving, from the journey under way. Range by speed and
  "Can I reach" on the map, savings and CO2 against petrol.
- Insights: what the car's own readings show, each with the numbers behind it, worked out on the phone.
- Driving display for the dashboard or mirrored in the windscreen.
- Shares a trip live, a battery passport for a buyer, and the car itself with any browser (iPhone, computer).
- A widget on the home screen, and charging as a live notification with a bar (in the status bar from Android 16).
- Every JK protection setting (editing needs the admin password).
- Keeps everything offline and uploads it to the EcoSafar Google Drive when there is internet
  (`cloud/EcoSafarFleet.gs`, setup in `cloud/SETUP.md`).
- Admin password set once during setup; it locks all settings and cannot be changed later.
- Customer consent screen before any data is shared.

## Website
`site/` is the finished website (public pages in English and Urdu, My EcoSafar, live trips, battery passports, Fleet Control). It
costs nothing: any host for plain files works, and `site/_worker.js` connects it to the server on Cloudflare Pages' free plan
(steps in `cloud/SETUP.md`). It is built from `web/` and `cloud/dashboard/`:

```bash
node tool/build_site.js
```

To look at it on a computer, with a made-up fleet behind it (then open http://127.0.0.1:8080):

```bash
node tool/ci/site_server.js 8080 sample
```

## Build
A push to `main` builds both APKs on GitHub Actions and publishes them as the `latest` release. For a
test build of another branch start the workflow by hand (Actions, Run workflow): it builds the APK,
runs it on emulated phones and keeps the APK and the screenshots as artifacts, without publishing.

`flutter test` replays drives, charges and phone dropouts through the real engine and opens every
screen on narrow and wide phones.

## Layout
- `lib/bms/` JK protocol, frame assembler, Bluetooth connection manager, demo
- `lib/logic/engine*.dart` trips, charging, range, health, alerts, and what survives a restart
- `lib/logic/battery_analysis.dart` capacity, true percentage, sessions, places (same method as the server)
- `lib/logic/track.dart` GPS cleaning, brake and air energy; `insights.dart` findings
- `lib/cloud/uploader.dart` offline queue and upload; `links.dart` live trips and passports on the website
- `lib/ui/drive/` the look: scene, charts, map; `lib/ui/screens/` the tabs; `lib/ui/pages/` the pages behind them
- `tool/android/` background service, boot receiver, notifications, widget (Kotlin) and resources
- `admin/` the owner's app, `cloud/EcoSafarFleet.gs` the server with the web dashboard from `cloud/dashboard/`, `web/` the website's sources
- `tool/make_icons.py` app icon and splash (`python3 tool/make_icons.py logo.png` for the real logo)
