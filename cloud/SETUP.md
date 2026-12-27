# EcoSafar cloud: one-time setup (about 15 minutes, on a laptop)

How it works:

```
Customer's phone (EcoSafar Drive)            Your Google account                     Your phone (EcoSafar Admin)
BMS + GPS recorded all the time   --internet-->  EcoSafar Fleet script  --internet-->  every car, map, trips, alerts
(kept offline, sent when online)                 + Google Drive files & Sheet
```

Everything is stored in **your own Google Drive**. Nobody else (not even the app maker) can read it.

## 1. Put the script in your Google account

1. On a laptop, sign in to the EcoSafar Google account and open **script.google.com** › **New project**.
   Rename the project to `EcoSafar Fleet`.
2. Delete the sample code. Paste **everything** from the private `EcoSafarFleet.gs` file you received
   (it already contains your secret upload key; the copy in this repository has a placeholder instead).
   The server remembers the upload key the first time it runs with your real key. After that, pasting a
   newer script with the placeholder line left in keeps working. To check, open the web-app link with
   `?json=1` at the end: it says `"uploadKey":"set"`, or `"MISSING"` if the key still has to be filled in.
   From version 10 a phone that is already registered goes on sending even when this line is wrong or missing,
   and brings the key back. Only new phones need the key to register. To shut a phone out, **Block** it.
3. Click the gear icon (**Project Settings**) and set **Time zone** to *(GMT+05:00) Pakistan Time*.
4. Click **Deploy › New deployment**, choose type **Web app**, then:
   - Execute as: **Me**
   - Who has access: **Anyone**

   Click **Deploy** › **Authorize access** › choose your account › **Advanced** ›
   **Go to EcoSafar Fleet (unsafe)** › **tick every box** › **Continue** (or **Allow**). (Google shows this for every
   private script; this one is yours.) A box left empty is a permission the server does not have.
5. Copy the **Web app URL** (it ends in `/exec`).

## 2. Build the link into both apps (GitHub secrets)

github.com/syedahmedp01-debug/ecosafar-drive › **Settings › Secrets and variables › Actions › New repository secret**:

| Name | Value |
|---|---|
| `ECOSAFAR_CLOUD_URL` | the Web app URL from step 1.5 |
| `ECOSAFAR_CLOUD_KEY` | the upload key from your private secrets file |
| `ECOSAFAR_KEYSTORE_PASSWORD` | from your private secrets file |
| `ECOSAFAR_KEYSTORE_B64` | from your private secrets file |

Then start a new build: **Actions › Build, test on emulators, publish › Run workflow**.
When it is green, both apps on the release page have the link built in.

## 3. Use it

- **EcoSafar Admin** (your phone): open it, create the owner password (once, it cannot be changed).
- **New customer:** EcoSafar Admin › **Customers › Add customer**. The server makes a key like `K7M4-Q2XP`.
  Tap **WhatsApp** to send the customer the car number, the key and the app link.
- **EcoSafar Drive** (customer phone): **Start setup** › enter the car number and the key › **Register**.
  The customer's details fill in from your server. Then the customer taps **I agree to share**.
- **Customer can't register?** They tap **No key? Ask EcoSafar to activate this phone**. The phone shows a
  4-digit code and appears in EcoSafar Admin › Customers › *Waiting for you to activate*. Tap **Activate**,
  choose the car, and the customer's phone continues by itself.
- Only registered phones can send data. **Block** a phone on the customer's page; **Make a new key** if a key
  was shared with the wrong person (phones already registered keep working).
- **Settings › For all cars:** petrol and electricity prices, and the *EcoSafar box* switch
  (Off / Optional / Required) for when the ESP32 box is fitted later. Every car follows these at its next upload.

## Ask AI and notifications (server version 8, daily limit from 9)

- **Ask AI** (admin app 3.0): your own question about one car or all cars, in English, Urdu or Roman Urdu. It uses the
  same Google AI Studio key as the AI insights. Car numbers go out as "Car A", "Car B", and names and phone numbers
  that are in your question are taken out before it is sent; the answer gets the car numbers back on your server.
  A name is recognised only as it is written in Customers, so not in Urdu script: leave names out of a question.
- **Voice** (admin app 3.0): the microphone next to the question, in English or Urdu. The phone's own speech service
  writes the words; nothing is sent to the AI until you tap send.
- **Daily limit:** 20 questions a day for all cars together (`ASK_PER_DAY` in the script). Server version 9 counts
  them; with version 8 the admin app counts them on the phone.
- **Notifications** (admin app 3.0): Settings > Notifications. Your phone looks at the cars about every 15 minutes
  while the app is closed. This needs nothing on the server.

## When the AI says that Google has not allowed the internet

