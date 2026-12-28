# Your own server (free, once, about 10 minutes)

The box sends its readings, encrypted, to a script in **your own** Google account. The script keeps them in a Google Sheet, its
database. From anywhere, your phone reads them there and leaves your changes for the box.

Nobody else has your readings, there is no subscription, and nothing has to be left switched on at home except the box.
It is easiest on a computer that is in the same Wi-Fi as the box.

## Set it up

1. **Copy the script.** Open `http://inverter.local`, then **More, Connect to the server, Copy the script**.
   (Or open [EcoInverter.gs](EcoInverter.gs) and copy all of it.)
2. Open [script.google.com](https://script.google.com), sign in, **New project**. Delete what is written there, paste, and save.
   Give it a name, for example "EcoSafar Inverter".
3. **Deploy, New deployment**, the gear, **Web app**:
   - Execute as: **Me**
   - Who has access: **Anyone**

   Then **Deploy**.
4. **Authorize access**, choose your account. Google warns, as it does for every private script. This one is yours:
   **Advanced**, **Go to EcoSafar Inverter (unsafe)**, **Allow**.
5. Copy the **web app link**. It ends in `/exec`.
6. **Straight away**, back in the app: paste the link, choose a password of at least 8 characters, **Connect**, and type the box's PIN.
   (Straight away, because the first one to open the link sets the password.)

After about half a minute it says "Connected to your server". From now on the phone app changes over by itself between home and away.
On any other device open the link in a browser and sign in with the password.

## What the permissions are for

| Google asks for | because the script |
|---|---|
| Google Sheets | writes your readings into the sheet "EcoSafar Inverter" in your Drive |
| sending e-mail as you | sends alerts, only to yourself, only if you switch them on |
| running when you are not there | notices that the box has gone silent |
| your e-mail address | knows where alerts go |

## What it keeps

The sheet has a line every five minutes ("Readings" with the month), one a day ("Days"), and "Events": load shedding, warnings, every use of
the battery, times without power or internet, and who changed which setting. You can make your own charts from it. Don't rename its tabs or columns.

Passwords and keys are kept only as fingerprints. The PIN and your Wi-Fi password never reach the server. A change that the
box has not fetched within 2½ minutes is dropped, so nothing old is ever carried out later.

## Later

- **E-mail alerts:** sign in, **More, E-mail alerts**. At most 20 a day.
- **Another inverter:** connect its box with the same link and password. All boxes appear in one app.
- **A newer script:** in the newest app **More**, the server, **Copy the server's script** (or copy [EcoInverter.gs](EcoInverter.gs) again).
  Paste it over the old one at script.google.com and save. Then **Deploy, Manage deployments**, the pencil, Version: **New version**,
  **Deploy**. The link, the password and all readings stay. (With "New deployment" you would get another link.)
- **New password:** **More, Server password**. All other phones have to sign in again.
- **Forgot the password:** in the script open **Project Settings, Script Properties, Edit**, delete the line `PW`, save. Then open the
  link at once and create a new one.
- **Stop:** in the app at home **More**, the server, **Disconnect from the server**. To delete everything, also delete the script and the sheet.

## If it does not work

| The box says | Do this |
|---|---|
| The link does not lead to the server | "Who has access" must be **Anyone**, not "Anyone with a Google account". Change it under Manage deployments |
| The box has no internet at the moment | the home internet is down. The box keeps its readings, for months if need be, and sends them later |
| The code was already used | connect again from the app |
| Google reports a problem | open the script, **Executions**: the last red line says why. Often the permission in step 4 is missing |
