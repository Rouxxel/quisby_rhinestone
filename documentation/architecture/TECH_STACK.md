# Technology Stack

## Safe QR Scanner

**Document status:** Initial recommended stack  
**Scope:** Mobile application, backend API, asynchronous analysis workers, browser sandboxing, storage, deployment, testing, observability

---

## 1. Stack-selection principles

The technology choices should optimize for:

1. **User safety** — untrusted content must be isolated from the device and control plane.
2. **Operational simplicity** — the first version should remain understandable and deployable by a small team.
3. **Cross-platform mobile support** — Android and iOS from one primary codebase where practical.
4. **Explicit trust boundaries** — API, queue, browser worker, storage, and egress control should be separable.
5. **Measured risk communication** — the system should support evidence-based reports rather than binary safe/unsafe claims.
6. **Maintainability** — use mature tools, pinned versions, automated tests, and avoid unnecessary frameworks.

---

## 2. Recommended high-level stack

| Layer | Recommended technology |
|---|---|
| Mobile application | Flutter / Dart |
| Mobile UI | Flutter Material/Material 3 components |
| QR scanning | `mobile_scanner` |
| Mobile navigation | `go_router` |
| Mobile state management | `flutter_riverpod` |
| Mobile HTTP client | `http` initially |
| Mobile structured persistence | `sqflite`/SQLite |
| Mobile file locations | `path_provider` plus Dart file APIs |
| Backend API | Python 3.12+, FastAPI, Pydantic v2 |
| API server | Uvicorn behind a production reverse proxy |
| Queue | Redis-backed Dramatiq for MVP |
| Browser automation | Playwright for Python with Chromium |
| Sandbox isolation MVP | Separate Dockerized browser worker |
| Stronger isolation path | gVisor, Kata Containers, or Firecracker |
| Ephemeral job/result state | Redis TTL keys; no durable backend database |
| Artifact storage MVP | Size-capped screenshot bytes in Redis with short TTLs; no object storage required initially |
| Threat intelligence | URLhaus first; Google Safe Browsing or other providers as optional additions |
| Reverse proxy | Caddy or nginx with TLS termination/security headers |
| Container orchestration MVP | Docker Compose |
| Production deployment path | VM-based Docker deployment initially; Kubernetes only if operationally justified |
| Testing mobile | `flutter_test`, integration tests on real devices |
| Testing backend | `pytest`, `pytest-asyncio`, API tests, policy/unit tests |
| Observability | Structured logs first; Prometheus/OpenTelemetry later |
| CI | GitHub Actions |

---

## 3. Mobile application stack

### 3.1 Flutter and Dart

**Recommendation:** Flutter stable channel, Dart 3.x.

Rationale:

- One codebase for Android and iOS
- Strong camera/plugin ecosystem
- Fast UI iteration
- Good support for custom scanner overlays and result screens
- Easier cross-platform consistency than maintaining separate native apps

The application should target real Android and iOS devices early because camera behavior cannot be fully validated in emulators.

### 3.2 UI framework

**Recommendation:** Flutter Material components / Material 3 design.

Rationale:

- Native-quality cross-platform UI
- Good accessibility support
- Simple responsive layouts
- No need for a custom design system in the MVP

The UI should avoid over-reliance on color for risk communication. Risk states need labels and icons as well as color.

### 3.3 QR scanning

**Recommendation:** `mobile_scanner`

Rationale:

- Actively designed for Flutter barcode/QR scanning
- Android implementation uses CameraX/ML Kit
- iOS implementation uses AVFoundation/Apple Vision
- Supports scan windows, camera controls, torch controls, and image analysis on supported platforms
- Better fit than implementing camera and barcode processing manually

Required platform configuration:

- Android camera permission
- iOS `NSCameraUsageDescription`
- Real-device permission-flow testing

### 3.4 State management

**Recommendation:** `flutter_riverpod`

Rationale:

- Handles asynchronous analysis states cleanly
- Reduces coupling between API logic and widgets
- Works well for scan state, queued/running/completed/failed job states, settings, and report retrieval
- Scales beyond a single screen without requiring a large architectural framework

The implementation should remain simple. Avoid introducing multiple competing state-management patterns.

### 3.5 Navigation

**Recommendation:** `go_router`

Rationale:

- Declarative route definitions
- Easier deep-link-like internal navigation structure
- Cleaner separation between scanner, result, progress, report, settings, and history screens

### 3.6 HTTP/API communication

**Recommendation:** `http` for the MVP.

Rationale:

- Only a small number of REST endpoints are needed initially
- Fewer dependencies and less complexity than a large networking abstraction
- Timeouts and errors can be wrapped in a dedicated API-client class

Consider `dio` later if the application needs advanced interceptors, upload progress, sophisticated retry behavior, or centralized request instrumentation. Encrypted SQLite/platform-backed local storage can be evaluated later for higher-risk users, but should not be added before key-management and recovery implications are understood.

### 3.7 Serialization

**Recommendation:** Explicit `fromJson`/`toJson` model methods initially.

Rationale:

- Small API surface
- Easier to understand and audit
- Avoids code-generation complexity during early product iteration

Consider `freezed` and `json_serializable` later if models become more numerous or complex.

### 3.8 Local storage

**Recommendation:**

- `shared_preferences` for settings and simple privacy preferences
- `sqflite`/SQLite for scan history, local report metadata, deletion state, and artifact metadata
- `path_provider` for application-private database, screenshot, and cache directories
- screenshots/report artifacts as files rather than large SQLite blobs
- no cloud synchronization or server-side scan history

Rationale:

- Keeps user data on-device
- Avoids account infrastructure
- Makes storage usage measurable and deletable
- SQLite provides mature querying, migrations, transactions, and indexing without introducing a backend database

### 3.9 Opening external content

Use platform URL-launching capabilities only after explicit user confirmation. The scanner/result flow must never trigger external opening automatically.

### 3.10 Dependencies to avoid initially

Avoid adding these unless a concrete need appears:

- Large architectural frameworks
- Complex dependency-injection frameworks
- WebView-based rendering of target pages
- Unvetted QR/barcode packages
- Analytics SDKs that collect scan contents or device identifiers
- Advertising SDKs

---

## 4. Backend API stack

### 4.1 Language and framework

**Recommendation:** Python 3.12+ with FastAPI and Pydantic v2.

Rationale:

- Productive REST API development
- Strong typing and validation through Pydantic
- Automatic OpenAPI documentation
- Good fit for an analysis control plane
- Python has strong support for browser automation, security tooling, and data processing

### 4.2 API server

**Recommendation:** Uvicorn for application serving, behind a reverse proxy in production.

Rationale:

- Standard FastAPI deployment model
- Simple local development
- Suitable for asynchronous request handling

Production traffic should pass through a reverse proxy or load balancer that provides:

- TLS termination or TLS passthrough
- request-size limits
- connection timeouts
- basic HTTP hardening
- access logging with sensitive-data minimization

### 4.3 Validation and schemas

**Recommendation:** Pydantic v2 models for all request/response contracts.

The schema layer should enforce:

- maximum URL length
- allowed schemes
- response-shape consistency
- enum-constrained statuses and risk levels
- explicit error responses

### 4.4 Rate limiting

**Recommendation:** Continue using SlowAPI or equivalent middleware for basic API rate limiting, but do not treat it as the full abuse-control solution.

Additional required controls:

- global and per-client analysis concurrency limits
- queue backpressure
- per-URL cooldown/deduplication
- worker concurrency limits
- response/request size caps
- monitoring for repeated policy violations

### 4.5 Configuration

**Recommendation:** Environment-driven configuration using Pydantic Settings or an equivalent explicit configuration module.

Configuration should include:

- Redis connection details
- queue names
- worker concurrency
- analysis timeouts
- artifact retention
- threat-intelligence credentials
- egress proxy settings
- environment name
- feature flags

Avoid relying on current-working-directory-relative files for runtime configuration.

---

## 5. Queue and worker stack

### 5.1 Queue technology

**Recommendation for MVP:** Redis-backed Dramatiq.

Rationale:

- Supports distributed background workers
- Simpler than a full Celery deployment
- Redis can also support short-lived caching where appropriate
- Fits the asynchronous analysis model
- Separates API processes from browser execution processes

Notes:

- Dramatiq is LGPL-licensed; confirm that this is acceptable for the project.
- Celery is a reasonable alternative if operational familiarity or its ecosystem is preferred.
- A custom queue implementation is not recommended beyond trivial prototypes.

