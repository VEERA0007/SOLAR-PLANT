# Solar Plant laptop server

One small program that runs on the office laptop. The phones talk to it; it keeps the company's
data in plain files on the laptop's own storage (and copies them to a second drive).

- **No database software and no `npm install`.** It uses only what comes with Node.js 20.9 or newer.
- **Firebase does the sign-in** (SMS code to the mobile number). The server checks Firebase's
  signed token itself, so nobody can pretend to be someone else.
- **The laptop's company list decides who may use the app** and whether they are a customer,
  an employee, or a manager who approves leaves and tour bills.
- **The office location is set here, once.** Employees cannot change it.

```
Phone app  --(Firebase SMS code)-->  Firebase
    |
    '--(Firebase token, HTTPS)--->  Laptop server  --->  data folder  --->  backup folder
                                       |
                                       '--> admin page (http://localhost:8000/admin)
```

## Start it

**Easiest (Windows):** double-click `Setup-Solar-Server.bat` in this folder. It does steps 1 to 4 below
for you (and asks for the data folder, backup folder and Firebase Project ID). Then double-click
`Setup-Internet-Address.bat` if staff must reach the laptop outside the office Wi-Fi.

## Updating the server later

Double-click `Update-Solar-Server.bat` (it sits in this folder). It downloads the newest version from GitHub,
replaces only the program files (`src`, `public`, `scripts` and a few files next to them) and restarts the server.
Your data folder, your backups and your `.env` settings are never touched. Do this after new app features are
merged, because the phones then expect the new server. The start-up window prints a line starting with `Veera AI`
when the server is the new one.

## Keeping the server alive by itself (auto-repair)

Double-click `Setup-Auto-Repair.bat` **once** (it asks for administrator permission). It does three things:

1. Stops the laptop going to sleep on power and keeps it running when the lid is closed.
2. Creates a Windows task, "Solar Plant server check", that runs at sign-in and then every 5 minutes.
3. Each run checks the server on this laptop and the public internet address (Tailscale Funnel). If the server
   is stuck or stopped it starts it again. If the Funnel is switched off it switches it on again, and if needed it
   restarts the Tailscale service. When all is well it does nothing and writes nothing.

What it did is written in `repair-log.txt` (this folder). The only thing it cannot fix by itself is Tailscale being
signed out: then it writes that in the log, and you double-click `Setup-Internet-Address.bat` once.
Use steady Wi-Fi or broadband for the laptop, not a phone hotspot, and keep the laptop switched on and online.

Phones that cannot reach the server show one plain message ("The company server is not answering right now...")
and keep their work safe on the phone. The technical reason is kept for the office and is never shown to staff.

By hand:

