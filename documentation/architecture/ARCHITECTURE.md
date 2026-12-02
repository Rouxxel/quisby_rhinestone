# Architecture

## Safe QR Scanner

**Document status:** Initial target architecture  
**Scope:** Mobile application, backend API, asynchronous analysis pipeline, sandboxed browser execution, storage, security controls

---

## 1. Architectural overview

Safe QR Scanner is composed of three primary trust zones:

1. **Mobile client** — scans and classifies QR payloads, displays reports, and never automatically acts on scanned content.
2. **API/control plane** — validates requests, creates analysis jobs, applies abuse controls, coordinates ephemeral job state, and returns sanitized results.
3. **Sandbox execution plane** — opens untrusted URLs in disposable, isolated browser environments and extracts limited evidence.

The most important boundary is between the control plane and the sandbox execution plane. The public API must never directly execute untrusted web content in its own process or container.

```mermaid
flowchart TD
    subgraph mobile[Mobile application]
        CAM[Camera scanner] --> CLS[Payload classifier] --> UI[Result and report interface]
    end
    subgraph control[API and control plane]
        API[REST API: validation, rate limiting, job creation]
        STORE[(Ephemeral job and result store - Redis, TTL-bound)]
        QUEUE[[Job queue]]
        API --> STORE
        API --> QUEUE
    end
    subgraph sandbox[Sandbox execution plane]
        W[Worker] --> BR[Disposable browser container]
        BR --> SS[screenshot]
        BR --> META[redirect TLS HTTP metadata]
        BR --> IND[behavior indicators]
        BR --> TI[threat-intelligence enrichment]
    end
    UI -->|HTTPS - URL only| API
    QUEUE --> W
    BR --> TARGET[Target URL through egress proxy]
```

*Trust zones: only the URL crosses from device to control plane; browser artifacts and downloads never leave the sandbox.*

---

## 2. Design goals

### 2.1 Security goals

- Scanning a QR code must never execute or invoke its contents on the phone.
- Untrusted active content must execute only in the sandbox execution plane.
- The API/control plane must not become a general-purpose proxy.
- Every redirect hop must be validated, not merely the initially submitted URL.
- Sandbox workers must have no access to user devices, cloud metadata services, internal networks, or persistent secrets.
- Analysis artifacts must expire automatically.

### 2.2 Product goals

- Local payload classification should be immediate.
- Remote URL analysis should normally complete within 10–30 seconds.
- The user should see understandable progress and a clear final report.
- Failure should be represented as uncertainty, never as safety.

### 2.3 Operational goals

- Analysis jobs must be horizontally scalable.
- Malicious or hung pages must not block unrelated jobs.
- Browser workers should be disposable and replaceable.
- The system should support a low-cost MVP deployment and a more strongly isolated production deployment.

---

## 3. Mobile application architecture

### 3.1 Responsibilities

The mobile client is responsible for:

- Camera access and QR detection
- Payload decoding and local classification
- Displaying raw and interpreted payload information
- Local static URL heuristics
- User consent before every external action
- Communication with the backend analysis API
- Polling or otherwise retrieving analysis status/results
- Rendering reports and screenshots safely
- Local-only scan history and report persistence using SQLite
- A dedicated Data & Storage screen showing local usage and deletion controls
- Android platform surfaces that launch the scanner: a home-screen widget (scan button) and a Quick Settings tile. Live camera preview inside a widget is architecturally impossible — RemoteViews are rendered by the launcher process and support only basic views — so both surfaces open the app instead
- iOS platform surfaces (same constraint): a WidgetKit home-screen widget and, on iOS 18+, a Control Center control (`ControlWidget`); before iOS 18 no Control Center equivalent exists. iOS widgets are timeline-rendered SwiftUI snapshots, so the no-live-camera constraint is identical. Both deep-link via the `quisbyrhinestone://` custom scheme; since the app starts on the scanner, no routing code is needed

The mobile client is not responsible for:

- Executing target web content
- Rendering untrusted HTML or JavaScript as a live page
- Determining absolute safety
- Downloading target files
- Deeply crawling websites

### 3.2 Recommended module structure

```text
lib/
├── main.dart
├── app/
│   ├── app.dart
│   ├── theme.dart
│   └── router.dart
├── core/
│   ├── api/
│   │   ├── analysis_api_client.dart
│   │   └── api_exception.dart
│   ├── models/
│   │   ├── qr_payload.dart
│   │   ├── analysis_job.dart
│   │   └── analysis_report.dart
│   ├── privacy/
│   └── utils/
├── features/
│   ├── scanner/
│   │   ├── scanner_screen.dart
│   │   └── scanner_controller.dart
│   ├── payload_result/
│   │   ├── payload_result_screen.dart
│   │   └── payload_classifier.dart
│   ├── analysis/
│   │   ├── analysis_progress_screen.dart
│   │   ├── analysis_report_screen.dart
│   │   └── analysis_controller.dart
│   ├── history/
│   │   ├── history_screen.dart
│   │   ├── history_controller.dart
│   │   └── scan_history_repository.dart
│   ├── storage_management/
│   │   ├── data_storage_screen.dart
│   │   ├── storage_usage_service.dart
│   │   └── local_data_deletion_service.dart
│   └── settings/
└── l10n/                         # when localization is added
```

This structure can remain simple for the MVP but prevents all product logic from accumulating in one widget file.

### 3.3 Payload classification pipeline

Classification should occur entirely on-device:

```mermaid
flowchart TD
    R[Raw QR string] --> T[Trim and control-character inspection]
    T --> P{Known-format parsers}
    P --> U[HTTP/HTTPS URL]
    P --> W[WIFI:]
    P --> TEL[tel:]
    P --> SMS[sms: and smsto:]
    P --> MAIL[mailto:]
    P --> GEO[geo:]
    P --> CARD[MECARD and vCard]
    P --> CAL[calendar data]
    P --> PAY[payment and deep-link URI]
    P --> UNK[unknown]
    U --> M[Structured QrPayload model]
    W --> M
    TEL --> M
    SMS --> M
    MAIL --> M
    GEO --> M
    CARD --> M
    CAL --> M
    PAY --> M
    UNK --> M
    M --> RS[Type-specific result screen]
```

*Classification is side-effect free: parsing a URI never invokes it.*

Classification must be side-effect free. Parsing a URI must not invoke it.

### 3.4 Mobile security controls

- Never call platform URL/opening APIs automatically.
- Require explicit user action for external opens.
- Require an additional warning for suspicious/high-risk results.
- Use HTTPS only for backend communication.
- Do not log full sensitive payloads in production builds.
- Store scan history and report copies only locally; no cloud synchronization is part of the target product.
- Redact Wi-Fi passwords and token-like secrets by default.
- Deletion flows must remove both SQLite rows and associated screenshot/artifact files.
- Local data usage must be measurable and visible to the user.
- Prefer platform secure storage only if future secrets or tokens are necessary.

### 3.5 API communication model

The mobile app should use a small API client abstraction rather than scattering HTTP logic across widgets.

Recommended flow:

```text
POST /api/v1/analyses
    → returns analysis id and initial state

GET /api/v1/analyses/{id}
    → poll with backoff until completed/failed/expired

GET /api/v1/analyses/{id}/screenshot
    → retrieve screenshot separately if not embedded in report response
```

Polling is sufficient for the MVP. Server-sent events or WebSockets can be considered later but are not necessary.

---

## 4. Backend control-plane architecture

### 4.1 Responsibilities

The API/control plane is responsible for:

- Accepting analysis requests
- Validating request shape, URL syntax, size, and scheme
- Applying rate limits and abuse controls
- Canonicalizing URLs where appropriate
- Creating analysis jobs
- Publishing jobs to a queue
- Storing analysis status and metadata
- Retrieving worker results
- Serving sanitized reports and screenshots
- Expiring artifacts