### 5.2 Job execution model

Workers should be separate OS processes/containers from the FastAPI service.

Each analysis job should:

- run with a strict timeout
- use a fresh browser context/profile
- enforce memory, CPU, process, and network limits
- produce a structured report or structured failure
- destroy all browser state afterward

### 5.3 Worker scaling

Initial target:

- One worker process
- One browser job at a time or very low concurrency
- Queue depth monitoring

Later:

- Multiple workers
- Separate worker nodes
- per-job container/microVM isolation
- autoscaling based on queue depth

Browser jobs are resource-heavy. Scaling should be deliberate rather than simply increasing concurrency until the host becomes unstable.

---

## 6. Browser automation and sandboxing

### 6.1 Browser automation

**Recommendation:** Playwright for Python with Chromium.

Rationale:

- mature browser automation API
- supports fresh isolated browser contexts
- captures screenshots, console events, network activity, redirects, downloads, and page metadata
- supports headless Chromium
- Python API matches the backend language

Important implementation detail:

- Playwright objects are not generally thread-safe. Workers should use the appropriate sync/async execution model carefully and avoid sharing browser objects across unrelated jobs.

### 6.2 Browser choice

**Recommendation:** Chromium first.

Rationale:

- dominant browser engine for compatibility with real-world pages
- good Playwright support
- consistent headless operation

Firefox/WebKit analysis can be added later if there is a research need, but it is not necessary for the MVP.

### 6.3 MVP isolation

**Recommendation:** Dockerized worker environment with strict runtime restrictions.

Minimum container controls:

- non-root user
- dropped Linux capabilities
- no privileged mode
- read-only root filesystem where practical
- small writable temporary directory
- memory and CPU limits
- process-count limits
- no host-network mode
- no sensitive host mounts
- no unnecessary environment variables
- no persistent browser profiles

This is a useful baseline but is not the strongest possible isolation. Docker alone should not be represented as a perfect security boundary against a browser exploit.

### 6.4 Higher-assurance isolation path

For production, evaluate in order:

1. **gVisor (`runsc`)** — good compromise between deployment simplicity and stronger kernel isolation.
2. **Kata Containers** — VM-backed container isolation.
3. **Firecracker microVMs** — strong isolation and fast startup, but significantly more operational complexity.
4. **Dedicated sandbox nodes** — even if containers are used, isolate workers from control-plane infrastructure.

Recommended direction: design the worker interface so the browser runner can move from ordinary Docker to gVisor or microVMs without changing the public API.

### 6.5 Egress control

Browser-worker traffic should pass through a controlled egress layer.

Candidate technologies:

- Squid proxy with ACLs
- A small custom forward proxy
- cloud NAT/firewall rules plus explicit proxy enforcement
- network policies if deployed in Kubernetes

The egress layer should block:

- loopback addresses
- RFC1918 private ranges
- link-local ranges
- cloud metadata endpoints
- multicast/reserved ranges
- non-web ports unless explicitly required

Application-level URL validation remains necessary but is not sufficient on its own.

---

## 7. Storage stack

### 7.1 Backend persistence posture

**Recommendation:** no durable backend database for the target product.

The desired product behaves more like a simple built-in QR scanner than an account-based cloud service. It does not need user accounts, cloud scan history, or permanent reports. Backend state should exist only long enough to coordinate active analyses and return temporary reports.

### 7.2 Ephemeral job and result state

**Recommendation:** Redis TTL keys for queue state, job status, report JSON, deduplication keys, and short-lived screenshot artifacts.

Redis can be used for:

- queue broker state
- analysis job status/results while active
- canonical URL deduplication keys
- short-lived threat-intelligence cache entries
- rate-limit/backpressure state
- size-capped screenshot bytes with aggressive TTLs

Redis should not become a long-term scan-history database. Persistence and backups should not be used to retain user scan data beyond the documented temporary analysis window.

### 7.3 Mobile local storage

**Recommendation:**

- `shared_preferences` for settings and simple privacy preferences
- `sqflite`/SQLite for structured scan history and report metadata
- `path_provider` for private file locations and storage measurement
- screenshot/report artifacts as application-private files referenced by SQLite
- no cloud synchronization

The app should also support a session-only mode in which scan results are not added to persistent local history. The dedicated Data & Storage screen is part of the storage design rather than an optional operational extra.