1. Install **Node.js LTS** (https://nodejs.org).
2. In this folder copy `.env.example` to `.env` and set at least `FIREBASE_PROJECT_ID`
   (Firebase console > Project settings > Project ID). Optional but recommended:
   `SOLAR_DATA_DIR` (where the data lives) and `SOLAR_BACKUP_DIR` (a second drive).
3. Windows: double-click `scripts/start-solar-server.bat`.
   Mac / Linux: `scripts/start-solar-server.sh`. (Or: `node server.mjs`.)
4. Open `http://localhost:8000/admin`. The first time, choose the admin e-mail and password.

The window prints the address for phones on the same Wi-Fi (for example `http://192.168.1.20:8000`).
For phones elsewhere you need an internet address, see **Reaching the laptop from outside**.

## The admin page (only works on the laptop or its own Wi-Fi)

| Tab | What it is for |
|---|---|
| Overview | Counts, the office position in use, data and backup folders, free disk space |
| People | Add / edit / block customers and employees by mobile number. Tick **Manager** for people who approve leaves and bills. Designation and monthly salary are edited only here |
| Office location | The one office position and radius (default 50 m). Paste the coordinates copied from Google Maps |
| Approvals | Leave requests and tour bills waiting (managers can also do this in the app) |
| Attendance | Who checked in on any day, in office or field, distance, and the live photo |
| Salary | Monthly sheet per employee: salary, days without pay, tour bills to reimburse, admin bonus or deduction, net to pay. Download as Excel |
| Lead documents | The list of documents each state needs (change it per state, or one default for all other states), and every lead with the files its employee uploaded (download from here) |
| Inverter plants | The inverter plants the managers share (add once on any manager's phone, every manager gets it). Passwords are never shown here; you can remove a plant |
| Hierarchy | The reporting ladder employees see in their profile |
| Backup and import | Take a snapshot now; make the Excel files now or download them; change the admin e-mail or password; import the old TypeScript app's `local-solar-directory.json` |

Salary is never sent to phones: the app only ever receives a person's own name, designation and records.
Pay rules in the sheet: every calendar day is paid; days of approved *Loss of pay* leave and half of each
approved *Half day* are deducted; casual, sick and earned leave are paid; approved tour bills are listed as
money to reimburse on top. There is no PF, ESI or tax in it.

Only mobile numbers on the People list can sign in. A number that is not listed gets
"This mobile number is not registered".

The admin page refuses requests that arrive through a proxy or tunnel, so using the app over the
internet does **not** expose it. (Setting `ADMIN_ALLOW_REMOTE=1` turns that off; do not.)

## Veera (the assistant in the app)

Veera is the small orange lightning ball on every page of the app. It has two separate helpers: one for
staff and one for customers. The server decides which one a person gets from their sign-in, so a customer
never receives staff answers and the other way round.

- **Built-in answers** need nothing. They work on the phone, even with no network, and cost nothing.
- **Real AI (optional).** Put `ANTHROPIC_API_KEY=...` in `.env` (key from https://console.anthropic.com, pay per use)
  and restart. Open questions then go through this laptop to Claude. The key never leaves this laptop.
  `VEERA_MODEL` picks the model (small and cheap by default; for deeper answers try `claude-sonnet-5-5`) and
  `VEERA_DAILY_LIMIT` caps the answers one person can get a day (120 by default). If the AI cannot be reached the
  app falls back to its built-in answer.
- **Full answers.** With the AI on, Veera answers like a solar engineer: installation steps, sizing, net metering,
  batteries, earthing and protection, faults, warranty and payback, in the language the person writes in. Without
  the AI the app still answers the common ones from its own built-in help, in shorter form.
- **Quotations by chat (staff only).** A salesperson can say "make a quotation for Ravi Kumar, Kukatpally, 5 kW".
  The AI only collects the details (name, place, size and a few choices). The app builds the quotation itself with
  its own rates and shows a card with a **Make PDF / Word** button, so the AI never writes a price. Customers never
  get this.
- **Voice.** The mic button turns speech into text and the speaker button reads answers aloud, in the language
  chosen in Settings. This is done by the phone itself; no audio comes to this laptop.
- Questions about a person's own figures (leave balance, today's attendance, leads and documents) are answered
  on the phone from the phone's own data and are never sent to the AI.
- The AI is told only the app's help text for that person's kind (staff, manager or customer). It is never given
  salaries, other people's records or any password.

## Where the data is

```
<SOLAR_DATA_DIR>/directory.json          people, office, hierarchy, admin password hash, quote counters
<SOLAR_DATA_DIR>/records/<mobile>.json   one employee's attendance, leaves, tour bills, leads, quotations
<SOLAR_DATA_DIR>/photos/<mobile>/...     check-in photos and profile photos
<SOLAR_DATA_DIR>/docs/<mobile>/<lead id>/...   the documents of each lead, kept under the employee who owns the lead
<SOLAR_DATA_DIR>/excel/Solar Plant data.xlsx   everything in one Excel file (People, Attendance, Leaves, Tour bills, Leads, Quotations, Salary)
<SOLAR_DATA_DIR>/excel/Salary <YYYY-MM>.xlsx   the monthly salary sheet (rewritten every 6 hours and on "Make the Excel files now")
<SOLAR_BACKUP_DIR>/...                   the same files, copied after every save
<SOLAR_BACKUP_DIR>/snapshots/...         a dated copy of everything, every day (last 14 kept)
```

Files are written to a temporary name and renamed, so a power cut cannot leave a half-written file.
If a file is ever damaged, it is moved aside as `*.damaged-...` and the server carries on.

**To restore**: stop the server, copy a snapshot folder's contents over the data folder, start again.

## What is checked on the server (not on the phone)

- The Firebase token (signature, expiry, project, issuer) on every request.
- The check-in distance to the office is **calculated again on the server**; a phone cannot claim "in office".
- Attendance cannot be edited or deleted after it is saved, except adding the check-out once.
- A leave can only be cancelled by its owner while Pending; a bill can only be deleted while Submitted.
- Only managers can approve, and nobody can approve their own request.
- Photos must really be images (JPEG / PNG / WebP) and under 3 MB.
- Request size limits and per-IP / per-user rate limits.

## Reaching the laptop from outside the office

Phones on the office Wi-Fi can use `http://<laptop LAN address>:8000` (the Android build must be
made with the `ALLOW_CLEARTEXT` variable, see the go-live guide). For field staff you need a
secure internet address that points at this laptop. Easiest, no router changes:

- **Tailscale Funnel** (free): install Tailscale, then `tailscale funnel 8000`. You get
  `https://<laptop>.<tailnet>.ts.net`.
- **Cloudflare Tunnel** (free, needs a domain): `cloudflared tunnel --url http://localhost:8000`.

Use that `https://` address as `SERVER_URL` when building the app. The laptop must be on, awake
and online while people use the app. (Settings > Power: never sleep while plugged in.)

## Tests

```
cd server
node --test
```
