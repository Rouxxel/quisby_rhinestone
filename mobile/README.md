# Quisby-Rhinestone Mobile

Flutter app for Android and iOS that reads QR codes without trusting them. Every code is decoded and classified on the device, nothing is opened automatically, and web links can optionally be analyzed in the backend's remote sandbox.

> **Status:** scanner, local payload classification, offline link checks, and confirmation-gated result screens are in place. Local history, Data & Storage, remote analysis, and export are under development.

## Requirements

- Flutter stable (3.50+, Dart 3.14+)
- Android Studio / Android SDK for Android builds
- Xcode on macOS for iOS builds

## Getting started

```bash
cd mobile
flutter pub get
flutter run --dart-define=APP_ENV=development --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

`10.0.2.2` is how the Android emulator reaches the host machine; use `http://localhost:8000` on the iOS simulator, or your machine's LAN address on a physical device.

## Build-time configuration

| Define | Values | Default |
|---|---|---|
| `APP_ENV` | `development`, `production` | `development` |
| `API_BASE_URL` | Origin of the backend API, without a path | `http://10.0.2.2:8000` |

Rules enforced at startup (`lib/core/config/app_config.dart`):

- production builds require `https://`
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

## Scanning and classification

- `features/scanner/`: camera scanning inside the gilded viewfinder (QR codes only, scan window, torch), scanning from gallery images, duplicate suppression while a code stays in view, haptic and visual confirmation, and a cropped snapshot of only the code (`QrSnapshot`); the full camera frame is never kept.
- `features/payload_result/payload_classifier.dart`: pure, side-effect-free classification into web links, app links, Wi-Fi, phone, SMS, email, contact cards (MECARD/vCard), locations, calendar events, payment requests, text, and unknown/malformed/oversized content.
- `features/payload_result/url_heuristics.dart`: offline link checks (no HTTPS, raw IP address, international or look-alike characters, unusual port, text hidden before `@`, link shorteners, risky domain endings, long names, token-like parameters).
- `features/payload_result/redaction.dart`: Wi-Fi passwords and token-like link parameters stay hidden until the user reveals them.
- Nothing happens automatically. Every external action goes through `confirmExternalAction` and then `ExternalLauncher` (`core/external_actions.dart`), the app's only gateway to other apps; risky content adds an extra warning to the confirmation. Payment codes are never opened, only copied.
- Camera problems (permission denied, no camera, start failure) show an explanation, a shortcut to the system settings, and scanning from an image as an alternative.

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
- [Asset register](assets/ASSETS.md)
