# Quisby-Rhinestone Backend

REST API for Quisby-Rhinestone. It accepts URLs decoded from QR codes, analyzes them in a disposable remote browser sandbox, and returns temporary, explainable risk reports. The backend stores **no accounts, no scan history, and no durable user data**: analysis state lives only in Redis with short TTLs.

> **Status:** the REST API, sandbox worker, threat-intelligence enrichment (URLhaus, optional Google Safe Browsing), and explainable risk scoring are in place.

## Contents

- [Architecture](#architecture)
- [Project structure](#project-structure)
- [Requirements](#requirements)
- [Local setup](#local-setup)
- [Configuration](#configuration)
- [Running with Docker Compose](#running-with-docker-compose)
- [Quality checks](#quality-checks)
- [API](#api)
- [Related documentation](#related-documentation)

## Architecture

| Component | Responsibility |
|---|---|
| **API** (`main.py`, `src/`) | Validates requests, applies rate limits, creates analysis jobs, returns status and reports. Never browses untrusted pages. |
| **Redis** | Queue broker and ephemeral (TTL-bound) job, report, and screenshot state. Runs without persistence. |
| **Sandbox worker** (`src/worker/`) | Dramatiq consumer. Opens each URL in a brand-new headless Chromium (own profile, workspace, and sandbox), checks every request and redirect hop against the destination policy, and extracts passive evidence and a capped screenshot. |
| **Egress proxy** (`docker/egress-proxy/`) | Squid forward proxy and the worker's only route to the Internet. Resolves destinations itself and refuses private, loopback, link-local, metadata, and reserved addresses and non-web ports, independently of the worker's own checks. |

## Components and networks

```mermaid
flowchart LR
    subgraph device[User device]
        M[Mobile app]
    end
    subgraph control[control network]
        API[API container]
        REDIS[(Redis - ephemeral, no persistence)]
    end
    subgraph sandbox[sandbox network - internal only]
        W[Sandbox worker - fresh Chromium per job]
    end
    subgraph egressnet[egress network]
        P[Squid egress proxy]
    end
    INT[(Internet)]
    M -->|HTTPS POST/GET only the URL| API
    API --> REDIS
    W --> REDIS
    W -->|all browsing forced through proxy| P
    P --> INT
    API -.no route.- P
    W -.no direct route.- INT
```

*Trust boundaries: only the proxy reaches the internet; the worker cannot reach the control plane or the internet directly; Redis holds only TTL-bound ephemeral state.*

## Analysis sequence

```mermaid
sequenceDiagram
    participant M as Mobile app
    participant A as API
    participant R as Redis
    participant W as Worker
    participant P as Egress proxy
    M->>A: POST /api/v1/analyses - url only
    A->>A: validate syntax scheme policy DNS
    A->>R: enqueue job, store queued record with TTL
    A-->>M: 202 analysisId
    W->>R: claim job with heartbeat lock
    W->>W: fresh Chromium workspace profile
    W->>P: navigate, every hop revalidated
    P->>P: independent destination policy
    W->>R: store report + screenshot with TTL
    loop poll with backoff - 1s then 1.5s then 3s up to 60s
        M->>A: GET /api/v1/analyses/id
        A-->>M: queued or running
    end
    M->>A: GET /api/v1/analyses/id
    A-->>M: completed report
    M->>A: GET /api/v1/analyses/id/screenshot
    A-->>M: JPEG - rendered as image only
    M->>M: save historical copy locally
```

*A full analysis from submission to local archival; status and artifacts expire with the TTL.*

How one analysis flows:

1. `POST /api/v1/analyses` validates the URL (syntax, scheme, credentials, ports, blocked hosts, DNS) and enqueues a Dramatiq message containing only the analysis ID.
2. A worker claims the job with a heartbeat-refreshed lock and marks it `running`.
3. A fresh Chromium loads the URL through the egress proxy. Every request, including each redirect hop and client-side redirect, is paused via the DevTools `Fetch` domain and checked against the policy; prohibited ones are aborted and counted.
4. The worker records redirects, final URL and status, TLS details, title, a visible-text excerpt, form/download/permission/popup behavior, and a size-capped JPEG screenshot.
5. Threat intelligence is consulted for every host the link passed through (URLhaus receives hostnames only). Indicators are derived from the evidence, URL structure, and reputation matches using the shared indicator catalog, and the risk engine combines them into a score, level, confidence, and plain-language summary.
6. The report and screenshot are stored in Redis with the report TTL; the browser, profile, and workspace are destroyed.
7. Navigation problems end the job as `rejected` or `failed` and are never retried. If a worker dies, its lock expires and the job is reported as `failed` (`worker_lost`) instead of staying `running`.

See [`documentation/architecture/ARCHITECTURE.md`](../documentation/architecture/ARCHITECTURE.md) for the full design and trust boundaries.

## Project structure

```text
backend/
├── main.py                              # FastAPI app factory, lifespan, Uvicorn entry point
├── src/
│   ├── api_endpoints/
│   │   ├── dependencies.py              # FastAPI dependency providers
│   │   └── routers/                     # Thin HTTP routers (health, analyses)
│   ├── core_specs/
│   │   ├── configuration/
│   │   │   ├── config_file.json         # Centralized, non-secret configuration
│   │   │   └── config_loader.py         # Loading, env overrides, Pydantic validation
│   │   └── catalog/
│   │       └── indicator_catalog.json   # Indicator wording, classification, and scoring weights (shared with mobile)
│   ├── models/                          # Pydantic schemas, error codes, ephemeral record
│   ├── resources/
│   │   ├── cache/                       # Async Redis manager and TTL cache helpers
│   │   └── state/                       # Ephemeral analysis repository (Redis, TTL-bound)
│   ├── security/url_policy.py           # URL normalization and destination (SSRF) policy
│   ├── services/                        # Analysis service, queue, status publisher, threat intel, risk scoring
│   ├── utils/                           # Logger, rate limiter, error handlers, middleware, redaction
│   └── worker/                          # Dramatiq broker/actor, job runner, browser analyzer, indicators
├── docker/
│   ├── worker/                          # Worker image and Chromium-compatible seccomp profile
│   └── egress-proxy/                    # Squid image and destination policy
├── tests/                               # pytest suite (unit, API, worker, real-Chromium fixture tests)
├── Dockerfile                           # API image: multi-stage, non-root
├── docker-compose.yml                   # API, worker, egress proxy, ephemeral Redis on separated networks
├── requirements.txt                     # Pinned API dependencies
├── requirements-worker.txt              # API dependencies plus Playwright (worker)
├── requirements-dev.txt                 # Pinned test and tooling dependencies
├── pyproject.toml                       # ruff, mypy, pytest, coverage settings
├── .env.example                         # Environment-variable reference
└── start.sh / start.bat                 # Local development bootstrap
```

## Requirements

- Python 3.12+
- Redis 7+ (or Docker for the Compose stack)
- For running the worker or its browser tests outside Docker: `python -m playwright install chromium`

## Local setup

The start scripts create `.venv`, install the dependencies, create `.env` from `.env.example` if it is missing, and start the server:

```bash
./start.sh        # Linux/macOS
start.bat         # Windows
```

Manual equivalent:

```bash
python -m venv .venv
source .venv/bin/activate            # Windows: .venv\Scripts\activate
pip install -r requirements-dev.txt
cp .env.example .env                 # Windows: copy .env.example .env
python main.py
```

The API listens on `http://localhost:8000` by default. Interactive documentation is served at `/docs`.

Without a running Redis instance the API still starts, and the health endpoint reports `degraded`.

To process analyses locally without Docker, start a worker in a second terminal (with the virtual environment active):

```bash
dramatiq src.worker.actors --processes 1 --threads 1
```

Without the egress proxy the worker resolves destinations itself and enforces only the application-level policy. Use the Compose stack for the full network isolation.

## Configuration

All non-secret configuration lives in a single file: [`src/core_specs/configuration/config_file.json`](src/core_specs/configuration/config_file.json). It is resolved relative to the module, so the server can be started from any working directory.

### Precedence

1. `config_file.json` provides every non-secret value.
2. Whitelisted environment variables override deployment values.
3. Secrets are read from the environment only.

The merged result is validated at startup by Pydantic models in `config_loader.py`. Unknown keys, wrong types, invalid ports, wildcard CORS origins, malformed network ranges, and invalid endpoint definitions stop the server immediately with a clear error.

### Sections

| Section | Purpose |
|---|---|
| `app` | API title, version, description, interactive docs toggle (`docs_enabled`) |
| `logging` | Level, directory (relative to `backend/`), file name, file logging toggle |
| `network` | Uvicorn host, port, workers, reload, proxy headers |
| `cors` | Allowed origins, methods, headers |
| `redis` | Connection settings (password comes from the environment) |
| `endpoints` | Per-endpoint prefix, route, tag, and rate limit (`request_limit` per `unit_of_time_for_limit`: `second`, `minute`, `hour`, or `day`) |
| `analysis` | Report TTL, request/URL size limits, DNS timeout, redirect and navigation limits, screenshot caps |
| `queue` | Queue name, retry limit, job lock TTL |
| `ssrf_policy` | Allowed schemes and ports, blocked hostnames and suffixes, single-label host rule, blocked network ranges |
| `threat_intel` | Request timeout, lookup cache TTL, lookups per analysis, provider toggles and endpoints (keys come from the environment) |
| `risk_scoring` | Score thresholds for `high` and `suspicious` |
| `worker` | Egress proxy URL, Chromium sandbox toggle, viewport, user agent, locale, settle time, screenshot quality, text limits, heartbeat interval |
| `transports` | Reserved settings for a future WebSocket status transport (`enabled` must stay `false` until it exists) |

### Environment variables

`main.py` loads `.env` automatically; Docker Compose reads the same file when present.

| Variable | Overrides | Kind |
|---|---|---|
| `SERVER_PORT` | `network.server_port` | Deployment |
| `HOST` | `network.host` | Deployment |
| `WORKERS` | `network.workers` | Deployment |
| `RELOAD` | `network.reload` | Deployment |
| `LOG_LEVEL` | `logging.logging_level` | Deployment |
| `LOG_FILE_ENABLED` | `logging.file_logging_enabled` | Deployment |
| `CORS_ALLOWED_ORIGINS` | `cors.allowed_origins` (comma-separated) | Deployment |
| `REDIS_ENABLED` | `redis.enabled` | Deployment |
| `REDIS_HOST` | `redis.host` | Deployment |
| `REDIS_PORT` | `redis.port` | Deployment |
| `REDIS_DB` | `redis.db` | Deployment |
| `WORKER_EGRESS_PROXY_URL` | `worker.egress_proxy_url` | Deployment |
| `WORKER_CHROMIUM_SANDBOX` | `worker.chromium_sandbox` | Deployment |
| `REDIS_PASSWORD` | `redis.password` | Secret |
| `ABUSE_CH_AUTH_KEY` | `threat_intel.providers.urlhaus.auth_key` | Secret |
| `GOOGLE_SAFE_BROWSING_API_KEY` | `threat_intel.providers.google_safe_browsing.api_key` | Secret |

Any other variable is ignored by the configuration loader.

### Threat intelligence and risk scoring

- **URLhaus** needs a free abuse.ch Auth-Key from https://auth.abuse.ch/ in `ABUSE_CH_AUTH_KEY`. Only hostnames are sent; exact-link matches are determined locally. Only currently active listings of the exact link are decisive; old reports and reports about shared platforms (many reports on one host, such as code or file hosting) count as weak signals.
- **Google Safe Browsing** is disabled by default. Enable it with `threat_intel.providers.google_safe_browsing.enabled` and `GOOGLE_SAFE_BROWSING_API_KEY`. It sends full URLs and is limited to non-commercial use by Google's terms.
- A missing key or an unreachable provider never blocks an analysis; the provider appears in `threatIntel.sourcesFailed` and report confidence is lowered.
- Indicator wording, severity, confidence, and scoring weights live in [`src/core_specs/catalog/indicator_catalog.json`](src/core_specs/catalog/indicator_catalog.json). Thresholds live in `risk_scoring`. The rating rules are described in [`documentation/architecture/API_SPEC.md`](../documentation/architecture/API_SPEC.md#55-risk-rating).

## Running with Docker Compose

Set a Redis password first; the stack refuses to start without one:

```bash
cp .env.example .env
python -c "import secrets; print(secrets.token_urlsafe(32))"   # paste into REDIS_PASSWORD in .env
docker compose up --build
```

Services and networks:

| Service | Networks | Notes |
|---|---|---|
| `api` | `control` | Published on `127.0.0.1:${SERVER_PORT:-8000}` only |
| `redis` | `control`, `sandbox` | Password-protected; no RDB snapshots or append-only file; data on `tmpfs` |
| `worker` | `sandbox` | No direct Internet route, no DNS, cannot reach the API |
| `egress-proxy` | `sandbox`, `egress` | The only path from the worker to the Internet |

`sandbox` is an `internal` Docker network, so the worker can only talk to Redis and the egress proxy.

Container hardening:

- every container runs read-only with `no-new-privileges` and all Linux capabilities dropped;
- the API, worker (`pwuser`), proxy (`proxy`), and Redis run as non-root users;
- the worker has CPU, memory, and process limits, a size-limited `tmpfs` workspace, and only the Redis password as a secret;
- Chromium runs with its own sandbox enabled, which needs the seccomp profile in [`docker/worker/seccomp_profile.json`](docker/worker/seccomp_profile.json): Docker's default profile plus user-namespace creation and `chroot` (Chromium's namespace sandbox), with no added capabilities;
- the proxy keeps no cache and writes no access logs, so visited URLs are not recorded.

The Playwright base image is designed for testing rather than hostile content; stronger runtime isolation (gVisor, Kata Containers, or Firecracker) is the planned production hardening.

> When you change `docker/worker/seccomp_profile.json`, recreate the worker container (`docker compose up -d --force-recreate worker`); Compose does not detect changes inside that file.

## Quality checks

Run from the `backend/` directory with the virtual environment active:

```bash
ruff check .
ruff format --check .
mypy src main.py tests
pytest --cov
```

Coverage must stay at or above 80%. Tests use an in-memory Redis replacement (`fakeredis`) and Dramatiq's `StubBroker`, so no external services are required. Tests marked `browser` launch a real headless Chromium against a local fixture website (`tests/fixture_site.py`) and are skipped automatically when Chromium is not installed; run only the fast tests with `pytest -m "not browser"`.

## API

| Method | Path | Description |
|---|---|---|
| `POST` | `/api/v1/analyses` | Validate a URL and queue it for sandbox analysis (`202 Accepted`) |
| `GET` | `/api/v1/analyses/{analysisId}` | Status and, once completed, the report |
| `GET` | `/api/v1/analyses/{analysisId}/screenshot` | Temporary screenshot (image bytes only) |
| `GET` | `/api/v1/health` | Service and component availability |
| `GET` | `/favicon.ico` | Browser tab icon (the app emblem); not part of the OpenAPI schema |

```bash
curl -X POST http://localhost:8000/api/v1/analyses   -H "Content-Type: application/json"   -d '{"url": "https://example.com/path"}'
```

```json
{
  "analysisId": "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b",
  "status": "queued",
  "createdAt": "2026-11-30T12:00:00Z",
  "expiresAt": "2026-11-30T12:30:00Z"
}
```

Behavior worth knowing:

- **Only the URL is accepted.** Any other request field is rejected with `422 invalid_request`.
- **Destination policy.** URLs are normalized (scheme, IDNA host, default ports, fragment removed) and rejected when they use another scheme, embed credentials, use a disallowed port, name a blocked host (`localhost`, `*.internal`, single-label names, ...), or resolve to any private, loopback, link-local, metadata, or reserved address, including disguised IPv4 forms such as `0x7f000001` or `2130706433`. The worker re-checks every redirect hop.
- **Deduplication.** Submitting the same canonical URL while a job is still queued or running returns that job.
- **Ephemeral state.** Reports and screenshots expire after `analysis.report_ttl_seconds` (30 minutes by default). Unknown and expired IDs both return `404 analysis_not_found`.
- **Errors** always use `{"detail": "...", "code": "..."}` and never echo submitted values. Logs contain at most the scheme, host, and canonical URL hash.
- **Headers.** API responses are `Cache-Control: no-store` with a locked-down Content Security Policy; request bodies above 8 KiB are rejected with `413 request_too_large`.

The full contract, including every error code, is defined in [`documentation/architecture/API_SPEC.md`](../documentation/architecture/API_SPEC.md).

## Related documentation

- [API specification](../documentation/architecture/API_SPEC.md)
- [Configuration reference](docs/CONFIGURATION.md)
- [Sandbox worker](docs/WORKER.md)
- [Architecture](../documentation/architecture/ARCHITECTURE.md)
- [Data model](../documentation/architecture/DATA_MODEL.md)
- [Security requirements](../documentation/security/SECURITY_REQUIREMENTS.md)
- [Deployment](../documentation/operations/DEPLOYMENT.md)
