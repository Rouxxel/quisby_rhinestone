# Quisby-Rhinestone Backend

REST API for Quisby-Rhinestone. It accepts URLs decoded from QR codes, analyzes them in a disposable remote browser sandbox, and returns temporary, explainable risk reports. The backend stores **no accounts, no scan history, and no durable user data**: analysis state lives only in Redis with short TTLs.

> **Status:** the REST API (URL validation, destination policy, ephemeral job/report state, analysis endpoints, health) is in place. The sandbox worker that performs the browser analysis is under development; until it runs, submitted analyses stay `queued`.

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
| **Sandbox worker** *(in development)* | Opens URLs in a disposable, isolated Chromium instance and extracts evidence. |

See [`documentation/architecture/ARCHITECTURE.md`](../documentation/architecture/ARCHITECTURE.md) for the full design and trust boundaries.

## Project structure

```text
backend/
├── main.py                              # FastAPI app factory, lifespan, Uvicorn entry point
├── src/
│   ├── api_endpoints/
│   │   ├── dependencies.py              # FastAPI dependency providers
│   │   └── routers/                     # Thin HTTP routers (health, analyses)
│   ├── core_specs/configuration/
│   │   ├── config_file.json             # Centralized, non-secret configuration
│   │   └── config_loader.py             # Loading, env overrides, Pydantic validation
│   ├── models/                          # Pydantic schemas, error codes, ephemeral record
│   ├── resources/
│   │   ├── cache/                       # Async Redis manager and TTL cache helpers
│   │   └── state/                       # Ephemeral analysis repository (Redis, TTL-bound)
│   ├── security/url_policy.py           # URL normalization and destination (SSRF) policy
│   ├── services/                        # Transport-agnostic analysis service, queue, status publisher
│   └── utils/                           # Logger, rate limiter, error handlers, middleware, redaction
├── tests/                               # pytest suite
├── Dockerfile                           # Multi-stage, non-root image
├── docker-compose.yml                   # API + ephemeral Redis
├── requirements.txt                     # Pinned runtime dependencies
├── requirements-dev.txt                 # Pinned test and tooling dependencies
├── pyproject.toml                       # ruff, mypy, pytest, coverage settings
├── .env.example                         # Environment-variable reference
└── start.sh / start.bat                 # Local development bootstrap
```

## Requirements

- Python 3.12+
- Redis 7+ (or Docker for the Compose stack)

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
| `threat_intel` | Provider toggles and timeouts |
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
| `REDIS_PASSWORD` | `redis.password` | Secret |

Any other variable is ignored by the configuration loader.

## Running with Docker Compose

```bash
docker compose up --build
```

This starts the API (bound to `127.0.0.1:${SERVER_PORT:-8000}`) and a Redis instance with persistence disabled, so analysis state never survives a restart. The API container runs as a non-root user with a read-only filesystem, no Linux capabilities, and `no-new-privileges`. `.env` files are excluded from the image.

## Quality checks

Run from the `backend/` directory with the virtual environment active:

```bash
ruff check .
ruff format --check .
mypy src main.py tests
pytest --cov
```

Coverage must stay at or above 80%. Tests use an in-memory Redis replacement (`fakeredis`), so no external services are required.

## API

| Method | Path | Description |
|---|---|---|
| `POST` | `/api/v1/analyses` | Validate a URL and queue it for sandbox analysis (`202 Accepted`) |
| `GET` | `/api/v1/analyses/{analysisId}` | Status and, once completed, the report |
| `GET` | `/api/v1/analyses/{analysisId}/screenshot` | Temporary screenshot (image bytes only) |
| `GET` | `/api/v1/health` | Service and component availability |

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
- [Architecture](../documentation/architecture/ARCHITECTURE.md)
- [Data model](../documentation/architecture/DATA_MODEL.md)
- [Security requirements](../documentation/security/SECURITY_REQUIREMENTS.md)
- [Deployment](../documentation/operations/DEPLOYMENT.md)
