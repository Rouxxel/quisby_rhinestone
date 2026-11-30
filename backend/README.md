# Quisby-Rhinestone Backend

REST API for Quisby-Rhinestone. It accepts URLs decoded from QR codes, analyzes them in a disposable remote browser sandbox, and returns temporary, explainable risk reports. The backend stores **no accounts, no scan history, and no durable user data**: analysis state lives only in Redis with short TTLs.

> **Status:** the API foundation (configuration, logging, rate limiting, Redis lifecycle, health endpoint) is in place. The analysis endpoints and the sandbox worker are under development.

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
│   ├── api_endpoints/routers/           # HTTP routers (one module per resource)
│   ├── core_specs/configuration/
│   │   ├── config_file.json             # Centralized, non-secret configuration
│   │   └── config_loader.py             # Loading, env overrides, Pydantic validation
│   ├── models/                          # Pydantic request/response schemas
│   ├── resources/cache/                 # Async Redis manager and TTL cache helpers
│   └── utils/                           # Logger and rate limiter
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
| `app` | API title, version, description |
| `logging` | Level, directory (relative to `backend/`), file name, file logging toggle |
| `network` | Uvicorn host, port, workers, reload, proxy headers |
| `cors` | Allowed origins, methods, headers |
| `redis` | Connection settings (password comes from the environment) |
| `endpoints` | Per-endpoint prefix, route, tag, and rate limit (`request_limit` per `unit_of_time_for_limit`: `second`, `minute`, `hour`, or `day`) |
| `analysis` | Report TTL, request/URL size limits, redirect and navigation limits, screenshot caps |
| `queue` | Queue name, retry limit, job lock TTL |
| `ssrf_policy` | Allowed schemes and ports, blocked hostnames and network ranges |
| `threat_intel` | Provider toggles and timeouts |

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
| `GET` | `/api/v1/health` | Service and component availability |

Response:

```json
{
  "status": "ok",
  "queue": "available",
  "ephemeralStateStore": "available",
  "artifactStore": "available",
  "version": "0.1.0"
}
```

`status` is `degraded` when Redis is unavailable or disabled. Rate-limited requests receive HTTP 429:

```json
{ "detail": "Request rate limit exceeded. Please try again later.", "code": "rate_limit_exceeded" }
```

The full contract, including the analysis endpoints, is defined in [`documentation/architecture/API_SPEC.md`](../documentation/architecture/API_SPEC.md).

## Related documentation

- [API specification](../documentation/architecture/API_SPEC.md)
- [Architecture](../documentation/architecture/ARCHITECTURE.md)
- [Data model](../documentation/architecture/DATA_MODEL.md)
- [Security requirements](../documentation/security/SECURITY_REQUIREMENTS.md)
- [Deployment](../documentation/operations/DEPLOYMENT.md)
