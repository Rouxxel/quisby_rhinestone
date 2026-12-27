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
| Build / Typecheck | `mypy .`, plus the Docker builds in backend CI | `flutter analyze`, `flutter build apk --debug` |
| Lint / Format | `ruff check .`, `ruff format --check .` | `dart format --output=none --set-exit-if-changed lib test integration_test` |
| Test (Single File/Slice) | `pytest tests/test_health.py` | `flutter test test/features` |
| Test (Full Suite in CI) | `pytest --cov --cov-report=xml --cov-report=term` | `flutter test --coverage --exclude-tags golden` |

Backend CI installs Chromium with `python -m playwright install --with-deps chromium` and requires 80% coverage. The repository also builds an Android debug app bundle and runs an unsigned iOS build on macOS. See the [backend workflow](../../.github/workflows/backend.yml) and [mobile workflow](../../.github/workflows/mobile.yml).
