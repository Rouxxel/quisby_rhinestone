# Tech Stack & Verification Commands

See the [technology design](../architecture/TECH_STACK.md) for background. The commands below come from the current repository documentation and workflows.

## 1. Stack & Key Dependencies

- **Language / Runtime:** Python 3.12+ for the backend. The mobile CI workflow pins Flutter 3.50.0 and the app declares Dart SDK constraint `^3.14.0`.
- **Framework & Libraries:** FastAPI, Pydantic, Dramatiq, Playwright and Chromium. The mobile app uses Flutter, Riverpod, GoRouter, and SQLite.
- **Database / Infra:** Redis for the queue and expiring results, mobile SQLite for local history, Docker Compose for the API, Redis, worker and egress proxy, and GitHub Actions for CI.

## 2. Canonical CLI Commands

Run in the component directory in an isolated checkout when verifying a factory issue.

| Step | Backend (`backend/`) | Mobile (`mobile/`) |
| --- | --- | --- |
| Install | `pip install -r requirements-dev.txt` | `flutter pub get` |
| Build / Typecheck | `mypy .`, plus the API, worker, and egress-proxy Docker image builds in backend CI | `flutter analyze`, `flutter build apk --debug` |
| Lint / Format | `ruff check .`, `ruff format --check .` | `dart format --output=none --set-exit-if-changed lib test integration_test` |
| Test (Single File/Slice) | `pytest tests/test_health.py` | `flutter test test/features/analysis/analysis_flow_test.dart` |
| Test (Full Suite in CI) | `pytest --cov --cov-report=xml --cov-report=term` | `flutter test --coverage --exclude-tags golden` |

Backend CI installs Chromium with `python -m playwright install --with-deps chromium` and requires 80% coverage. Every PR requires [secret scanning](../../.github/workflows/security.yml), [mobile format, analyzer and non-golden Flutter tests, plus Android debug APK and AAB builds](../../.github/workflows/mobile.yml). The [manual macOS workflow](../../.github/workflows/mobile-ios.yml) runs `flutter build ios --debug --no-codesign` once on the final merged backlog revision at closeout. The [backend workflow](../../.github/workflows/backend.yml) runs on backend or backend-workflow changes.

### Quick Check verification

Run from `mobile/`:

- Hostname classifier: `flutter test test/features/quick_check/hostname_spoof_test.dart`.
- Quick Check suite: `flutter test test/features/quick_check`.
- Consent and report UI: `flutter test test/features/quick_check/quick_check_screen_test.dart`.

The classifier uses the repository's [hostname implementation](../../mobile/lib/features/quick_check/hostname_spoof.dart) and [versioned Unicode tables](../../mobile/lib/features/quick_check/hostname_spoof_data.dart).