### 7.4 Artifact storage

**Recommendation for MVP:** size-capped screenshots in Redis with short TTLs, served through the API.

Rationale:

- avoids introducing object storage solely for temporary report previews
- keeps the architecture simple
- aligns with short retention goals
- avoids storing binary report data in a durable database

Constraints:

- screenshots must be compressed and size-capped
- Redis memory must be monitored
- artifact keys must expire automatically
- raw target downloads, HTML, JavaScript, and browser state must never be exposed as artifacts

If future requirements demand longer retention, report sharing, or high screenshot volume, S3-compatible object storage can be introduced later as a deliberate architecture change.

---

## 8. Threat intelligence and security data

### 8.1 Initial source

**Recommendation:** URLhaus or a similarly focused malware URL feed as an initial source.

Rationale:

- relevant to malicious destinations
- simple domain/URL matching model
- useful baseline threat coverage

### 8.2 Additional candidate sources

Depending on licensing, quota, privacy, and operational constraints:

- Google Safe Browsing
- OpenPhish or PhishTank-style phishing feeds
- abuse.ch feeds
- VirusTotal or commercial reputation services

Provider selection must consider:

- whether submitted URLs can be shared with the provider
- API quota/cost
- terms of service
- user privacy expectations
- response latency
- whether lookup happens before or after local analysis

### 8.3 CVE/vulnerability data

The National Vulnerability Database or CVE data may be useful later, but only for carefully framed passive technology exposure indicators.

The product should not claim that a website is vulnerable solely because a version string or framework fingerprint appears present. Vulnerability labels should include confidence and evidence.

---

## 9. API/mobile contract

The API should be RESTful and versioned.

Recommended base path:

```text
/api/v1
```

Initial endpoints:

```text
POST /api/v1/analyses
GET  /api/v1/analyses/{analysisId}
GET  /api/v1/analyses/{analysisId}/screenshot
GET  /api/v1/health
```

Use JSON for metadata and a separate API endpoint for temporary screenshot binary data. Object-storage URLs are not part of the simple baseline.

API responses should include a report schema version or otherwise evolve compatibly so older mobile clients do not break when fields are added.

---

## 10. Deployment stack

### 10.1 Development

**Recommendation:** Docker Compose.

Services:

- `api`
- `redis`
- `worker`
- optional egress proxy

Compose is appropriate for local development and small demonstrations, not necessarily for high-assurance production isolation.

### 10.2 MVP production

A simple production deployment can use:

- one Linux VM or small set of VMs
- Docker/Docker Compose or equivalent process supervision
- reverse proxy with HTTPS
- API container
- worker container(s)
- Redis for queue and ephemeral job state
- separate network restrictions for worker egress

For stronger security, workers should ideally be on separate infrastructure from the API and Redis/queue services.

### 10.3 When not to use Kubernetes

Kubernetes is not required for the MVP. It adds operational complexity and does not inherently solve browser isolation. It becomes useful only if the service needs sophisticated scaling, scheduling, network policies, or multi-node operations.

---

## 11. Reverse proxy and TLS

**Recommendation:** Caddy or nginx.

Caddy advantages:

- simple configuration
- automatic HTTPS in many deployment scenarios

nginx advantages:

- widely understood
- extensive operational documentation
- fine-grained request control

Either is acceptable. The application should assume HTTPS in production and reject insecure deployment configurations.

---

## 12. Testing stack

### 12.1 Mobile tests

**Recommended tools:**

- `flutter_test` for unit/widget tests
- Flutter integration tests for critical user flows
- real-device manual/automated testing for camera behavior

Important test areas:

- payload classification
- sensitive-action warnings
- no automatic opening behavior
- report rendering
- offline behavior
- camera permission denial behavior
- high-risk external-open confirmation

### 12.2 Backend tests

**Recommended tools:**

- `pytest`
- `pytest-asyncio`
- FastAPI test client / HTTPX-based API tests
- fake or local test browser targets
- containerized integration tests where practical

Important test areas:

- URL validation
- IP-range blocking
- redirect validation
- malformed URL handling
- queue job creation
- risk scoring
- report serialization
- retention cleanup
- timeout behavior
- threat-intelligence failure behavior

### 12.3 Security tests

Include regression tests for SSRF attempts such as:

