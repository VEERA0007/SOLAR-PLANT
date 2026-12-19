# Going live for all employees

This is the one-time setup that turns the demo app into the company app:

- the **laptop** keeps the data (people, attendance, leaves, tour bills, leads, quotations, photos),
- **Firebase** sends the SMS code and proves whose mobile number it is,
- the **office location** is set once on the laptop and every phone uses it.

Total: about 45 minutes. Do the steps in order.

> **The easy way for the laptop (step 2):** copy the `server` folder to the laptop and double-click
> `Setup-Solar-Server.bat`. It installs Node.js if needed, makes the settings file, lets phones on the
> Wi-Fi reach the server, stops the laptop sleeping, starts the server with Windows and opens the admin
> page. For staff outside the office Wi-Fi, then double-click `Setup-Internet-Address.bat` (Tailscale Funnel).
>
> **The easy way for the app (step 3):** instead of the GitHub Variables below you can type the same
> values into `live-settings.env` in the repository root. None of them are passwords. Variables with the
> same name, if any, win over the file.

## 1. Firebase (sign-in)

1. Open https://console.firebase.google.com and **Add project** (or open the project you already use).
2. **Build > Authentication > Get started > Sign-in method > Phone > Enable > Save.**
3. **Authentication > Settings > SMS region policy**: allow **India (+91)**.
4. **Authentication > Sign-in method > Phone > Phone numbers for testing.** Add the two test accounts so
   they sign in with a fixed code and no SMS is sent:

   | Mobile | Code | Role |
   |---|---|---|
   | +91 9052840543 | 121026 | Customer |
   | +91 9533334645 | 012027 | Employee (manager) |

   Everybody else receives a real SMS. **Delete the test entry for 9533334645 once real SMS works**,
   because anyone who knows a fixed code can sign in as that person.
5. **Project settings (gear icon) > General > Your apps > Add app > Android.**
   - Android package name: `com.gensolar.solar_plant`
   - Add these two fingerprints (they are the fixed signing key kept in this repository, so they never change):
     - SHA-1: `0D:69:89:09:90:95:C7:4A:27:65:45:26:42:9C:D2:E0:D3:0B:34:5C`
     - SHA-256: `41:62:EA:E7:96:D8:F7:13:1B:CB:96:EA:55:68:58:6E:58:AB:A8:22:EC:F8:F0:C5:7D:2E:63:97:0C:E5:5C:3A`
   - You do **not** need to download or add `google-services.json`.
6. Write down four values (Project settings > General):
   - **Project ID**
   - **Project number** (this is the "sender id")
   - **App ID** of the Android app (looks like `1:123456789:android:abcdef...`)
   - **Web API key**

> Real SMS messages may be limited or charged by Firebase depending on your plan and country.
> Check Firebase pricing for "Phone Authentication". The test numbers above never send an SMS.

## 2. The laptop (data and admin page)

1. Install **Node.js LTS** from https://nodejs.org.
2. Copy the `server` folder from this repository onto the laptop (for example `D:\SolarPlant\server`).
3. In that folder copy `.env.example` to `.env` and fill in:
   - `FIREBASE_PROJECT_ID` = the Project ID from step 1.6
   - `SOLAR_DATA_DIR` = a folder on the laptop's storage, e.g. `D:\SolarPlantData`
   - `SOLAR_BACKUP_DIR` = a folder on a **second drive**, e.g. `E:\SolarPlantBackup`
4. Double-click `server\scripts\start-solar-server.bat`. Leave the window open.
5. Open `http://localhost:8000/admin` on the laptop and choose the **admin e-mail and password** (the single admin
   login; staff and customers never see it). In the app, the admin signs in by tapping the logo on the login page
   5 times and typing the same e-mail and password.
6. In the admin page:
   - **Office location**: paste the coordinates of the office door (Google Maps: right-click the door, click the numbers)
     and set the radius (50 m by default). Until you do this, the built-in default
     (Hyderabad Regional Office, 17.4126, 78.4398) is used.
   - **People**: add every employee and customer by mobile number, set designation, tick **Manager** for approvers.
     Salary and designation are set here too; only the admin can see or change them.
     (Or **Backup and import** > import the old TypeScript app's `local-solar-directory.json`.)
   - **Salary**: pick a month to see each employee's pay (leave without pay and half days deducted, bonus or
     deduction added), and download it as an Excel sheet.
   - **Hierarchy**: put the real names against each designation.
7. Make the laptop reachable (see `server/README.md`, "Reaching the laptop from outside the office"):
   - same Wi-Fi only: `http://<laptop address>:8000`
   - everywhere: a secure `https://` address with Tailscale Funnel or Cloudflare Tunnel.
8. Windows: **Settings > System > Power > Sleep = Never** (when plugged in). To start the server when the
   laptop starts, press `Win+R`, type `shell:startup`, and put a shortcut to `start-solar-server.bat` there.

## 3. GitHub (build the app)

In the repository: **Settings > Secrets and variables > Actions > Variables > New repository variable**:

| Name | Value |
|---|---|
| `SERVER_URL` | the address from step 2.7, e.g. `https://solar.example.ts.net` |
| `FIREBASE_PROJECT_ID` | Project ID |
| `FIREBASE_SENDER_ID` | Project number |
| `FIREBASE_APP_ID` | the Android App ID |
| `FIREBASE_API_KEY` | Web API key |
| `ALLOW_CLEARTEXT` | `true` **only** if `SERVER_URL` starts with `http://` (same-Wi-Fi testing) |

Then merge to `main` (or **Actions > build > Run workflow**). The APK is attached to the new release, and
to the workflow run. Install it on each employee's phone.

If these variables are left empty the app is the **demo build** (the two fixed test accounts, data on the phone only).

## 4. First check (10 minutes)

1. Phone: open the app, choose **Employee**, enter your number, **Send code**, type the code. You should land on the employee home.
2. Admin page > People: add a second test employee. Sign in with that number on another phone.
3. On the second phone: Attendance > check in. On the laptop admin page > Attendance, the check-in appears (with distance and photo).
4. Second phone: Leaves > request a leave. On your phone (manager): Approvals > Leaves > Approve. Open Leaves on the second phone: it shows **Approved**.
5. Move the office position in the admin page. Reopen the app (or tap **Sync now** in Settings): Attendance shows the new office.
6. Turn the phone's internet off, mark attendance, turn it on: the entry reaches the laptop within a couple of minutes (or tap **Sync now** in Settings).

## 5. Looking after it

- The laptop must be **on, awake and online**. Phones keep working offline and send later.
- Backups: every save is copied to `SOLAR_BACKUP_DIR`; a dated snapshot is made daily (last 14 kept).
  Copy the backup folder to a pen drive or cloud drive weekly.
- Updating the server: copy the new `server` folder over the old one (keep `.env`), restart. Data is not touched.
- A person leaves: admin page > People > Edit > untick **Active**. They are signed out at the next sync, and their records stay.

## Not included in this version

- **Inverter credentials stay on each phone** (as before). A shared fleet of plants for all employees, and the
  server polling the inverter portals, are not built yet.
- **Face recognition** is not done: field check-in saves a live front-camera photo and the location, and a manager
  can look at it.
- Customers' app data (inverter link, appliances) stays on their phone. The laptop only decides who may sign in.
- iPhone and web builds are not part of the live setup (Android phones).
