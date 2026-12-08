# Train Tracker BD — Flutter Android app (Phase 1 core)

**Train Tracker BD** (`com.mehedi364.traintracker`) is Md. Mehedi Hasan's own
train app for Bangladesh Railway: search, timetables, station boards, and a
live map of user-reported train positions with one-tap location sharing.

Original code and design throughout — no branding, assets, or code copied from
any existing train app. The design uses the BANGLADESH UNDISCOVERED palette
(deep forest green, warm ivory, gold) and Material icons only (no emoji icons).

Phase 1 core only: search, schedules, station board, live map with sharing.
Chat, 3D ride, shop, and Lost & Found are later phases and are not built here.

## Honesty rules (hard)

- Never invent train times, fares, station coordinates, platforms, or
  "verified" facts. When the API has no schedule, the app shows exactly
  **"Schedule not available yet"** and nothing else for times/fares.
- Every live position, speed, or delay display carries the
  **"User-reported — not official"** badge. Live markers disappear when
  expired (filtered client-side too).
- Sharing is logged-in only. Location permission is requested only when the
  user taps share, and there is no background location tracking in Phase 1.
- No hard-coded train/station data anywhere; empty states are honest.
- No scraping. Map tiles are OpenStreetMap (no Google API key, no secrets).

## Requirements

- Flutter SDK >= 3.22, Dart >= 3.4
- Android Studio / Android SDK (compileSdk 34, JDK 17)
- A running PHP backend implementing the API contract below

## Setup

```bash
cd flutter
flutter pub get
```

### API base URL

The backend base URL is a build-time define. The default value in
`lib/config/app_config.dart` is `https://train-api.example.com` — a
placeholder. **Change it** for every real build:

```bash
flutter run --dart-define=API_BASE_URL=https://your-host.example
```

## Checks

```bash
flutter analyze
flutter test
```

Tests are hermetic (no network): envelope parsing, model `fromJson`,
live-report expiry, CSRF header inclusion, and a widget test that the train
detail screen shows "Schedule not available yet" when `schedule_available`
is false.

## Build a release APK

```bash
flutter build apk --release --dart-define=API_BASE_URL=https://your-host.example
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

## Release signing

No keys are committed to this repo. Create a keystore once, on your own
machine:

```bash
keytool -genkeypair -v -keystore ~/train-tracker-release.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias train-tracker
```

Then create `android/key.properties` (git-ignored, never commit it):

```properties
storePassword=<your keystore password>
keyPassword=<your key password>
keyAlias=train-tracker
storeFile=/home/<you>/train-tracker-release.jks
```

`android/app/build.gradle.kts` signs the release build with this keystore
only when `key.properties` exists; without it, `flutter build apk --release`
builds unsigned (debug signing is used for debug builds).

**Keep the `.jks` file and its passwords safe and backed up.** Losing the
release key means the app can never be updated on the Play Store under the
same package name.

## API contract (PHP backend)

Base URL from `--dart-define=API_BASE_URL`. JSON envelope
`{ok:true, data, meta?}` / `{ok:false, error:{code, message, fields?}}`.
Auth is a cookie session plus CSRF: `GET /api/v1/csrf` returns
`{csrf_token}`, sent as `X-CSRF-Token` on every POST. On 401
`UNAUTHENTICATED` the app clears auth state and shows login.

| Method | Path | Notes |
|---|---|---|
| GET | `/api/v1/health` | `{status:"ok", time}` |
| GET | `/api/v1/csrf` | `{csrf_token}` |
| POST | `/api/v1/auth/register` | `{name, email, password}` → 201 `{user}` |
| POST | `/api/v1/auth/login` | `{email, password}` → `{user}` |
| POST | `/api/v1/auth/logout` | `{}` |
| GET | `/api/v1/auth/me` | `{user}` or 401 |
| GET | `/api/v1/trains?q=&from=&to=&page=&per_page=` | train summaries + `meta` |
| GET | `/api/v1/trains/{slug}` | train + stops + fares + `schedule_available` |
| GET | `/api/v1/stations?q=&page=&per_page=` | stations (no lat/lng in Phase 1) |
| GET | `/api/v1/stations/{slug}/board` | trains due next hour; `platform: null` |
| GET | `/api/v1/trains/{slug}/live` | `live: null` or user-reported position |
| GET | `/api/v1/live` | all recent user-reported positions |
| POST | `/api/v1/trains/{slug}/share-location` | `{lat, lng, speed_kmh?}` → 201 `{report}`; reports expire 10 minutes after `reported_at` |

## Project layout

```
lib/
  main.dart            Bootstrap: API client, providers, session check
  app.dart             MaterialApp, routes, light/dark themes
  config/app_config.dart   API base URL (dart-define), constants
  l10n/app_strings.dart    Hand-written EN + BN strings (no codegen)
  models/              train, station, live_report, user
  services/            api_service (Dio + cookies + CSRF),
                       auth_service, location_service
  providers/app_state.dart  Language + theme, persisted
  screens/             home, search, train_detail, stations,
                       station_board, live_map, share_location,
                       auth/login, auth/register, settings
  widgets/             live_badge, empty_state, error_view, train_card
test/                  envelope, models, expiry, CSRF, widget test
android/               Manifest, MainActivity.kt, Gradle (Kotlin DSL),
                       original vector launcher icon
```

## Notes

- Bangla strings in `lib/l10n/app_strings.dart` are initial translations,
  marked for native-speaker review before release.
- The Gradle wrapper jar (`android/gradle/wrapper/gradle-wrapper.jar`) is
  the official Gradle 8.7 wrapper, downloaded from the Gradle project.
- This source was written without a Flutter SDK in the build environment:
  `flutter analyze` / `flutter test` / `flutter build apk` have **not** been
  run here. Run them on a machine with Flutter installed before release.

## iOS

The iOS project lives in this same repository (`ios/`, Bundle ID
`com.mehedi364.traintracker`, iOS 13.0+). GitHub Actions builds it on a
macOS runner (`.github/workflows/ios.yml`) and packages an **unsigned
IPA** (`Amader-Train-v<version>-ios-unsigned.ipa`), which is also
attached to GitHub Releases next to the Android APKs.

An unsigned IPA **cannot be installed directly** on an iPhone.
Signing, TestFlight and App Store distribution require an Apple
Developer account (US$99/year), an APNs key for push, and Firebase iOS
registration (`GoogleService-Info.plist`). Real-device iPhone testing
has not been done yet.