- `127.0.0.1`
- `0.0.0.0`
- `localhost`
- IPv6 loopback
- RFC1918 ranges
- link-local/cloud metadata addresses
- decimal/octal/hex IP representations
- redirects from public URLs to private destinations

---

## 13. Observability stack

### 13.1 MVP

- structured application logs
- job IDs in logs
- basic queue-depth and worker-health metrics
- simple uptime/health endpoint

### 13.2 Later

- Prometheus metrics
- OpenTelemetry tracing
- centralized log aggregation
- alerting for queue backlog, egress anomalies, and policy violations

Logs must avoid full sensitive URLs where possible and must never contain secrets.

---

## 14. CI/CD stack

**Recommendation:** GitHub Actions, assuming the repository remains on GitHub.

Recommended pipeline stages:

### Mobile

Every PR requires secret scanning, Flutter format/analyze/test, and Android debug APK and AAB builds. The unsigned debug iOS build is manual and runs at final backlog closeout. See the [canonical verification commands and workflows](../specs/TECH_STACK.md#2-canonical-cli-commands).

### Backend

- dependency installation
- formatting/linting
- type checking if adopted
- unit tests
- API integration tests
- Docker build
- dependency vulnerability scanning
- container image scanning

### Security supply chain

- Pin dependency versions.
- Review new dependencies before adoption.
- Prefer versions that have been published long enough to receive community scrutiny.
- Use lockfiles where supported.
- Do not disable repository or package-manager security controls to make builds pass.

---

## 15. Suggested backend dependency categories

The exact versions should be pinned during implementation after compatibility checks.

| Purpose | Candidate dependency |
|---|---|
| API framework | `fastapi` |
| ASGI server | `uvicorn` |
| Data validation | `pydantic`, `pydantic-settings` |
| Queue | `dramatiq[redis]` |
| Redis client | `redis` |
| Browser automation | `playwright` |
| HTTP client for controlled service calls | `httpx` |
| Rate limiting | `slowapi` or reverse-proxy/application controls |
| Testing | `pytest`, `pytest-asyncio` |
| Linting | `ruff` |
| Type checking | `mypy` or `pyright` |
| YAML/config parsing where needed | `pyyaml` using safe loading only |

Do not install broad security-scanning frameworks unless their behavior is passive and appropriate for the product scope.

---

## 16. Suggested mobile dependency categories

Exact versions should be selected and pinned during implementation.

| Purpose | Candidate package |
|---|---|
| QR scanning | `mobile_scanner` |
| Navigation | `go_router` |
| State management | `flutter_riverpod` |
| HTTP | `http` initially |
| Settings | `shared_preferences` |
| Local history/report metadata | `sqflite` |
| Private storage locations | `path_provider` |
| URL launching | `url_launcher` |
| Image selection for gallery scanning later | `image_picker` |
| Icons/UI | Built-in Material icons/components initially |

Avoid unnecessary dependencies. Every mobile dependency increases maintenance and supply-chain surface area.

---

## 17. Privacy-preserving design choices

The stack should support a privacy-first implementation:

- no advertising SDKs
- no behavioral analytics by default
- no persistent user identity requirement for basic scanning
- local scan history/report persistence only
- visible local storage usage and deletion controls
- short backend artifact retention
- careful third-party threat-intel lookup design
- minimal device metadata
- clear separation of user content and operational telemetry

If crash reporting or analytics are later introduced, scan contents and URLs must be excluded or aggressively minimized.

---

## 18. Explicitly rejected or deferred technologies

### Deferred/rejected for MVP

| Technology | Reason |
|---|---|
| In-app live WebView preview | Does not satisfy the desired isolation model |
| Kubernetes | Unnecessary operational complexity initially |
| Full malware-analysis sandbox | Too complex and outside first product scope |
| Active vulnerability scanner | Scope, legal, and safety concerns |
| User accounts | Outside the desired simple product scope |
| Cloud synchronization | Contradicts the local-only privacy model |
| WebSockets/SSE | Polling is sufficient initially |
| Blockchain/web3 integrations | Not relevant to the product goal |

### Potentially useful later

- gVisor/Kata/Firecracker
- Play Integrity/App Attest
- advanced mobile attestation
- researcher export formats
- additional browser engines
- machine-assisted phishing/page-similarity detection
- passive technology fingerprinting with confidence labels

---

## 19. Key implementation constraints

1. **Playwright browser instances must be isolated per job.**
2. **The browser worker must not share a container with the public API.**
3. **The queue must not expose untrusted jobs directly to privileged processes.**
4. **Outbound network access must be mediated and restricted.**
5. **No absolute safety claims may appear in UI copy or API fields.**
6. **Downloads are internal evidence only and must not be proxied to mobile clients.**
7. **Third-party threat-intelligence lookups must respect privacy and provider terms.**
8. **Every dependency must have a clear purpose.**

---

## 20. Recommended initial implementation stack summary

For the first practical MVP, the simplest coherent selection is:

```text
Mobile
  Flutter + Dart
  mobile_scanner
  go_router
  flutter_riverpod
  http
  shared_preferences
  sqflite
  path_provider

Backend API
  Python 3.12+
  FastAPI
  Pydantic v2
  Uvicorn
  SlowAPI/basic rate controls

Queue/worker
  Redis
  Dramatiq
  Playwright for Python
  Chromium

Storage
  Redis TTL keys for ephemeral job/report state
  size-capped screenshots in Redis with short TTLs
  local-only SQLite/sqflite on mobile
  application-private screenshot/artifact files on mobile

Isolation
  separate worker container for MVP
  gVisor or stronger runtime as production hardening
  explicit egress filtering/proxy

Deployment
  Docker Compose initially
  Caddy or nginx for HTTPS/reverse proxy
```

This stack is intentionally modest. It provides a credible path to the desired product without prematurely adopting a large distributed-systems architecture.

---

## Addendum: final pinned versions (post-implementation reference)

> **Alignment note.** The tables above record selection rationale. This section records the
> versions actually pinned and verified in CI at the end of implementation. The lockfiles
> (`mobile/pubspec.lock`, backend `pyproject.toml` exact pins) are authoritative; this table
> is a convenience snapshot.

### Mobile (Dart/Flutter, direct dependencies from pubspec.yaml, resolved versions from pubspec.lock)

| `app_settings` | 9.1.0 |
| `archive` | 4.7.1 |
| `crypto` | 3.0.8 |
| `flutter_native_splash` | 2.4.8 |
| `flutter_riverpod` | 3.5.0 |
| `go_router` | 18.1.4 |
| `http` | 1.6.0 |
| `image_picker` | 1.2.4 |
| `intl` | 0.20.3 |
| `material_ui` | 1.11.1 |
| `mobile_scanner` | 7.5.0 |
| `mocktail` | 1.0.5 |
| `path` | 1.9.1 |
| `path_provider` | 2.1.6 |
| `sdk` | ? |
| `share_plus` | 13.3.1 |
| `shared_preferences` | 2.5.6 |
| `shared_preferences_platform_interface` | 2.4.2 |
| `sqflite` | 2.4.6 |
| `sqflite_common_ffi` | 2.4.7 |
| `url_launcher` | 6.3.3 |
| `uuid` | 4.6.0 |
| `very_good_analysis` | 11.0.0 |
| `sqflite_common_ffi` (dev) | 2.4.7 |
| `very_good_analysis` (dev) | 11.0.0 |

Local persistence uses **sqflite** (the platform SQLite plugin); drift was evaluated and not adopted - see the selection rationale above. `sqlite3` appears only as a transitive dev dependency of `sqflite_common_ffi` (test harness).

### Backend (Python, from pyproject.toml pins)

| `fastapi` | see pyproject.toml |
| `uvicorn` | see pyproject.toml |
| `redis` | see pyproject.toml |
| `playwright` | see pyproject.toml |
| `pydantic` | see pyproject.toml |
| `pydantic-settings` | see pyproject.toml |
| `httpx` | see pyproject.toml |
| `pytest` | see pyproject.toml |
| `pytest-asyncio` | see pyproject.toml |
| `pytest-cov` | see pyproject.toml |
| `mypy` | see pyproject.toml |
| `ruff` | see pyproject.toml |

### Infrastructure

| Component | Pinned image/version |
|---|---|
| Redis | `redis:7-alpine` |
| API/worker base | `python:3.12-slim` |
| Egress proxy | `ubuntu/squid` |
| CI actions | commit-SHA pinned (see `.github/workflows/`) |
