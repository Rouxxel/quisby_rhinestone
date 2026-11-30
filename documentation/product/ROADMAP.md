# Roadmap

## Safe QR Scanner

**Document status:** Initial implementation roadmap  
**Scope:** Product and engineering milestones from prototype through production hardening

---

## 1. Roadmap purpose

This roadmap converts the PRD and architecture into sequenced implementation milestones. It is intentionally milestone-oriented rather than date-oriented.

The roadmap prioritizes:

1. Safe scanning behavior first
2. Local payload understanding before backend integration
3. Backend/API correctness before sophisticated analysis
4. Isolation and SSRF controls before real-user exposure
5. Honest uncertainty over impressive-looking but unreliable risk claims

---

## 2. Milestone overview

| Milestone | Goal | Depends on |
|---|---|---|
| M0 — Documentation and foundation | Align product/security expectations and prepare repository structure | Existing PRD/architecture docs |
| M1 — Local scanner MVP | Scan and classify QR codes safely without backend analysis | M0 |
| M2 — Backend control-plane MVP | Accept, validate, queue, and track analysis jobs | M0 |
| M3 — Browser analysis MVP | Produce basic remote reports using isolated headless Chromium | M2 |
| M4 — Mobile/backend integration | Complete scan → analyze → report user flow | M1, M3 |
| M5 — Security hardening | SSRF, egress, artifact, abuse, and retention controls suitable for limited real use | M3 |
| M6 — Threat intelligence and scoring | Reputation enrichment and explainable scoring | M3 |
| M7 — Beta-quality product | Privacy controls, accessibility, testing, operational readiness | M4-M6 |
| M8 — Higher-assurance production | Stronger sandbox isolation, scaling, incident readiness | M7 |

---

## 3. M0 — Documentation and foundation

### Objective

Establish clear implementation constraints and a maintainable repository layout.

### Deliverables

- Product requirements document
- Architecture document
- Technology-stack document
- Threat model
- Privacy design
- API specification
- Security requirements
- Abuse policy
- Test strategy
- Architecture decision records
- Repository organized into mobile/backend/documentation areas

### Engineering tasks

- Use `backend/` as the backend folder name.
- Repair backend dependency packaging.
- Establish lint/test/build commands.
- Establish branch and CI expectations.
- Confirm mobile application identifier naming approach.

### Definition of done

- Documentation is internally consistent.
- No unresolved contradiction about the core security model.
- Team agrees that live target content is not rendered directly on-device.
- Implementation milestones are traceable to requirements.

---

## 4. M1 — Local scanner MVP

### Objective

Provide a useful offline-capable scanner that never acts automatically on QR contents.

### Mobile deliverables

- Camera scanner screen
- camera permission flow
- scan duplicate suppression
- torch control where supported
- payload parser/classifier
- result screen for each major payload type
- local URL heuristic observations
- initial local-only SQLite scan-history data layer
- Data & Storage screen foundation with basic usage/deletion visibility
- explicit user actions for copy/open externally
- no automatic invocation of any scanned content

### Payload types required

- HTTP/HTTPS URLs
- non-HTTP URI/deep link
- Wi-Fi configuration
- phone number
- SMS/message
- email
- contact card
- geographic location
- plain text
- unknown/malformed payload

### Security requirements

- Classification must be side-effect free.
- Wi-Fi passwords redacted by default.
- High-risk actions require clear warning text.
- Unknown payloads are displayed as untrusted content.

### Tests

- Unit tests for every supported payload parser.
- Widget tests for scan result actions.
- Tests proving no external launcher is invoked automatically.
- Real-device camera permission tests on Android and iOS.

### Definition of done

- User can scan and understand common QR payload types without connectivity.
- No scanned payload can trigger an external action without deliberate user input.
- Scanner is usable on at least one physical Android device and one physical iOS device.
- Local history writes are local-only and covered by database tests.
- Users can see basic local storage usage and delete stored scan data.

---

## 5. M2 — Backend control-plane MVP

### Objective

Implement a reliable API that accepts URL analysis requests and manages asynchronous jobs.

