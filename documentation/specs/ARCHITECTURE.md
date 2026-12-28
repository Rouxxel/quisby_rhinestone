# System Architecture

This baseline records the current checkout. See the [architecture design](../architecture/ARCHITECTURE.md) for trust boundaries and decisions.

## 1. Directory & File Map

```text
backend/
  main.py
  src/
    api_endpoints/routers/
    core_specs/
    models/
    resources/{cache,state}/
    security/
    services/
    worker/
  docker/{worker,egress-proxy}/
  tests/
mobile/
  lib/
    main.dart
    app/
    core/
    data/database/
    design/
    features/
  test/
  integration_test/
data/
.github/workflows/
```

## 2. Module Boundaries & Responsibilities

- **Mobile** (`mobile/lib/`) scans and classifies QR payloads, submits URL analyses when the user requests them, renders remote analysis reports and on-device quick checks, and keeps scan history in local SQLite through the data layer.
- **API** (`backend/main.py`, `backend/src/api_endpoints/`) exposes FastAPI routes. Services and the Redis-backed repository coordinate analysis jobs and reports.
- **Worker** (`backend/src/worker/`) consumes Dramatiq jobs and collects browser evidence in Chromium. The Compose stack separates the worker and Squid egress proxy from the API and Redis.
- **Shared data** (`data/`) holds JSON reference datasets. Backend runtime configuration and the indicator catalog live under `backend/src/core_specs/`.

## 3. Data Models & API Contracts

- `POST /api/v1/analyses` accepts a URL and returns `202 Accepted` with a queued analysis ID. `GET /api/v1/analyses/{id}` returns status or a report, and `GET /api/v1/analyses/{id}/screenshot` returns the optional image artifact with its stored media type. The route declares PNG, JPEG, and WebP. See [API specification](../architecture/API_SPEC.md) and [backend models](../../backend/src/models/analysis_models.py).
- Redis holds expiring job state and artifacts. The mobile client can persist scan records and selected analysis results on-device. See [data model](../architecture/DATA_MODEL.md) and [SQLite implementation](../../mobile/lib/data/database/app_database.dart).

## 4. Shared / High-Contention Files

Coordinate changes to `backend/main.py`, the analyses router and models, the backend Compose configuration, and the mobile app entry point, route registry, provider wiring, and database schema. The backend catalog at `backend/src/core_specs/catalog/indicator_catalog.json` and the mobile asset at `mobile/assets/catalog/indicator_catalog.json` must stay in sync.

### Quick Check hostname analysis

The [lookalike-domain requirements](PRD.md#delta-lookalike-domains-in-quick-check) are implemented under `mobile/lib/features/quick_check/`. The side-effect-free classifier examines the normalized hostname before connecting and examines the hostnames of observed redirect hops. The consent screen uses the original finding and the results attribute findings to their source. The URL policy still determines which addresses may be fetched. Older saved reports can omit hostname evidence. The remote sandbox keeps its own indicator contract and catalog.
