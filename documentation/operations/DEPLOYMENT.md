# Deployment

## Safe QR Scanner

**Document status:** Revised for ephemeral backend state plus local-controlled mobile persistence  
**Scope:** Development, testing, MVP production, high-assurance production evolution

---

## 1. Purpose

This document describes the target deployment approach for Safe QR Scanner under the simplified product direction:

- no user accounts
- no durable backend user database
- no cloud scan history
- no long-term report archive
- mobile history/report persistence remains local-only in SQLite/application-private files
- backend analysis state exists temporarily while reports are active

The deployment design must preserve the central security boundary: public API/control-plane services must be separated from the workers that execute untrusted browser content.

---

## 2. Environments

Recommended environments:

| Environment | Purpose |
|---|---|
| Local development | Developer iteration with controlled mock targets |
| Integration/test | Automated end-to-end and security regression testing |
| Staging | Production-like validation with limited test users |
| Production | Real user traffic |

Production and staging should use separate credentials, Redis instances, worker infrastructure, and configuration. Real user scan data should not be copied into development.

---

## 3. Development deployment

### 3.1 Docker Compose topology

```text
docker-compose
├── reverse_proxy (optional in local development)
├── api
├── redis
├── worker
└── egress_proxy (recommended once external navigation is enabled)
```

No PostgreSQL, object-storage service, authentication service, or account database is required.

### 3.2 Development requirements

- controlled mock target server for tests
- no real malicious sites required for ordinary testing
- environment variables loaded through a consistent `.env` mechanism
- `.env` excluded from Git and Docker image contexts
- browser workers isolated even in development where practical

### 3.3 Local-network caution

Because SSRF testing involves private addresses, test fixtures must be controlled explicitly. Developers must not point analyses at unrelated internal services.

---

## 4. MVP production topology

```text
                 HTTPS
                   │
                   ▼
          reverse proxy / LB
                   │
                   ▼
              FastAPI API
                   │
                   ▼
          Redis/queue + ephemeral state
                   │
                   ▼
             analysis workers
                   │
                   ▼
              egress proxy
                   │
                   ▼
                 Internet
```

### 4.1 Component responsibilities

#### Reverse proxy / load balancer

- TLS termination or passthrough
- request-size/timeouts
- basic HTTP hardening
- forwarding only required API paths
- access logging with sensitive-data minimization

#### API service

- public REST endpoints
- validation and rate limiting
- job enqueueing
- reading ephemeral report state
- serving temporary screenshots

#### Redis

Redis is used for:

- queue broker state
- temporary job/report JSON
- screenshot bytes if size-capped
- deduplication keys
- rate-limit/backpressure state
- short-lived cache entries

Redis is not a long-term scan-history database. Persistence/backups must not be configured in a way that accidentally creates durable scan records.

#### Worker service

Consumes analysis jobs and executes browser automation. Workers should have tightly scoped network access and no unrelated secrets.

#### Egress proxy

Mediates worker traffic to the Internet and enforces network policy independently of application logic.

---

## 5. Network segmentation

Minimum recommended segmentation:

```text
public zone
└── reverse proxy

application zone
├── API service
└── Redis/queue

sandbox zone
├── analysis workers
└── controlled egress proxy

Internet
└── target websites
```

### Required network rules

- Only the reverse proxy accepts public client traffic.
- Redis is not publicly exposed.
- Workers cannot access internal application services except required queue/result interfaces.
- Workers cannot access private networks or cloud metadata endpoints.
- Browser traffic exits only through controlled egress.
- Egress proxy cannot be bypassed merely by compromising a browser process.

---

## 6. Container image strategy

### 6.1 API image

Contains:

- Python runtime
- FastAPI application
- API dependencies
- no browser binaries
- no unnecessary secrets

### 6.2 Worker image

Contains:

- Python runtime
- worker logic
- Playwright and pinned Chromium dependencies
- minimal network tools
- non-root runtime user

Worker images require frequent updates because browser vulnerabilities evolve quickly.

### 6.3 Image requirements