### Backend deliverables

- `POST /api/v1/analyses`
- `GET /api/v1/analyses/{id}`
- `GET /api/v1/health`
- request schema validation
- URL syntax/scheme validation
- initial network-policy validation
- job model and state transitions
- queue producer
- ephemeral job/result state with short TTLs
- structured error responses
- rate limiting and request-size limits

### Infrastructure deliverables

- Repaired dependency file encoding
- environment-driven configuration
- Docker Compose services for API, Redis/queue, and worker infrastructure; no persistent database service
- initial CI backend checks

### Security requirements

- No browsing occurs in the API process.
- private/loopback/link-local destinations rejected at initial validation layer.
- errors do not leak internal network details.
- full URLs are not unnecessarily logged.

### Tests

- API schema tests
- URL validation tests
- job creation/state tests
- initial SSRF rejection tests
- rate-limit tests

### Definition of done

- A client can create and poll an analysis job.
- Invalid and prohibited URLs are rejected consistently.
- Worker implementation can consume jobs without API redesign.

---

## 6. M3 — Browser analysis MVP

### Objective

Analyze a URL in a separate disposable browser worker and produce a useful basic report.

### Worker deliverables

- queue consumer
- isolated Playwright Chromium session
- fresh browser context/profile per job
- strict navigation timeout
- redirect capture
- final URL capture
- HTTP status capture
- TLS/certificate summary
- page title and limited visible-text capture
- screenshot capture
- download/permission/form behavior indicators
- worker cleanup and failure handling

### Security requirements

- Worker separate from API process/container.
- Browser state destroyed after every job.
- memory, CPU, process, byte, and runtime limits.
- downloads never exposed through API.
- no persistent control-plane secrets on worker beyond minimum queue/result access.
- redirect revalidation.

### Report minimum

- input URL
- final URL
- redirect list
- screenshot reference
- TLS summary
- page title
- behavior indicators
- status and error information
- preliminary risk level

### Tests

- Local benign target test
- redirect-chain target test
- unreachable target test
- download-attempt target test
- timeout target test
- private-address redirect rejection test

### Definition of done

- A URL can be analyzed end-to-end by the backend worker.
- Worker compromise surface is reduced according to documented controls.
- Failed analyses produce explicit unknown/failure states, not false safe results.

---

## 7. M4 — Mobile/backend integration

### Objective

Complete the core user journey from scan to remote report.

### Mobile deliverables

- API client
- analysis submission flow
- polling with backoff/timeout
- progress screen
- report screen
- screenshot rendering
- local report-copy persistence after backend retrieval
- local screenshot/artifact caching within configured limits
- redirect/final-destination display
- risk explanation display
- external-open confirmation flows
- offline/error states

### Integration requirements

- HTTPS configuration for deployment targets
- environment-specific API base URL handling
- schema-version tolerance
- no sensitive scan data beyond the URL sent to backend

### Tests

- mocked API unit/widget tests
- end-to-end local backend/mobile integration test
- offline behavior tests
- high-risk confirmation tests
- expired/failed/unknown report tests

### Definition of done

- User can scan a URL, request analysis, wait for completion, understand the resulting report, and revisit the locally retained report copy after backend expiration.
- No active target content executes on the mobile device.
- User can still choose to open externally only after explicit warnings.

---

## 8. M5 — Security hardening for limited real use

### Objective

Make the service safe enough for carefully limited real-world testing.

### Deliverables

- enforce egress restrictions outside application code
- block private/link-local/metadata targets at network level
- strict outbound port policy
- resource limits enforced by runtime/platform
- artifact expiration implementation
- minimized logging implementation
- queue abuse controls
- per-URL cooldown/deduplication
- abuse monitoring metrics
- secrets management review

### Required documentation alignment

- Threat-model controls implemented or explicitly deferred
- security-requirements checklist updated
- incident-response procedure reviewed

### Tests

- comprehensive SSRF regression suite
- abuse/load tests
- artifact expiration tests
- worker isolation checks
- logging review for sensitive URLs/secrets

### Definition of done

