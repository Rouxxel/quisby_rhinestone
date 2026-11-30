# Deployment

## Safe QR Scanner

**Document status:** Initial target deployment design  
**Scope:** Development, testing, MVP production, high-assurance production evolution

---

## 1. Purpose

This document describes how Safe QR Scanner should be deployed. It is a target design rather than a record of an existing environment.

The deployment design must preserve the central security boundary: public API/control-plane services must be separated from the workers that execute untrusted browser content.

---

## 2. Environments

Recommended environments:

| Environment | Purpose |
|---|---|
| Local development | Developer iteration with controlled mock targets |
| Integration/test | Automated end-to-end and security regression testing |
| Staging | Production-like validation with no real user data or very limited test users |
| Production | Real user traffic |

Production and staging should use separate credentials, databases, object storage, and worker infrastructure. Real user scan data should not be copied into development.

---

## 3. Development deployment

### 3.1 Docker Compose topology

```text
docker-compose
├── reverse_proxy (optional in local development)
├── api
├── redis
├── postgres
├── worker
├── artifact_store or local artifact volume
└── egress_proxy (recommended once external navigation is enabled)
```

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
              │          │
              ▼          ▼
        PostgreSQL     Redis/queue
                           │
                           ▼
                     analysis workers
                           │
                           ▼
                      egress proxy
                           │
                           ▼
                         Internet

       object storage for screenshots/artifacts
```

### 4.1 Component placement

#### Reverse proxy / load balancer

Responsibilities:

- TLS termination or passthrough
- request-size/timeouts
- basic HTTP hardening
- forwarding only required API paths
- access logging with sensitive-data minimization

#### API service

Responsibilities:

- public REST endpoints
- validation and rate limiting
- metadata access
- job enqueueing
- artifact mediation

#### PostgreSQL

Stores durable job/report metadata. It should not be directly reachable from workers unless worker access is strictly required and minimized.

#### Redis

Used as queue broker and possibly short-lived cache. It should not be publicly exposed.

#### Worker service

Consumes analysis jobs and executes browser automation. Workers should have tightly scoped network access and no unrelated secrets.

#### Egress proxy

Mediates worker traffic to the Internet and enforces network policy independently of application logic.

#### Object storage

Stores screenshots/approved artifacts with lifecycle expiration.

---

## 5. Network segmentation

Minimum recommended segmentation:

```text
public zone
└── reverse proxy

application zone
├── API service
├── PostgreSQL
├── Redis
└── object-storage gateway/client access

sandbox zone
├── analysis workers
└── controlled egress proxy

Internet
└── target websites
```

### Required network rules

- Only the reverse proxy accepts public client traffic.
- PostgreSQL and Redis are not publicly exposed.
- Workers cannot directly access internal application services except required queue/result interfaces.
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
- no browser binaries unless explicitly needed for unrelated testing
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
DATABASE_URL=...
REDIS_URL=...
QUEUE_NAME=url-analysis
ARTIFACT_STORAGE_BACKEND=s3
ARTIFACT_BUCKET=...
EGRESS_PROXY_URL=...
ANALYSIS_TIMEOUT_SECONDS=30
MAX_URL_LENGTH=2048
MAX_REDIRECTS=5
ARTIFACT_TTL_MINUTES=...
REPORT_TTL_HOURS=...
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
- proxy/read timeouts shorter than or aligned with API behavior
- no unnecessary public endpoints exposed
- security headers on API responses where applicable
- avoid caching sensitive report endpoints

---

## 9. Artifact storage deployment

### Development

- local temporary directory or object-storage emulator
- cleanup script/job required

### Production

- S3-compatible object storage or cloud equivalent
- lifecycle expiration rules
- bucket/object access not publicly exposed by default
- API-mediated access or short-lived signed URLs
- random object keys
- encryption at rest through platform mechanisms

---

## 10. Database deployment

PostgreSQL recommendations:

- not publicly exposed
- TLS for service connections where supported
- least-privilege application user
- automated backups appropriate to data sensitivity
- migration mechanism before schema evolution
- retention/deletion jobs for expired records

Because data is intentionally temporary, backup policy should be reviewed carefully. Long-lived backups can undermine retention commitments if not accounted for.

---

## 11. Queue deployment

Redis/queue requirements:

- private network only
- authentication/TLS where supported by the deployment
- persistence semantics understood
- queue-depth metrics exported
- memory limits and eviction policy reviewed
- dead-letter or failure visibility established

The queue contains URLs/job references and should be treated as sensitive operational data.

---

## 12. Worker deployment

### 12.1 MVP

One or more containers on a restricted host or network segment.

Required controls:

- non-root runtime
- resource limits
- no privileged mode
- no host-sensitive mounts
- no direct internal network access
- controlled egress only
- temporary per-job workspace cleanup

### 12.2 Higher assurance

Potential deployment progression:

1. ordinary Docker container with strict controls
2. Docker with gVisor runtime
3. dedicated sandbox nodes
4. Kata Containers or Firecracker microVMs
5. automated node replacement/patching

The exact production choice should be recorded in an architecture decision record.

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
8. publish signed or digest-pinned images
9. deploy to staging
10. run integration smoke tests
11. manual or controlled production promotion

### Mobile

1. dependency resolution
2. format/analyze
3. unit/widget tests
4. Android build
5. iOS build where available
6. optional distribution to internal testers

### Deployment protections

- production deployment requires explicit approval
- secrets injected at deploy time
- no secrets in CI logs
- rollback image/tag recorded

---

## 14. Scaling model

### Initial scale

- small number of API replicas, possibly one
- one or two workers
- low browser concurrency
- aggressive queue backpressure

### Scaling signals

- queue depth
- job wait time
- worker CPU/memory saturation
- browser crash/timeout rates
- egress bandwidth
- database connection pressure

### Scaling cautions

Increasing worker concurrency also increases abuse and exploit exposure. Scaling must not weaken per-job isolation.

---

## 15. Backup and recovery

### Data requiring backup consideration

- PostgreSQL report metadata, if retained long enough to matter
- object-storage artifacts, only within intended retention period
- configuration and infrastructure definitions

### Data not requiring backup

- browser profiles
- temporary workspaces
- downloads
- transient queues, except operational debugging needs

Recovery tests should verify that restoration does not resurrect data that should have expired.

---

## 16. Production readiness checklist

- [ ] HTTPS configured through reverse proxy.
- [ ] API/worker images separate and non-root.
- [ ] `.env` excluded from image context.
- [ ] production secrets managed outside repository.
- [ ] Redis/PostgreSQL not publicly exposed.
- [ ] worker egress passes through enforced proxy/network controls.
- [ ] internal/private/metadata ranges blocked at network layer.
- [ ] object storage has lifecycle expiration.
- [ ] database retention/deletion jobs configured.
- [ ] queue/backpressure metrics available.
- [ ] resource limits configured for workers.
- [ ] staging smoke tests pass.
- [ ] rollback procedure defined.
- [ ] incident-response contacts/owners assigned.

---

## 17. Deployment open questions

1. Which cloud/provider or VM environment will host the first deployment?
2. Will PostgreSQL and Redis be managed services or self-hosted containers?
3. What object-storage service will hold screenshots?
4. What egress proxy technology is easiest to enforce in the chosen environment?
5. Can workers run under gVisor or a stronger runtime in the chosen environment?
6. How will browser images be patched and redeployed regularly?
7. Who owns production abuse and security alert response?
