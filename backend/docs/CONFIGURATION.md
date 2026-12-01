# Backend configuration

All backend configuration is centralized in `src/core_specs/configuration/config_file.json`,
loaded once at startup by `config_loader.py` into a strict, validated settings model. Unknown
keys are rejected, so typos fail loudly at boot instead of being silently ignored.

```mermaid
flowchart TD
    A["config_file.json - defaults for every key"] --> D[merged data]
    B["whitelisted environment overrides - deployment values only"] --> D
    C["secrets from environment - never in JSON"] --> E[validated settings model]
    D --> E
    E --> F[API process]
    E --> G[worker process]
```

*Precedence: JSON defaults, then whitelisted environment overrides, then secrets injected from the environment.*

Three layers, in order:

1. **JSON defaults** — every key has a value in `config_file.json`.
2. **Environment overrides** — a fixed whitelist (`ENV_OVERRIDES` in `config_loader.py`) for
   deployment-specific values. Only these variables are read; arbitrary environment variables
   cannot change behavior.
3. **Secrets** — `ENV_SECRETS`, read only from the environment and never written to JSON,
   logs, or the repository.

## Secrets (environment only)

| Variable | Purpose | Required |
|---|---|---|
| `REDIS_PASSWORD` | Redis authentication; Docker Compose refuses to start without it | yes |
| `ABUSE_CH_AUTH_KEY` | abuse.ch Auth-Key for URLhaus lookups (only hostnames are sent) | recommended |
| `GOOGLE_SAFE_BROWSING_API_KEY` | Optional Google Safe Browsing v4 (disabled by default; non-commercial use only) | no |

## Environment overrides (whitelist)

`SERVER_PORT`, `HOST`, `WORKERS`, `RELOAD`, `LOG_LEVEL`, `LOG_FILE_ENABLED`, `REDIS_ENABLED`,
`REDIS_HOST`, `REDIS_PORT`, `REDIS_DB`, `CORS_ALLOWED_ORIGINS` (comma-separated list),
`WORKER_EGRESS_PROXY_URL`, `WORKER_CHROMIUM_SANDBOX`.

## JSON keys

### `app`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `title` | string | `Quisby-Rhinestone API` | Service title in OpenAPI |
| `version` | string | `0.1.0` | API version metadata |
| `description` | string | — | OpenAPI description |
| `docs_enabled` | bool | `true` | Serve `/docs` and `/openapi.json`; disable in production if undesired |

### `logging`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `logging_level` | string | `info` | Python logging level |
| `dir_name` | string | `logs` | Log directory (inside the container) |
| `log_file_name` | string | `quisby_rhinestone_api` | Log file base name |
| `file_logging_enabled` | bool | `true` | Also write to files; stdout is always active |

Logs are redacted: full URLs, payloads, and secrets must not appear in routine entries.

### `network`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `uvicorn_app_reference` | string | `main:app` | ASGI app reference |
| `server_port` | int | `8000` | Listen port (Compose publishes it on `127.0.0.1` only) |
| `host` | string | `0.0.0.0` | Bind address inside the container |
| `reload` | bool | `false` | Uvicorn auto-reload (development only) |
| `workers` | int | `1` | Uvicorn worker processes |
| `proxy_headers` | bool | `true` | Trust proxy headers when behind a reverse proxy |

### `cors`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `allowed_origins` | list | `[]` | Browser origins; the mobile app is not a browser and needs no CORS entry |
| `allowed_methods` | list | `GET, POST` | Permitted methods |
| `allowed_headers` | list | `Content-Type` | Permitted headers |
| `allow_credentials` | bool | `false` | Credentialed browser requests (kept off) |

### `redis`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `enabled` | bool | `true` | Master switch; disabling is only for tests |
| `host` / `port` / `db` | string/int/int | `localhost`/`6379`/`0` | Connection target |
| `socket_timeout_seconds` | int | `5` | Socket timeout |

### `endpoints.*`

Every endpoint group (`health`, `create_analysis`, `get_analysis`, `get_analysis_screenshot`,
`favicon`) has the same shape:

| Key | Type | Purpose |
|---|---|---|
| `request_limit` | int | Maximum requests per client per time unit (rate limiting) |
| `unit_of_time_for_limit` | string | Rate-limit window (`minute`) |
| `endpoint_prefix` | string | Route prefix, usually `/api/v1` |
| `endpoint_tag` | string | OpenAPI grouping tag |
| `endpoint_route` | string | Route path |