- No critical threat-model control is missing for limited real-user testing.
- Abuse attempts produce measurable, reviewable signals.
- Data retention behavior matches privacy documentation.

---

## 9. M6 — Threat intelligence and explainable scoring

### Objective

Improve report quality using external intelligence and a transparent scoring model.

### Deliverables

- threat-intelligence provider abstraction
- initial URL/domain feed integration
- caching/failure behavior
- scoring service with evidence categories
- confidence representation
- user-friendly explanation catalog
- technical detail sections

### Requirements

- Provider outages degrade confidence honestly.
- No absolute safe/unsafe claims.
- Third-party sharing implications documented in privacy materials.

### Tests

- known-malicious fixture handling
- provider timeout/outage behavior
- score reproducibility tests
- explanation quality review

### Definition of done

- Reports explain meaningful evidence rather than presenting unexplained scores.
- Users can distinguish known-bad, suspicious, no-major-indicators, and unknown outcomes.

---

## 10. M7 — Beta-quality product

### Objective

Prepare the product for a controlled beta with real users.

### Mobile deliverables

- dedicated Data & Storage screen showing total and category-level local storage usage
- local-only SQLite scan history and report persistence controls
- individual-entry, category-level, all-scan/report-content deletion, and app-reset flows
- local retention and storage-cap settings
- optional session-only mode
- accessibility audit
- error-copy refinement
- onboarding/educational copy
- app identity, icon, and naming cleanup
- real-device compatibility testing

### Backend/operations deliverables

- deployment automation
- backup/retention verification where applicable
- monitoring and alerting
- incident-response runbook
- privacy policy ready for users
- support/reporting path

### Quality requirements

- crash-free session target established
- test coverage for critical logic
- accessibility requirements verified
- onboarding comprehension tested with non-technical users

### Definition of done

- Product is understandable to non-technical users.
- operational failures are visible and recoverable.
- privacy and limitations are accurately communicated.

---

## 11. M8 — Higher-assurance production

### Objective

Improve isolation and operational maturity for broader production use.

### Candidate deliverables

- gVisor, Kata Containers, Firecracker, or dedicated sandbox nodes
- separate control-plane and sandbox-plane infrastructure
- ephemeral artifact lifecycle automation and Redis memory controls
- stronger abuse/attestation controls
- more robust scaling
- regular browser/image patching automation
- formal incident-response exercises

### Definition of done

- Sandbox compromise has minimal blast radius.
- scaling does not weaken isolation.
- operational responsibilities and incident paths are documented and tested.

---

## 12. Cross-cutting workstreams

These activities continue across milestones rather than belonging to one phase:

- dependency review and updates
- privacy review
- logging/data-minimization review
- threat-model updates
- user-copy review
- accessibility testing
- real-device testing
- security regression tests
- operational monitoring improvements

---

## 13. Recommended first implementation sequence

If implementation begins immediately, use this order:

1. Repair backend packaging and repository naming.
2. Implement local QR payload classifier and tests.
3. Implement scanner screen and platform permissions.
4. Implement type-specific result screens.
5. Implement SQLite history persistence and the Data & Storage screen foundations.
6. Implement backend URL validation and analysis-job API.
7. Implement basic worker using controlled local test pages.
8. Implement SSRF regression tests before opening worker to arbitrary URLs.
9. Implement mobile report integration and local report persistence.
10. Add backend artifact expiration and local retention/deletion enforcement.
11. Only then evaluate limited real-user testing.

---

## 14. Explicit deferrals

The following are outside the simple target product and should not block the first useful release:

- user accounts
- cloud synchronization
- WebSockets/server-sent events
- Kubernetes
- multiple browser engines
- active vulnerability scanning
- deep malware analysis
- sophisticated machine-learning detection
- public sharing/community features

---

## 15. Roadmap change control

The roadmap should be updated when:

- security requirements change
- a milestone reveals architectural infeasibility
- a dependency becomes unsuitable
- product scope expands
- local persistence, retention, or deletion commitments change
- deployment constraints become clearer

Security milestones should not be skipped merely to accelerate feature delivery.