It must not directly browse untrusted destinations.

### 4.2 Recommended backend module structure

```text
backend/
├── main.py
├── src/
│   ├── api/
│   │   ├── routes/
│   │   │   ├── health.py
│   │   │   └── analyses.py
│   │   └── dependencies.py
│   ├── models/
│   │   ├── analysis_requests.py
│   │   ├── analysis_results.py
│   │   └── enums.py
│   ├── services/
│   │   ├── analysis_job_service.py
│   │   ├── canonical_url_service.py
│   │   ├── risk_scoring_service.py
│   │   ├── threat_intel_service.py
│   │   └── artifact_service.py
│   ├── security/
│   │   ├── url_policy.py
│   │   ├── network_policy.py
│   │   └── abuse_controls.py
│   ├── queue/
│   │   ├── producer.py
│   │   └── settings.py
│   ├── workers/
│   │   ├── analysis_worker.py
│   │   ├── browser_session.py
│   │   ├── evidence_extractor.py
│   │   └── sandbox_runner.py
│   ├── storage/
│   │   ├── metadata_store.py
│   │   └── artifact_store.py
│   └── core/
│       ├── config.py
│       └── logging.py
└── tests/
```

The exact folder naming may follow the existing `backend/` layout (for example `src/api_endpoints/` and `src/core_specs/configuration/` with its centralized JSON configuration), but the separation of concerns should remain.

### 4.3 Control-plane trust assumptions

The API server is trusted to validate requests and coordinate work, but it is not trusted as a browser execution environment. Compromise of a sandbox worker should not imply compromise of the API host, Redis/queue credentials, or unrelated infrastructure.

The worker should not need access to:

- API admin credentials
- Cloud instance metadata services
- Private service subnets
- User-device data
- Long-lived signing keys
- Persistent production data stores containing unrelated data

---

## 5. API design

### 5.1 Create analysis

```http
POST /api/v1/analyses
Content-Type: application/json
```

```json
{
  "url": "https://example.com/path"
}
```

Successful response:

```json
{
  "analysisId": "01JEXAMPLE",
  "status": "queued",
  "createdAt": "2026-11-30T12:00:00Z",
  "expiresAt": "2026-11-30T12:30:00Z"
}
```

Validation errors:

```json
{
  "detail": "Only http and https URLs are supported.",
  "code": "unsupported_url_scheme"
}
```

### 5.2 Get analysis status/result

```http
GET /api/v1/analyses/{analysisId}
```

Example completed response:

```json
{
  "analysisId": "01JEXAMPLE",
  "status": "completed",
  "inputUrl": "https://short.example/abc",
  "finalUrl": "https://destination.example/login",
  "riskScore": 72,
  "riskLevel": "high",
  "summary": "This link hides its destination through redirects and appears to request account credentials.",
  "redirects": [
    {
      "url": "https://short.example/abc",
      "status": 302
    },
    {
      "url": "https://destination.example/login",
      "status": 200
    }
  ],
  "tls": {
    "valid": true,
    "issuer": "Example CA",
    "expiresAt": "2027-01-01T00:00:00Z"
  },
  "page": {
    "title": "Sign in",
    "requestsCredentials": true,
    "requestsPaymentInformation": false
  },
  "indicators": [
    {
      "code": "redirect_chain",
      "severity": "medium",
      "message": "The link redirects before reaching its final destination."
    },
    {
      "code": "credential_form",
      "severity": "high",
      "message": "The final page appears to request account credentials."
    }
  ],
  "threatIntel": {
    "matches": [],
    "sourcesChecked": ["urlhaus"]
  },
  "screenshotUrl": "/api/v1/analyses/01JEXAMPLE/screenshot",
  "startedAt": "2026-11-30T12:00:02Z",
  "completedAt": "2026-11-30T12:00:18Z",
  "expiresAt": "2026-11-30T12:30:00Z"
}
```