Asking the AI needs one Google permission that nothing else uses: *Connect to an external service*. Google asks for it
in your script, not in the apps, and lets you leave its box empty. Then the cars, the map and the reports work and only the
AI is refused. Deploying again does not always ask for it. Give it once, with the **Google account the script belongs to**
(with another account it changes nothing):

- **EcoSafar Admin 3.0.1 or the web dashboard, with server version 10.1:** tap **Allow on Google** where the message is. It
  opens Google's own page and names the account to choose. Tick every box, come back, and the AI goes on by itself.
- **In the script editor (version 10.1):** choose **allowInternet** in the list next to *Run* and press **Run**. Tick every
  box Google shows. The log below the code then says `DONE`, or which account to use instead.

`?json=1` at the end of the web-app link says `"internet":"allowed"` or `"NOT ALLOWED"`.

## AI insights and corrections (server version 7)

- **AI insights:** EcoSafar Admin › **Settings › AI insights**, paste a key from Google AI Studio
  (aistudio.google.com/apikey, the free tier is enough). It is stored only in this
  script's properties. The AI is the one part that needs Google's permission for the internet: see the section above
  if it is missing. On the free tier Google may use what is sent to
  improve its products and people may read it, so no names, phone numbers, car numbers, places or trip times are sent.
- **Correct a value:** a car's page › **Battery health › Correct a value**. The measured value, your reason and the
  history stay in the *Calibration* tab, and the customer gets a message with both values.
- **Delete:** Customers › the car › **Delete**. Deleted cars and phones are listed in the *Deleted* tab.

## Web dashboard (laptop or any browser)

Open the **Web app URL** itself in a browser. It asks for the owner password (the same as EcoSafar Admin).

- **Overview, Live map, Cars, Insights**: what every car does now, hour by hour today, savings, carbon, habits.
- **One car**: live figures, routes coloured by speed with playback, trips, braking loss, whether the capacity
  and the 100 % are true, every cell at every battery level, daily battery use, health, charging curves, places.
- **Control, Customers, Alerts, Settings**: switches and BMS settings, phones, keys, corrections, prices, AI key.

Any section can be folded (arrow) or hidden (**Sections**, top right); the browser remembers it. Ctrl+K finds a
car, customer or page. The page updates by itself. Sections that need a newer script say so.
The map uses OpenStreetMap, which needs no key.

For the AI analysis paste the same Google AI Studio key under **Settings › AI analysis**. It is kept in the script's own
properties on your server and never in the page or the browser.

Add `?json=1` to the link for the plain server check.

## Updating the script later

Paste the new code over the old one, save, then
**Deploy › Manage deployments › edit (pencil) › Version: New version › Deploy.** The link stays the same.
Don't use *New deployment* for an update: it makes a second link, and the phones go on using the first one.

**To check after an update:** open the link with `?json=1` at the end. It shows the version, whether the upload key
is set, and whether Google allows the internet (for the AI). Then look at *Last seen* in EcoSafar Admin: a car that is
on should be a few minutes old at most. If uploads were refused for a while nothing is lost: the phones keep everything
and send it, at the latest 30 minutes after the server accepts them again.

(Version 3 added customers, keys and phone registration: phones on the app before 2.3.0 must update and register.
Version 4 added the web dashboard: the page is built into the script by `tool/build_dashboard.py` from `cloud/dashboard/`.
Version 7 adds figures worked out from the raw logs: measured battery capacity, corrected state of charge, joined
charging sessions, GPS without jumps, charging places, energy, braking and CO2. They are kept in one `derived.json`
per car in Drive. The raw log files are never changed, and `derived.json` can be deleted at any time: it is made again.
It also saves every cell's voltage and resistance at each percent of charge (`cells_<day>.csv`, from the day this version
is deployed) and the percent used and charged each day (`battery_daily.json`: keep this one, it covers all days).
A car registered twice can have its old history copied into the entry in use (`copyCar`, preview first; the old entry stays).
Days already recorded are worked through the first few times a car is opened.
Version 10 takes the cells at every percent from the driver app 3.0 itself, so the percents driven without internet
are not missing, and accepts registered phones by their own token when the upload key line is wrong. Older apps and
older servers go on working as before.
Version 10.1 says what is missing when Google has not allowed the internet, and gives the apps a link to Google's page for it.)

## Notes

- Phones keep everything when offline and send it when they have internet: every 3 minutes while the
  car is used, every 15 minutes when parked. That is roughly 50–100 MB of mobile data a month per car
  (a small part of a normal mobile package; Wi-Fi is used when available).
- A free Google account is fine for a few dozen cars. A bigger fleet can move to a dedicated server later.
- Keep the upload key and the owner password private.
