# Quisby-Rhinestone Mobile

Flutter app for Android and iOS that reads QR codes without trusting them. Every code is decoded and classified on the device, nothing is opened automatically, and web links can optionally be analyzed in the backend's remote sandbox.

> **Status:** scanner, local classification, offline link checks, confirmation-gated results, the local archive with history and Data & Storage, remote sandbox analysis, and CSV export with sharing are in place.

## Requirements

- Flutter stable (3.50+, Dart 3.14+)
- Android Studio / Android SDK for Android builds
- Xcode on macOS for iOS builds

## Getting started

```bash
cd mobile
flutter pub get
flutter run
```

A standard Android Studio run or `flutter run` starts the app in standalone mode with on-device Quick Check. To enable remote analysis on the Android emulator, start the backend and pass its origin explicitly:

```bash
flutter run --dart-define=APP_ENV=development --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

`10.0.2.2` is how the Android emulator reaches the host machine; use `http://localhost:8000` on the iOS simulator, or your machine's LAN address on a physical device.

## Build-time configuration

| Define | Values | Default |
|---|---|---|
| `APP_ENV` | `development`, `production` | `development` |
| `API_BASE_URL` | Origin of the backend API, without a path | Omitted (sandbox unavailable) |

Rules enforced at startup (`lib/core/config/app_config.dart`):

- a configured sandbox in a production build requires `https://`
- plain `http://` is accepted only in development and only for local hosts (loopback, emulator aliases, private networks, `*.local`)
- the URL must be an origin: no credentials, path, query, or fragment

At the platform level, Android release builds disable cleartext traffic (debug builds allow it for the local backend), and iOS only allows plain HTTP to local networks (`NSAllowsLocalNetworking`).

```bash
flutter build apk --release --dart-define=APP_ENV=production --dart-define=API_BASE_URL=https://api.example.org
```

## Project structure

```text
lib/
├── main.dart                   # Startup: configuration, directories, providers
├── app/                        # App widget, router (go_router), theme
├── core/
│   ├── config/                 # --dart-define configuration and validation
│   ├── platform/               # Platform channels (iOS backup exclusion)
│   ├── storage/                # Application-private directory layout
│   └── providers.dart          # Riverpod providers overridden at startup
└── features/
    ├── scanner/                # Camera scanning
    ├── payload_result/         # Decoded payload views and explicit actions
    ├── analysis/               # Remote analysis progress and report
    ├── history/                # Local-only scan history
    ├── storage_management/     # Data & Storage screen
    ├── export/                 # User-initiated CSV export
    └── settings/               # Privacy and retention settings
test/                           # Mirrors lib/
```

## Module structure

```mermaid
flowchart TD
    MAIN[main.dart] --> APP[app - widget router theme]
    APP --> SCAN[features/scanner]
    APP --> PAY[features/payload_result]
    APP --> ANA[features/analysis]
    APP --> HIS[features/history]
    APP --> STO[features/storage_management]
    APP --> EXP[features/export]
    APP --> SET[features/settings]
    SCAN --> PAY
    PAY --> ANA
    HIS --> PAY
    CORE[core - config platform storage] --> APP
    DATA[data - database repository artifacts export] --> SCAN
    DATA --> ANA
    DATA --> HIS
    DATA --> STO
    DATA --> EXP
    DESIGN[design - tokens theme ornaments] --> APP
```

*Feature modules depend downward on core, data, and design; features never depend on each other except along the scan flow.*

## Screen navigation

```mermaid
flowchart LR
    S[Scanner] -->|scan succeeds| R[Payload result]
    R -->|link + confirmed| P[Analysis progress]
    P --> REP[Report]
    S --> H[History]
    H --> D[Entry detail]
    D --> R2[Historical report copy]
    S --> SET[Settings]
    SET --> DS[Data and Storage]
    SET --> EX[Export]
```

*Everything starts at the scanner; remote analysis is only reachable through an explicit confirmed action.*