### 5.3 Get screenshot

```http
GET /api/v1/analyses/{analysisId}/screenshot
```

The screenshot endpoint should return an image with strict content-type handling. It must never proxy HTML or active content from the target page.

### 5.4 Health

```http
GET /api/v1/health
```

Should expose service liveness and queue/storage availability without revealing internal topology.

### 5.5 Status values

Recommended job states:

- `queued`
- `running`
- `completed`
- `failed`
- `expired`
- `rejected`

Recommended risk levels:

- `high`
- `suspicious`
- `no_major_indicators`
- `unknown`

---

## 6. Analysis pipeline

A complete analysis should proceed as follows:

```text
1. Receive POST /analyses
2. Validate request size and URL syntax
3. Reject unsupported schemes
4. Canonicalize URL for deduplication while preserving original input
5. Perform initial network-policy validation
6. Create analysis metadata record
7. Enqueue job
8. Worker claims job
9. Worker creates isolated browser session
10. Browser navigation begins
11. Every redirect is observed and validated
12. Evidence collection runs until completion, timeout, or policy violation
13. Worker extracts passive evidence
14. Threat-intelligence enrichment runs
15. Risk scoring service combines indicators
16. Report metadata and screenshot reference are stored
17. Sandbox/browser state is destroyed
18. API serves sanitized result to client
19. Artifacts expire after configured retention period
```

### 6.1 Evidence categories

Evidence should be grouped into clear categories:

#### Destination evidence

- Original host
- Final host
- Redirect count
- Cross-domain redirects
- URL shortener use
- IP-literal host
- unusual port
- embedded credentials
- internationalized/punycode domain

#### Transport evidence

- HTTPS versus HTTP
- certificate validity
- certificate expiration
- issuer summary
- mixed-content indicators where detectable

#### Page-behavior evidence

- credential/password form fields
- payment card fields
- one-time-password fields
- download attempts
- permission prompts
- popups/redirect loops
- obfuscated scripts
- hidden iframes
- clipboard or notification abuse where detectable

#### Reputation evidence

- malicious URL match
- malicious domain match
- phishing feed match
- malware-hosting feed match
- recently observed malicious campaign indicators

#### Content evidence

- page title
- limited visible text summary
- screenshot
- branding inconsistency signals, if implementable without overclaiming

---

## 7. Sandbox execution plane

### 7.1 MVP isolation model

The MVP should use a separate worker process that launches disposable browser instances, preferably inside containers.

Minimum isolation properties:

- Fresh browser profile per job
- No cookies or browser storage reused across jobs
- Browser runs as a non-root user
- Browser process has strict CPU, memory, process count, and runtime limits
- Temporary filesystem is destroyed after each job
- Downloads remain inside the sandbox and are never sent to clients
- No host-sensitive paths are mounted into the browser container
- No cloud metadata or internal network access
- Browser outbound traffic passes through controlled egress

### 7.2 Stronger production isolation model

For production, browser execution should ideally be isolated using one or more of:

- gVisor (`runsc`)
- Kata Containers
- Firecracker microVMs
- Separate worker nodes with no access to control-plane secrets
- Mandatory egress proxying
- Read-only root filesystems
- Seccomp/AppArmor/SELinux profiles
- Dropped Linux capabilities

The system should treat browser compromise as a plausible event. Isolation should assume that malicious JavaScript or a browser exploit may achieve code execution inside the sandbox and then attempt lateral movement.

### 7.3 Worker lifecycle

```mermaid
flowchart TD
    J[Receive job] --> W[Create per-job temporary workspace]
    W --> BR[Start isolated browser and context]
    BR --> N[Navigate with strict timeout]
    N --> C[Capture evidence]
    C --> CL[Close browser]
    CL --> D[Destroy profile workspace container]
    D --> R[Store sanitized result]
```

Workers should be restartable. If a worker dies, the job should become `failed` or be retried only if the retry cannot amplify abuse.