- reproducible builds
- pinned dependencies
- no `.env` copied into images
- non-root execution
- vulnerability scanning in CI
- separate API and worker images to preserve least privilege

---

## 7. Configuration management

Configuration should come from environment variables or a managed secrets system.

Typical variables:

```text
APP_ENV=production
API_TITLE=Safe QR Scanner Analysis API
API_VERSION=1.0.0
REDIS_URL=...
QUEUE_NAME=url-analysis
EGRESS_PROXY_URL=...
ANALYSIS_TIMEOUT_SECONDS=30
MAX_URL_LENGTH=2048
MAX_REDIRECTS=5
REPORT_TTL_MINUTES=30
SCREENSHOT_TTL_MINUTES=30
SCREENSHOT_MAX_BYTES=...
THREAT_INTEL_PROVIDER_KEYS=...
```

### Rules

- `.env` is for local development only.
- production secrets come from a secret manager or platform-specific secret mechanism.
- worker configuration contains only what workers need.
- configuration validation fails startup when required values are missing or insecure.

---

## 8. Reverse proxy requirements

Example policy requirements:

- HTTPS only
- redirect HTTP to HTTPS where applicable
- maximum body size consistent with API specification
- proxy/read timeouts aligned with API behavior
- no unnecessary public endpoints exposed
- security headers on API responses where applicable
- avoid caching sensitive report endpoints

---

## 9. Ephemeral state and artifact deployment

### 9.1 Report state

Temporary report JSON is stored in Redis with short TTLs. A report should disappear automatically after the configured retrieval window.

### 9.2 Screenshots

For the simple MVP, screenshots can be stored as compressed, size-capped binary values in Redis with short TTLs.

Requirements:

- maximum screenshot byte size configured
- TTL enforced
- random analysis IDs
- no public direct Redis access
- memory usage monitored
- no long-term backup/persistence used to retain screenshots

### 9.3 If scale outgrows Redis

If screenshots create too much Redis memory pressure, object storage can be introduced later. That is a scaling optimization, not a change in product intent. Lifecycle expiration must still apply.

---

## 10. Queue deployment

Redis/queue requirements:

- private network only
- authentication/TLS where supported by the deployment
- memory limits and eviction policy reviewed
- queue-depth metrics exported
- persistence semantics understood and aligned with ephemeral data goals
- dead-letter or failure visibility established

The queue contains URLs/job references and should be treated as sensitive operational data even though it is temporary.

---

## 11. Worker deployment

### 11.1 MVP

One or more containers on a restricted host or network segment.

Required controls:

- non-root runtime
- resource limits
- no privileged mode
- no host-sensitive mounts
- no direct internal network access
- controlled egress only
- temporary per-job workspace cleanup

### 11.2 Higher assurance

Potential deployment progression:

1. ordinary Docker container with strict controls
2. Docker with gVisor runtime
3. dedicated sandbox nodes
4. Kata Containers or Firecracker microVMs
5. automated node replacement/patching

The exact production choice should be recorded in an architecture decision record.

---

## 12. Mobile local storage deployment considerations

The mobile app starts in standalone mode when `API_BASE_URL` is omitted. Scanning, local History, Quick Check and confirmed external handoffs can run independently of the sandbox. To opt into remote analysis, configure the API origin at build time. Run from `mobile/` on an Android emulator with the development backend running:

```bash
flutter run --dart-define=APP_ENV=development --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

The current GitHub [debug](../../.github/workflows/mobile.yml) and [tagged release](../../.github/workflows/release.yml) Android build commands omit this define, so those artifacts run standalone. Configured production endpoints require HTTPS. See [mobile build configuration](../../mobile/README.md#build-time-configuration) and [the archive backup rules](../privacy/PRIVACY.md#46-platform-backups).

---

## 13. CI/CD pipeline

Recommended stages:

### Backend

1. install locked dependencies
2. lint/format checks
3. unit tests
4. API contract tests
5. URL-policy/security regression tests
6. build API and worker images
7. scan images/dependencies
8. publish digest-pinned images
9. deploy to staging
10. run integration smoke tests
11. manual or controlled production promotion

### Mobile

Every PR requires secret scanning, Flutter formatting, analysis and non-golden tests, and the Android debug APK/AAB build. Run the [manual unsigned iOS build](../../.github/workflows/mobile-ios.yml) at final backlog closeout on the merged revision. See the [canonical commands](../specs/TECH_STACK.md#2-canonical-cli-commands).

### Deployment protections

- production deployment requires explicit approval
- secrets injected at deploy time
- no secrets in CI logs
- rollback image/tag recorded

---

## 14. Scaling model

### Initial scale

- one small API deployment, possibly one replica
- one or two workers
- low browser concurrency
- aggressive queue backpressure

### Scaling signals

- queue depth
- job wait time
- worker CPU/memory saturation
- Redis memory pressure
- browser crash/timeout rates
- egress bandwidth

### Scaling cautions

Increasing worker concurrency also increases abuse and exploit exposure. Scaling must not weaken per-job isolation. Redis memory pressure from screenshots should be handled through lower TTLs, smaller screenshots, fewer concurrent jobs, or a deliberate object-storage migration.

---

## 15. Backup and recovery posture

Because the product is intentionally ephemeral:

- there is no user database to back up
- scan reports and screenshots should not be preserved through long-term backups
- queue/job state is disposable
- infrastructure configuration and container images should be reproducible

Recovery should focus on redeploying clean infrastructure rather than restoring scan data.

If Redis persistence is enabled for queue reliability, its retention implications must be reviewed so it does not become accidental scan-history storage.

---

## 16. Production readiness checklist

- [ ] HTTPS configured through reverse proxy.
- [ ] API/worker images separate and non-root.
- [ ] `.env` excluded from image context.
- [ ] production secrets managed outside repository.
- [ ] Redis not publicly exposed.
- [ ] Redis TTLs configured for reports/screenshots.
- [ ] no PostgreSQL or durable user database deployed.
- [ ] no server-side scan-history mechanism deployed.
- [ ] worker egress passes through enforced proxy/network controls.
- [ ] internal/private/metadata ranges blocked at network layer.
- [ ] resource limits configured for workers.
- [ ] browser workspaces cleaned after jobs.
- [ ] staging smoke tests pass.
- [ ] rollback procedure defined.
- [ ] incident-response contacts/owners assigned.

---

## 17. Deployment open questions

1. Which cloud/provider or VM environment will host the first deployment?
2. Will Redis be managed or self-hosted?
3. What exact report/screenshot TTL should be used?
4. Are Redis memory limits sufficient for screenshot volume?
5. What egress proxy technology is easiest to enforce in the chosen environment?
6. Can workers run under gVisor or a stronger runtime in the chosen environment?
7. How will browser images be patched and redeployed regularly?
8. Who owns production abuse and security alert response?

---

## Addendum: implemented deployment topology and CI/CD

```mermaid
flowchart TD
    subgraph gh[GitHub]
        TAG[v* tag push] --> REL[release workflow]
        REL --> APK[signed or unsigned APK + AAB]
        REL --> GHCR[ghcr.io api and worker images]
        REL --> NOTES[GitHub release + generated changelog]
    end
    subgraph host[Deployment host]
        COMPOSE[docker compose]
        API[api container]
        WRK[worker containers - disposable browsers]
        REDIS[(redis - internal network only)]
        PROXY[egress proxy - squid - no access logs]
    end
    GHCR --> COMPOSE
    COMPOSE --> API
    COMPOSE --> WRK
    COMPOSE --> REDIS
    COMPOSE --> PROXY
```

Operational facts verified in Phase 12:

- The stack runs with only `REDIS_PASSWORD` and `ABUSE_CH_AUTH_KEY` configured; everything
  else has working defaults (see [backend/docs/CONFIGURATION.md](../../backend/docs/CONFIGURATION.md)).
- On Docker Desktop (Windows/macOS), gVisor is unavailable; production Linux hosts should
  apply `backend/docker-compose.gvisor.yml` (ADR-0008).
- Image vulnerability scanning (Trivy) and dependency auditing (pip-audit) run in CI and
  fail the build on fixable CRITICAL/HIGH findings.
