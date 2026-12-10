# EcoSafar Fleet: Google Drive setup (one time, about 10 minutes)

The app sends each car's data to a small Google Apps Script that runs in **your** Google
account. The script stores it in your Drive:

- `EcoSafar Fleet/<vehicle>/gps_2026-12-10.csv`: every GPS point of the day (text file)
- `EcoSafar Fleet/<vehicle>/battery_2026-12-10.csv`: battery readings of the day
- `EcoSafar Fleet/EcoSafar Fleet Data` (Google Sheet) with these tabs:
  - **Vehicles**: one row per customer car with last seen, SOC, range, km today, odometer, average
    Wh/km, battery health, alarms and a map link. Low SOC, poor health and alarms are coloured.
  - **Trips**, **Charging**, **Daily** and **Events** (car on/off, alerts, BMS changes).

## Steps (use a laptop, signed in to the EcoSafar Google account)

1. Open **script.google.com** and click **New project**. Rename it to `EcoSafar Fleet`.
2. Delete the sample code. Paste everything from `EcoSafarFleet.gs`.
3. On the line `const API_KEY = '...'`, put your own secret (20+ random letters and digits).
   Write it down: you will type it in each customer's app.
4. Click the gear icon (**Project Settings**) and set the **Time zone** to *(GMT+05:00) Pakistan Time*.
5. Click **Deploy › New deployment**. Under **Select type** choose **Web app**.
   - Execute as: **Me**
   - Who has access: **Anyone**
   Click **Deploy**, then **Authorize access**, pick your account, then
   **Advanced › Go to EcoSafar Fleet (unsafe) › Allow**. (Google shows this warning for every
   private script; this one is yours.)
6. Copy the **Web app URL** (it ends in `/exec`).
7. In the app on the customer's phone: **More › Admin › Cloud upload**, paste the URL and the
   secret key, then tap **Test connection**. The `EcoSafar Fleet` folder and sheet appear in
   your Drive.

## Updating the script later

**Deploy › Manage deployments › edit (pencil) › Version: New version › Deploy.**
The URL stays the same, so phones don't need any change.

## Notes

- Phones keep everything offline and upload when they get internet (every few minutes, compressed).
- Free Google accounts handle a few dozen cars comfortably. For a large fleet we'll move the data
  to a proper server for the admin app.
- Keep the secret key private. Anyone with the URL and the key can add data to your sheet.