### 7.4 Artifact policy

Allowed artifacts:

- PNG/JPEG screenshot
- JSON metadata
- limited visible-text summary
- redirect/HTTP/TLS records

Disallowed artifacts:

- Executables or downloaded files
- Raw HTML as a client-renderable document
- Active JavaScript
- Browser cookies/storage state
- Arbitrary media files from the target site

Downloads may be counted and fingerprinted internally, but they should not be exposed through the client API in the MVP.

---

## 8. SSRF and network-policy architecture

Server-side request forgery protection is essential because users supply arbitrary URLs.

### 8.1 Initial validation

The control plane should reject:

- Non-HTTP(S) schemes
- Empty or malformed hostnames
- URLs containing embedded credentials
- excessively long URLs
- hostnames that cannot be normalized
- direct references to loopback, private, link-local, multicast, or otherwise non-public addresses

### 8.2 DNS and redirect validation

Validation must occur throughout navigation, not only before queueing.

Threats to account for:

- DNS records resolving to private or loopback addresses
- redirect chains that eventually target internal infrastructure
- DNS rebinding and time-of-check/time-of-use gaps
- IPv6 forms and unusual IP encodings
- redirects to non-HTTP(S) schemes
- redirects to cloud metadata endpoints

### 8.3 Egress enforcement

DNS/IP validation in application code is not sufficient by itself. Outbound traffic from browser workers should pass through an egress control layer.

Recommended controls:

- Force all worker web traffic through an egress proxy
- Block private, loopback, link-local, and metadata IP ranges at the network layer
- Deny direct worker access to internal service subnets
- Rate-limit outbound requests per job
- Cap total response bytes and analysis duration
- Consider allowing only TCP ports 80 and 443 for target navigation

The egress proxy is part of the security boundary and should not run inside the untrusted browser container.

---

## 9. Data architecture

The target product is intentionally simple and privacy-preserving. It does not require user accounts, cloud synchronization, or a durable backend database. The backend needs only enough state to coordinate active analyses and return results before expiration. Persistence may exist on the mobile device itself, but only as local-only, user-controlled scan history/report data.

### 9.1 Ephemeral analysis state

Analysis job state is stored temporarily in Redis or an equivalent short-lived store shared by the API and worker.

Example logical record:

```text
analysis:{id}
├── status
├── input_url
├── canonical_url_hash
├── final_url
├── risk_score
├── risk_level
├── confidence
├── summary
├── created_at
├── started_at
├── completed_at
├── expires_at
├── error_code
└── report_version
```

Recommended implementation keys:

```text
analysis:{id}:report       JSON report/state, short TTL
analysis:{id}:screenshot   capped PNG/JPEG bytes, short TTL
analysis:{id}:lock         optional worker ownership/heartbeat lock
url:{canonical_hash}:job   optional short-lived deduplication key
```

These records are operational analysis state, not a user database.

### 9.2 Evidence representation

Evidence can remain embedded inside the report JSON because reports are small and temporary:

```text
report
├── redirects[]
├── indicators[]
├── threat_intel
├── tls
└── page
```

There is no need for relational tables in the MVP. Structured report schemas are still validated before being returned to clients.

### 9.3 Screenshot artifacts

For the simple MVP, screenshots may be stored as size-capped binary values in Redis with short TTLs and served through the API. This avoids introducing object storage or a database solely for temporary report previews.

Constraints:

- screenshots must be compressed and size-capped
- TTL must be short
- Redis memory usage must be monitored
- screenshots remain inaccessible after expiry
- downloaded files and raw HTML are never stored as client-accessible artifacts

If screenshot volume or retention requirements grow, object storage can be introduced later as a deliberate architecture change.

### 9.4 Mobile local storage

The mobile app intentionally supports useful local persistence while remaining privacy-preserving. Local persistence is user-controlled and must not synchronize to the backend.

Recommended local data split:

```text
Application-private storage
├── SQLite database
│   ├── scan history entries
│   ├── local report summaries/metadata
│   └── artifact metadata and file references
├── screenshot/artifact files
│   └── compressed report screenshots or thumbnails
└── temporary cache
    └── incomplete downloads/transient API data
```

Use SQLite/`sqflite` for structured scan history and report metadata. Store screenshots as ordinary files in application-private storage rather than as large SQLite blobs; the database should store their paths, sizes, timestamps, and ownership relationships. This makes deletion, storage measurement, and backup behavior easier to reason about.

Required mobile storage behavior:

- scan entries can be deleted individually
- report artifacts can be cleared independently of basic history
- all scan/report content can be deleted from a dedicated Data & Storage screen; resetting app preferences should be a separate clearly labeled action
- deleting a history/report entry also removes associated artifact files
- storage usage is calculated across both SQLite data and artifact files
- bulk deletion should consider SQLite `VACUUM`/incremental vacuum behavior so reclaimed space is actually visible to the user
- platform backup behavior for the database/artifact directories must be explicit; sensitive local history should be excluded from cloud backups where the platform permits
- configurable retention and storage-cap policies can delete oldest nonessential data automatically
- a session-only mode remains available for users who do not want persistent local history

SQLite deletion is an application-level deletion mechanism, not a forensic guarantee. If stronger deletion semantics are needed, database vacuuming and platform-specific secure-storage behavior must be considered separately.

### 9.5 Retention

Recommended simple-product defaults:

| Data type | Retention |
|---|---|
| Active/complete analysis job state | minutes, generally no more than 30–60 minutes |
| Screenshots | minutes, generally no more than 30–60 minutes |
| Browser profiles/workspaces | deleted immediately after each job |
| Downloaded files | deleted immediately after each job |
| Backend user accounts/history | not implemented |
| Local mobile scan history/report copies | local-only SQLite/files, user-controlled retention and deletion |

Exact TTLs should be documented in the privacy policy and enforced through key expiration and cleanup logic.

---

## 10. Risk scoring architecture

Risk scoring should combine independent indicators rather than rely on one opaque score.

Example categories:

| Category | Example contribution |
|---|---|
| Threat-intelligence match | Very high |
| Credential/payment collection | High |
| Executable download attempt | High |
| Hidden redirect destination | Medium |
| IP-literal host | Medium/high |
| HTTP rather than HTTPS | Medium |
| suspicious domain structure | Low/medium |
| security-header absence | Low or informational |
| unreachable/timeout | Unknown, not safe |

### 10.1 Score versus confidence

The system should eventually distinguish:

- **Risk:** how dangerous the observed destination appears
- **Confidence:** how much trustworthy evidence was collected

A failed analysis is not low risk; it is unknown risk.

### 10.2 Explainability

Every score must be accompanied by human-readable reasons. Internal scoring details can remain private, but users should receive enough information to understand the outcome.

### 10.3 No guarantee language

The API should avoid returning fields named or valued as simply `safe`. Use `no_major_indicators` instead.

---

## 11. Threat-intelligence architecture

Threat intelligence should be implemented as an enrichment layer with source isolation.

```mermaid
flowchart TD
    U[Final URL and domain] --> T[ThreatIntelService]
    BL[URL and domain blocklist source] --> T
    PH[Phishing feed source] --> T
    MW[Malware-hosting source] --> T
    COM[Optional commercial reputation provider] --> T
    T --> N[Normalized threat matches]
```

Design requirements:

- Fail closed or degrade explicitly when sources are unavailable
- Cache negative/positive lookups briefly to reduce third-party load
- Do not send unnecessary user metadata to third parties
- Record which sources were checked and when
- Avoid presenting absence of a match as proof of legitimacy

---

## 12. Authentication and abuse control

### 12.1 MVP

For an unauthenticated mobile app API:

- IP-based rate limiting
- job concurrency limits
- per-URL cooldown/deduplication
- strict request-size limits
- queue backpressure
- abuse monitoring

