# Gen Solar Planner & Calculator — Multi-Platform Flutter & Dart Application

Complete, standalone **Flutter & Dart** multi-platform source code (`Android`, `iOS`, `Web`, `Windows`, `macOS`, `Linux`) matching every screen, role, workflow, and visual interface of the Gen Solar web application.

## Included Features & Exact Role Architecture

- **Mobile OTP Authentication** (`lib/screens/login_screen.dart`):
  - **Customer Login**: `9052840543` / OTP `121026`
  - **Employee Login**: `9533334645` / OTP `012027` (`Solar Manager`, `testing@gmial.com`)
  - Optional Corporate / Google Email Access placeholder for future programming.
- **Customer Experience (3 Bottom Tabs: Home · Load · Service)**:
  - Strictly **1 linked solar inverter** (`customerInverterPlant`); linking a new inverter replaces the previous one.
  - Home KPI cards display `N/A` until the single inverter is connected, then synchronize live.
  - **Settings → Alerts** displays real-time O&M alerts strictly for that single linked inverter.
  - **Read-Only Profile** (no Edit, no Switch Role) synced dynamically with **Inverter Model & Specification**, Capacity, Serial Numbers, and AC Phase.
  - Estimator tab and multi-plant fleet controls are hidden.
- **Employee Experience (5 Bottom Tabs: Home · Inverters · Estimator · Load · Service)**:
  - Executive Home Screen with **Attendance** (`Attendance` + `Leaves` + `Tour Bills`), **Leads CRM**, **Quick Estimator**, **Give a Quotation**, and dedicated **O&M Alerts Popup Modal** (no Fleet Output card, no USC History on Home).
  - **Attendance Check-In**: 50m Office HQ Geofence (`17.4126, 78.4482`) → instant *In Office Check-In*; outside 50m → **LIVE Front Camera ONLY** (no gallery/upload fallback) + GPS recorded locally; Check-Out cleanly re-enables Check-In.
  - **Fleet Inverters Command Center**: Multi-inverter support via **Manufacturer Website Login** & **Official API Credentials** (SolisCloud, Solarman, Growatt, Sungrow, GoodWe) — selecting any plant updates all live telemetry below.
  - **Estimator & HD Satellite Rooftop Designer**: DISCOM USC lookup with USC History shown *only* in Estimator when selected, Live GPS Pointer, Auto-Select Rooftop, **South-Facing 6×8 Structure** (Green = Shadow-Free vs Red = Shaded), Month-wise + 25-Year Generation/Usage bar charts.
  - **Unified 10-Page Official Gen Solar Quotation (PDF + Word `.docx`)**: Identical 10-page output from Quick Estimator, Give a Quotation, and Estimator Export Studio using official letterhead assets (`assets/images/gensolar-lh-header.png` & `gensolar-lh-footer.png`), 14-item BOM, 8.9% GST, PM Surya Ghar subsidy, Month-wise & 25-Year charts.
  - **Settings**: Theme, Language, **Text Size** directly below Language, Auto-Sync, Tariffs, Permissions manager, and live **Alerts** tab.
  - **Read-Only Employee Profile**: Employee details + full ordered Reporting Hierarchy.
- **Device Permissions Onboarding**: Requests Camera, Location, Storage, and Notifications on launch.

## Running Locally (Android, iOS, Web, Desktop)

```bash
cd flutter_app
flutter pub get

# Run on Android / iOS device or emulator
flutter run

# Build Android Release APK
flutter build apk --release

# Build Multi-Platform Web Bundle
flutter build web --release

# Enable & run Desktop targets (Windows / macOS / Linux)
flutter create --platforms=windows,macos,linux .
flutter run -d windows   # or -d macos / -d linux
```

## Pushing to GitHub

This workspace includes an automated GitHub Actions build pipeline at `.github/workflows/build-flutter-multiplatform.yml` that builds Android APK and Flutter Web artifacts on every push.

1. **In AI Studio**: Click the **Save / Push to GitHub** button in the top toolbar to push the entire repository (including `/flutter_app/` and `.github/workflows/`) directly to your GitHub account.
2. **Or locally from your machine**:
   ```bash
   git init
   git add .
   git commit -m "Add complete multi-platform Flutter & Dart Gen Solar application"
   git branch -M main
   git remote add origin https://github.com/<your-username>/<your-repo>.git
   git push -u origin main
   ```