## Scanning and classification

- `features/scanner/`: camera scanning inside the gilded viewfinder (QR codes only, scan window, torch), scanning from gallery images, duplicate suppression while a code stays in view, haptic and visual confirmation, and a cropped snapshot of only the code (`QrSnapshot`); the full camera frame is never kept.
- `features/payload_result/payload_classifier.dart`: pure, side-effect-free classification into web links, app links, Wi-Fi, phone, SMS, email, contact cards (MECARD/vCard), locations, calendar events, payment requests, text, and unknown/malformed/oversized content.
- `features/payload_result/url_heuristics.dart`: offline link checks (no HTTPS, raw IP address, international or look-alike characters, unusual port, text hidden before `@`, link shorteners, risky domain endings, long names, token-like parameters).
- `features/payload_result/redaction.dart`: Wi-Fi passwords and token-like link parameters stay hidden until the user reveals them.
- Nothing happens automatically. Every external action goes through `confirmExternalAction` and then `ExternalLauncher` (`core/external_actions.dart`), the app's only gateway to other apps; risky content adds an extra warning to the confirmation. Payment codes are never opened, only copied.
- Camera problems (permission denied, no camera, start failure) show an explanation, a shortcut to the system settings, and scanning from an image as an alternative.

## Local archive

Everything below stays on the device (backup-excluded application directory); nothing is synchronized.

- `data/database/app_database.dart`: SQLite schema v1 with versioned migrations, `PRAGMA foreign_keys = ON`, and incremental auto-vacuum. Tables: `scan_entries`, `analysis_report_copies`, `analysis_indicators`, `redirect_hops`, `local_artifacts`, `scan_process_events`, `export_jobs`. Timestamps are Unix milliseconds (UTC).
- `data/scan_repository.dart`: saves scans (classification and heuristics JSON, redacted preview, process events, snapshot) and report copies in single transactions; filtered, paginated history; single-entry deletion of rows and files.
- `data/payload_codec.dart`: what gets stored. Wi-Fi passwords are never written; previews are redacted and capped at 500 characters; oversized payloads keep only a preview.
- `data/artifact_store.dart`: images live as files in `artifacts/`; SQLite keeps the relative path, MIME type, size, dimensions, and SHA-256. Deletion refuses any path outside that directory.
- `data/storage_service.dart`: usage (database files, artifacts verified on disk, temporary files), retention (7/30/90 days or manual; default 30), artifact cap (default 50 MB; page screenshots evicted before snapshots, history rows never), orphan cleanup, every deletion path, and `VACUUM`/incremental vacuum so freed space is really returned. Maintenance runs in the background at startup.
- `data/local_settings.dart`: `shared_preferences` for saving on/off (session-only mode), retention, image cap, and the full-frame snapshot opt-in.
- Screens: History (search, type/verdict/date filters), entry detail (snapshot, content, historical report copy clearly labelled as not live, process timeline, delete), Data & Storage (usage, settings, confirmed deletion actions, separate settings reset).

## Export

- `data/export/export_service.dart`: builds the export ZIP (`manifest.json` plus `scan_entries.csv`, `analysis_reports.csv`, `analysis_indicators.csv`, `redirect_hops.csv`, `scan_process_events.csv`, `artifacts.csv`, and optionally the artifact image files) in the temporary directory. Every export is recorded in `export_jobs`.
- `data/export/csv_codec.dart`: RFC 4180 encoding (CRLF records, quoted fields, doubled quotes), UTF-8, ISO 8601 UTC timestamps, and spreadsheet formula-injection protection (values starting with `=`, `+`, `-`, `@`, tab, or carriage return are apostrophe-escaped).
- Profiles: **redacted** (default) omits raw payloads and classification detail; **complete** includes them only after an explicit extra warning. Wi-Fi passwords are never exported because they are never stored.
- `features/export/export_screen.dart`: profile, date range (all/7/30/90 days), QR snapshot and page screenshot options, then the system share sheet (Files, email, Google Drive, and other installed providers). The temporary ZIP is deleted once the share sheet closes. Once shared, the file is governed by the chosen provider and the user's account security.
- Direct Google Drive upload (`google_sign_in` with the minimal `drive.file` scope) and Google Cloud Storage are deliberately deferred; the share sheet already reaches those providers.