An API key embedded in a mobile app is not a strong secret because it can be extracted. It may still provide lightweight abuse filtering but must not be treated as real authentication.

### 12.2 Later hardening

Potential controls:

- Play Integrity on Android
- App Attest on iOS
- short-lived signed challenge tokens
- no user accounts or history synchronization in the target product
- reputation-based rate limiting

---

## 13. Deployment architecture

### 13.1 Development

```text
docker-compose
├── api
├── redis
├── worker
└── optional egress proxy/mock target services
```

No PostgreSQL, object storage, account database, or cloud-synchronization service is required for the simple MVP.

### 13.2 MVP production

```mermaid
flowchart TD
    LB[HTTPS load balancer and reverse proxy] --> API[FastAPI service]
    API --> RQ[Redis queue and ephemeral job state]
    RQ --> W[Sandbox workers]
    W --> EG[Egress proxy]
    EG --> NET[Internet]
```

Redis is used as the queue broker and short-lived job/result store. This is acceptable because analysis data is temporary by design. Redis persistence/backups are not part of the product data model and should not be used to create long-term scan history.

### 13.3 Higher-assurance production

```mermaid
flowchart TD
    subgraph CP[Control plane infrastructure]
        APN[API nodes]
        RQ2[Redis queue with short-lived analysis state]
        TEL[Minimal operational telemetry]
    end
    subgraph SB[Separate sandbox infrastructure]
        ISO[Isolated worker nodes or microVM hosts]
        EG2[Mandatory egress proxy]
        ISO --> EG2
    end
    CP -->|jobs only - no control-plane secrets in sandbox| SB
```

*Sandbox nodes additionally: restricted network namespace and aggressive instance replacement and patching.*

If future product requirements ever demand durable reports, sharing, or synchronized history, that would be a significant privacy and architecture change requiring a new decision record rather than an incidental extension.

---

## 14. Observability

### 14.1 Metrics

Useful metrics include:

- analysis requests per minute
- queue depth
- job completion time
- timeout rate
- worker failure rate
- browser crash rate
- SSRF-policy rejection count
- redirect-count distribution
- screenshot-generation failures
- threat-intelligence lookup failures
- egress bytes per job

### 14.2 Logging

Logs should include job IDs and high-level events, but should avoid unnecessary full URLs, secrets, tokens, or payload contents.

Recommended events:

- job created
- job rejected and reason category
- job started
- navigation completed/failed
- policy violation category
- report stored
- artifact expired/deleted

### 14.3 Alerting

Alert on:

- sustained queue backlog
- repeated worker compromise/crash indicators
- unusual egress volume
- high SSRF rejection volume
- repeated attempts to reach internal IP ranges
- threat-intelligence dependency outages

---

## 15. Failure handling

| Failure | Expected behavior |
|---|---|
| Camera unavailable | Mobile app explains limitation; no analysis claim |
| No connectivity | Local classification only; remote report unavailable |
| Invalid URL scheme | Reject before queueing |
| Target unreachable | Mark analysis unknown/failed with explanation |
| DNS failure | Mark unknown/failed |
| TLS invalid | Record as an indicator; continue only according to policy |
| Redirect loop | Stop after limit; report behavior |
| Browser crash | Mark job failed/unknown; destroy worker state |
| Threat-intel unavailable | Complete partial report but reduce confidence/explain missing source |
| Screenshot failure | Return report without screenshot; do not fail entire analysis if enough evidence exists |
| Worker timeout | Terminate browser and report timeout |
| Queue overload | Return 429/503 style backpressure response |

---

## 16. Security controls summary

### Mobile

- No automatic action on scan
- Explicit confirmation for external actions
- HTTPS-only API communication
- secrets redaction
- local-only history controls

### API/control plane

- strict schema validation
- request limits
- per-client rate limits
- canonicalization and deduplication
- no browsing in API process
- no target artifact passthrough
- minimized logging