Defaults: health 30/min, create analysis 10/min, status polling 120/min, screenshot 30/min,
favicon 60/min.

### `analysis`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `report_ttl_seconds` | int | `1800` | How long reports and screenshots exist in Redis before expiring |
| `max_request_body_bytes` | int | `8192` | Request body cap |
| `max_url_length` | int | `2048` | Reject longer URLs |
| `max_redirects` | int | `10` | Redirect chain cap during analysis |
| `navigation_timeout_seconds` | int | `30` | Per-navigation timeout |
| `max_response_bytes` | int | `10485760` | Response capture cap |
| `screenshot_max_bytes` | int | `1048576` | Stored screenshot cap |
| `screenshot_max_width` / `screenshot_max_height` | int | `1280`/`2400` | Screenshot dimensions cap |
| `dns_timeout_seconds` | int | `3` | DNS resolution timeout during validation |

### `queue`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `analysis_queue_name` | string | `url_analysis` | Dramatiq queue name |
| `max_retries` | int | `1` | Jobs are never retried beyond this; navigation failures are terminal |
| `job_lock_ttl_seconds` | int | `60` | Worker lock expiry; a dead worker's job becomes `failed` (`worker_lost`) |

### `ssrf_policy`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `allowed_schemes` | list | `http, https` | Everything else is rejected |
| `allowed_ports` | list | `80, 443` | Non-standard ports are rejected |
| `blocked_hostnames` | list | `localhost`, `metadata`, … | Exact names never analyzed |
| `blocked_hostname_suffixes` | list | `.localhost`, `.local`, `.internal`, … | Internal suffixes never analyzed |
| `require_dotted_hostname` | bool | `true` | Single-label hostnames are rejected |
| `blocked_networks` | list | loopback, RFC1918, link-local, CGNAT, multicast, reserved, IPv6 forms | CIDR ranges never contacted |

This policy is applied twice independently: in the API before queueing, and by the worker on
every navigation, redirect hop, and subresource request. The egress proxy enforces a third,
independent layer.

### `threat_intel`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `request_timeout_seconds` | int | `5` | Provider lookup timeout; failures degrade gracefully |
| `cache_ttl_seconds` | int | `600` | Per-host result cache (keyed by SHA-256 of the hostname) |
| `max_lookups_per_analysis` | int | `6` | Cap on provider lookups per analysis |
| `providers.urlhaus.enabled` | bool | `true` | URLhaus host lookups (hostnames only, never full URLs) |
| `providers.urlhaus.api_url` | string | `https://urlhaus-api.abuse.ch/v1` | Endpoint |
| `providers.google_safe_browsing.enabled` | bool | `false` | Optional; non-commercial terms; being deprecated in favor of v5/Web Risk |
| `providers.google_safe_browsing.api_url` | string | v4 endpoint | Endpoint |
| `providers.google_safe_browsing.client_id` | string | `quisby-rhinestone` | Client identifier |

### `risk_scoring`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `high_threshold` | int | `60` | Score at or above means high risk |
| `suspicious_threshold` | int | `25` | Score at or above means suspicious; below means no major indicators |

Failed or incomplete analysis always maps to `unknown`, never to a low-risk verdict.

### `worker`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `egress_proxy_url` | string/null | `null` locally, `http://egress-proxy:3128` in Compose | The worker's only route out |
| `chromium_sandbox` | bool | `true` | Chromium's own sandbox; never disable outside gVisor |
| `viewport_width` / `viewport_height` | int | `412`/`915` | Emulated phone viewport |
| `user_agent` | string | Pixel 8 Chrome Mobile | Presented identity |
| `locale` | string | `en-US` | Browser locale |
| `settle_time_seconds` | int | `3` | Post-load wait before evidence capture |
| `screenshot_jpeg_quality` | int | `70` | JPEG quality |
| `max_title_chars` / `max_visible_text_chars` | int | `200`/`600` | Evidence excerpt caps |
| `heartbeat_interval_seconds` | int | `10` | Lock refresh cadence while a job runs |

### `transports.websocket`

| Key | Type | Default | Purpose |
|---|---|---|---|
| `enabled` | bool | `false` | Reserved for the future WebSocket transport; REST polling is the only transport today |
| `endpoint_prefix` | string | `/api/v1/ws` | Reserved route prefix |

The service layer (`AnalysisService`, `StatusPublisher`) is already transport-independent, so
enabling a WebSocket transport later requires no business-logic changes.