## Remote analysis

- `features/analysis/analysis_api_client.dart`: REST client for `POST /api/v1/analyses`, `GET /api/v1/analyses/{id}`, and `/screenshot`, with timeouts, typed errors (`offline`, `timeout`, `rateLimited` with `Retry-After`, `rejected` with the backend code, `expired`, `unavailable`, `invalidResponse`), and tolerant JSON parsing. Only the URL is sent.
- `features/analysis/analysis_transport.dart`: the `AnalysisTransport` interface (`submit`, `watchStatus` as a `Stream`, `fetchScreenshot`). `RestPollingTransport` polls after 1 s, every 1.5 s, every 3 s after 10 s, and gives up after 60 s. `analysisTransportProvider` is the only place that chooses the transport, so a future WebSocket transport replaces polling there without touching controllers, storage, or screens.
- `features/analysis/analysis_controller.dart`: one controller per request, kept alive so re-opening the screen or backgrounding never submits twice; manual retry after failures; records `remoteRequested`/`remoteCompleted` events and saves the report copy, indicators, redirect hops, and screenshot locally (unless in session-only mode).
- `features/analysis/analysis_report_screen.dart`: one-time disclosure before the first submission, a gilded hourglass while waiting (still with reduced motion), the report (wax-seal verdict, score, confidence, summary, final destination, redirect chain, certificate, warning signs with explanations from the shared catalog, screenshot rendered strictly as an image), and specific messages for every failure.
- `assets/catalog/indicator_catalog.json` is a copy of the backend catalog; a test fails if the two differ.

End-to-end test (app UI against the real backend stack on an Android emulator):

```bash
cd backend && docker compose up -d --build          # REDIS_PASSWORD must be set in backend/.env
cd ../mobile
flutter test integration_test -d <emulator-id> --dart-define=APP_ENV=development --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

## Identifiers and permissions

- Application ID / bundle identifier: `io.github.rouxxel.quisbyrhinestone`
- Display name: Quisby-Rhinestone
- Android: `CAMERA`, `INTERNET` (camera hardware is optional because images can also be scanned)
- iOS: `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`

## Local data and backups

All persistent data lives under the application support directory in `quisby_rhinestone/` (`database/`, `artifacts/`, `exports/`), never in user-visible Documents. Scan data never leaves the device through operating-system backups:

- **Android:** `res/xml/data_extraction_rules.xml` (Android 12+) and `res/xml/backup_rules.xml` (Android 11 and lower) exclude the database and file domains from cloud backup and device transfer. Only simple preferences may be backed up.
- **iOS:** the directories are marked with `NSURLIsExcludedFromBackupKey` through the `io.github.rouxxel.quisbyrhinestone/backup` platform channel (`ios/Runner/AppDelegate.swift`).

Cleanup code must use `AppDirectories.owns(path)` before deleting anything, so it can never touch files outside the app's own directories.

## Quality checks

```bash
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
```

Linting uses `very_good_analysis` with strict casts, inference, and raw types. Dependency versions are constrained in `pubspec.yaml` and pinned exactly by `pubspec.lock`.

## Related documentation

- [Architecture](../documentation/architecture/ARCHITECTURE.md)
- [Data model](../documentation/architecture/DATA_MODEL.md)
- [API specification](../documentation/architecture/API_SPEC.md)
- [Privacy design](../documentation/privacy/PRIVACY.md)
- [Design system](docs/DESIGN_SYSTEM.md)
- [Local data](docs/LOCAL_DATA.md)
- [Asset register](assets/ASSETS.md)