### Queue/worker

- isolated execution
- fresh browser state per job
- strict resource limits
- controlled egress
- artifact expiration
- no persistent sensitive credentials

### Infrastructure

- least-privilege networking
- regular browser/container patching
- non-root execution
- hardened runtime profile
- separation of control and execution planes

---

## 17. Architectural constraints and honest limitations

- A mobile application cannot provide a true VM-like guarantee for web content rendered directly on the device.
- Remote sandboxing greatly reduces client exposure but cannot make malicious content safe in absolute terms.
- Automated analysis can miss phishing, scams, malware, or cloaked content.
- Attackers can serve different content to scanners than to real users.
- Passive technology fingerprinting cannot reliably prove exploitability.
- Screenshots may themselves contain offensive or deceptive visual content; they are evidence, not endorsement.
- A low risk score is not permission to trust the destination blindly.

---

## 18. Open architecture decisions

1. Should the first production worker use ordinary Docker, gVisor, or a microVM runtime?
2. What exact TTLs should apply to analysis reports and screenshots in Redis?
3. At what scale, if any, would object storage become preferable to size-capped Redis screenshot storage?
4. Which egress proxy design best fits the deployment target?
5. Should the service accept only URLs classified client-side, or should it also accept full QR payload text for server-assisted classification?
6. Should high-risk analyses preserve additional evidence for abuse investigation, and if so under what retention policy?
7. What report schema version policy should be used so mobile clients and backend can evolve independently?

## Future WebSocket transport (not implemented)

> **Status: future design.** REST polling is the only transport today; see
> [ADR-0002](decisions/ADR-0002-rest-polling-instead-of-websockets.md) for triggers.

Both sides are already structured for the addition:

- **Backend:** `AnalysisService` and `StatusPublisher` are transport-independent; REST routers
  are thin adapters. Configuration reserves `transports.websocket` (`enabled: false`,
  `/api/v1/ws`). A WebSocket layer would publish the same status lifecycle over Redis-backed
  state, with REST remaining the canonical representation and the migration fallback.
- **Mobile:** controllers and UI consume `AnalysisTransport` (`submit`, `watchStatus` as a
  `Stream`, `fetchScreenshot`). A `WebSocketTransport` would be selected in the single
  `analysisTransportProvider` without touching controllers, persistence, or screens.

Message shapes, authentication/rate-limit considerations, and reconnection behavior are
specified in [API_SPEC — Future WebSocket transport](API_SPEC.md).


## 19. Two-tier analysis architecture (implemented)

Since [ADR-0011](decisions/ADR-0011-two-tier-analysis-on-device-quick-check.md), analysis has
two tiers that share one evidence model:

**Tier 1 — on-device static quick-check** (`mobile/lib/features/quick_check/`). A plain HTTP client follows
the redirect chain and captures what a non-executing inspection can see: redirect behavior, TLS certificate
evidence, response headers, cookies, and the raw HTML document, which is inspected textually — never parsed
into a live DOM, never rendered, never executed, and no subresource is ever fetched. The SSRF destination
policy is a line-for-line Dart port of the backend's `url_policy.py` and is enforced before every
connection including every redirect hop; parity is enforced by mirroring the backend test corpus in
`test/features/quick_check/url_policy_test.dart`. Threat-intelligence lookups reuse the backend's privacy
shape: only hostnames leave the device, exact-link matching is local.

**Tier 2 — remote sandbox analysis.** Unchanged: full behavioral evidence and a screenshot.

Both tiers produce reports in the same JSON shape (the quick-check adds `tier: static_quick_check` and
`staticInspection: true`), so verdict caching, history, timelines, and export treat them uniformly. Risk
scoring is the same deterministic algorithm ported to Dart, with one structural difference: confidence can
never exceed medium in the static tier, because there is no screenshot and no behavioral evidence, and
pages can serve benign content to non-browser clients. The UI labels every quick-check report with this
limitation.
