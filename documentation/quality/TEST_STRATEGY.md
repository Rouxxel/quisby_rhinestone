# Test Strategy

## Safe QR Scanner

**Document status:** Initial test strategy  
**Scope:** Mobile application, backend API, analysis workers, security controls, privacy behavior, integration and release validation

---

## 1. Purpose

This document defines how Safe QR Scanner should be tested. Because the product handles hostile QR payloads and intentionally visits hostile URLs, testing must cover not only normal functionality but also security boundaries, abuse resistance, privacy behavior, and honest failure handling.

A feature is not complete merely because it works in the happy path. For this product, a feature is complete only when it also fails safely.

---

## 2. Testing objectives

1. Prove scanning never automatically invokes scanned content.
2. Prove payload classification is accurate and side-effect free.
3. Prove remote analysis cannot reach prohibited internal destinations.
4. Prove browser jobs are isolated, bounded, and cleaned up.
5. Prove reports are understandable and do not overclaim safety.
6. Prove privacy retention and redaction behavior.
7. Prove backend/mobile contracts remain compatible.
8. Prove abuse and failure states are handled gracefully.

---

## 3. Test levels

```text
Unit tests
Component/widget tests
API contract tests
Worker/integration tests
Security regression tests
End-to-end tests
Real-device tests
Operational/load tests
User-comprehension/accessibility tests
```

---

## 4. Mobile testing

### 4.1 Payload classifier unit tests

Each supported payload type requires positive and negative tests.

#### URL cases

- standard HTTPS URL
- HTTP URL
- URL with query/fragment
- internationalized/punycode domain
- IP-literal host
- unusual port
- embedded username/password
- URL shortener-like domain
- malformed URLs
- extremely long URLs

#### Non-URL cases

- Wi-Fi WPA/WEP/open configurations
- Wi-Fi payload with password
- phone number
- SMS URI with prefilled message
- email URI
- vCard/MECARD contact
- geo URI
- calendar event
- payment/cryptocurrency URI
- custom application scheme
- plain text
- empty/control-character/binary-like payloads

### Required assertions

- correct type classification
- no platform action invoked during parsing
- sensitive fields redacted where required
- malformed payloads do not crash the app
- unknown payloads remain unknown rather than being guessed as safe URLs

### 4.2 Widget tests

Test that result screens:

- display payload type clearly
- display raw or redacted content appropriately
- show correct warnings for sensitive actions
- expose copy/open actions only where appropriate
- require destination-bound confirmation for supported external opens, add risk warnings where applicable, and reject cancelled or stale approvals
- handle offline mode accurately
- display unknown/failed analysis states correctly
- expose local-history and deletion controls with accurate confirmation copy

### 4.3 Scanner behavior tests

- duplicate scan suppression
- torch toggle behavior
- permission granted flow
- permission denied flow
- permission permanently denied flow
- camera unavailable behavior
- returning to scanner after result flow
- camera and gallery input at the shared UTF-16 and UTF-8 limits, plus oversized input with no actions or QR artifacts

### 4.4 Quick Check and API-client tests

Quick Check fixtures cover the hostname consent gate when disclosure is already accepted, cancellation with zero requests, redirect-hop attribution, retained evidence on failure, fetch and controller deadlines, and manual retry. Verify that usable complete HTML can yield a low-confidence clean result with no reputation answer, incomplete evidence yields Unknown when there are no stronger findings, and suspicious or high-risk indicators retain their verdicts. History should show a failed latest completed check only when no verdict is stored.

Test standalone scan, saved scan, Quick Check report, and direct analysis routes with no configured origin. With an origin configured, test consent, offline submission, and progress only after acceptance.

Using mocked HTTP responses:

- job creation success
- validation error handling
- queued/running polling
- completed report parsing
- failed/unknown report parsing
- expired report handling
- missing screenshot handling
- timeout behavior
- malformed server response handling

### 4.5 Local persistence and storage-management tests

SQLite/repository tests must cover:

- scan-entry insertion and retrieval
- schema migrations across database versions
- minimized storage for sensitive URLs, Wi-Fi, and authenticator data, including safe legacy previews, omission of QR images and credential-derived hashes, and minimized report copies
- local report-copy insertion and association with scan entries
- artifact metadata insertion and file-path validation
- foreign-key cascading behavior
- duplicate scans and repeated analyses
- ordering/pagination of history entries
- retention cleanup by age
- screenshot/artifact storage-cap eviction
- session-only mode writes nothing to persistent history
- platform backup exclusion/inclusion configuration is present for scan database and artifact directories

Data & Storage screen tests must cover:

- total storage usage calculation
- category-level usage for database/report metadata, screenshots/artifacts, and temporary cache
- usage recalculation after deletion
- individual scan-entry deletion
- clear screenshots/artifacts action
- clear scan history action
- clear temporary cache action
- delete-all-scan-and-report-content action
- separate app-preferences reset action
- behavior when artifact files are missing or orphaned
- behavior when SQLite is unavailable/corrupted
- database-file size behavior after bulk deletion and vacuum/incremental-vacuum processing
- confirmation copy accurately describes irreversible deletion

File-system tests must verify that deletion removes both database rows and associated application-private files, and that cleanup never escapes application-owned directories.

### 4.6 Real-device testing


Required before release:

- Android camera scanning under normal/low light
- iOS camera scanning under normal/low light
- permission behavior
- screen-reader behavior
- small/large screen layouts
- app backgrounding during analysis
- network loss during analysis
- high-risk warning flow

**F-11 physical-device evidence is pending.** The user reported that the checklist appeared to pass on a Seeker running Android 16/API 36 and saw an Unknown result with a destination-unreachable message. The tested commit is unverified, and the report did not record request counts or controlled redirect attribution. The user accepted this Android observation for the current pass. No iPhone was available, and iOS runtime behavior remains unverified.

For F-11, record the exact build revision, model, OS, and fixture. Scan a synthetic lookalike QR, repeat from saved History, and check that the warning precedes contact even after general disclosure acceptance. Observe the controlled endpoint or request log to verify zero requests on cancel. At larger text sizes verify that the ASCII and Unicode labels are readable and selectable and that TalkBack or VoiceOver distinguishes the hostname evidence. Use a controlled failure or redirect to verify retained evidence or attribution to the correct hop.

---

## 5. Backend API testing

### 5.1 Schema and validation tests

Test `POST /api/v1/analyses` with:

- valid HTTPS URL
- valid HTTP URL
- unsupported schemes
- malformed URL
- empty body
- missing URL field
- URL exceeding length limit
- oversized request body
- embedded credentials
- direct IP-literal addresses
- invalid JSON

### 5.2 Job lifecycle tests

- create job returns `202`
- initial state is `queued`
- worker pickup moves state to `running`
- successful worker completion moves state to `completed`
- worker failure moves state to `failed` or retry according to policy
- expiration produces `expired` behavior
- duplicate/canonical submissions behave as designed

### 5.3 Report serialization tests

- all required fields present
- optional screenshot absent/present cases
- unknown fields tolerated by mobile client model tests
- enum values correct
- report version included
- internal worker/storage details not exposed

### 5.4 Error contract tests

- stable machine-readable error codes
- no internal network topology leaked
- no stack traces in production responses
- rate-limit responses consistent
- not-found/expired behavior does not reveal unnecessary information

---

## 6. Security regression tests

These tests are mandatory before real-user exposure.

### 6.1 SSRF and network-policy tests

Test rejection or safe handling for:

- `127.0.0.1`
- `localhost`
- IPv6 loopback `::1`
- `0.0.0.0`
- `10.0.0.0/8` examples
- `172.16.0.0/12` examples
- `192.168.0.0/16` examples
- link-local `169.254.0.0/16`
- cloud metadata `169.254.169.254`
- multicast/reserved ranges
- decimal IP representations
- octal/hex IP representations accepted by parsers
- IPv6-mapped IPv4 forms
- redirects from public URLs to private targets
- redirects to unsupported schemes
- DNS names resolving to prohibited addresses
- repeated DNS rebinding attempts where practical

### 6.2 Redirect tests

- normal single redirect
- multi-hop redirect
- cross-domain redirect
- redirect loop
- excessive redirect chain
- redirect to unsupported scheme
- redirect to prohibited IP
- redirect preserving sensitive query strings

### 6.3 Browser/worker tests

- browser closes after success
- browser closes after crash/timeout
- browser storage is not shared across jobs
- downloads remain inside sandbox
- resource limits terminate abusive pages
- worker cannot access prohibited network ranges when egress controls are active
- worker restart does not corrupt unrelated jobs

### 6.4 Artifact tests

- screenshot has correct content type
- screenshot expires correctly
- artifact IDs/paths are unguessable
- expired artifacts cannot be accessed
- raw HTML/download artifacts are not exposed
- malformed images do not crash report rendering

---

## 7. Privacy tests

### 7.1 Data minimization tests

- analysis request contains only the URL
- non-URL payloads are not sent remotely by default
- logs do not routinely contain full payloads
- telemetry does not include scan history or device identifiers
- error logs redact secrets/tokens

### 7.2 Retention tests

- jobs receive expiration timestamps
- expired screenshots become inaccessible
- cleanup task deletes artifacts
- browser workspace deletion occurs after success and failure
- local mobile history deletion removes rows, report copies, and artifact files
- Data & Storage usage is recalculated correctly after deletion
- local retention and storage-cap cleanup execute as configured

### 7.3 UI privacy tests

- Wi-Fi password hidden by default
- deliberate reveal action works
- full-link and Wi-Fi password copies require separate system clipboard confirmation bound to the live result
- first-use disclosures distinguish direct contact from configured remote analysis
- exports default to redacted text, omit stored hashes and free text, and use origins for web fields. Complete exports and opted-in images require current confirmation before creating the ZIP
- Data & Storage controls are understandable and accurately labeled

### 7.4 Device capture and app-switcher privacy

**F-09 baseline (2026-12-28).** Tested revision `39e2bd9`, debug APK, Android 14/API 34 on a disposable emulator. The Wi-Fi QR entered through the gallery picker. Foreground evidence used Android display capture via ADB. Overview evidence was read from the settled launcher task card, with the launcher controls visible, and compared with the foreground result on return.

| Check | Android evidence | iOS evidence |
| --- | --- | --- |
| Masked Wi-Fi result | Foreground capture showed mask glyphs and no QR image. Masked Overview remained unverified after the emulator stopped responding during the repeat attempt. | Source review predicts masked text and no Wi-Fi QR image. Foreground screenshot and switcher card unverified. |
| Deliberately revealed Wi-Fi result | Foreground capture and settled Overview task card showed the full synthetic password and no QR image. The password remained revealed when the card was reopened. | Source review found no lifecycle reset or scene cover. Screenshot, switcher card, and return behavior unverified. |
| Redacted URL, OTP, ordinary QR | Widget/source review covers sensitive image suppression and distinguishes revealable URLs, masked-only OTP, and available ordinary QR images. Platform capture of these fixtures was unverified. | Shared widget/source review only. Platform capture of these fixtures was unverified. |
| Assistive interaction | Reveal and Hide were verified visually. The emulator's system/app responsiveness dialogs interrupted the UI Automator check, so the accessibility tree and TalkBack speech were unverified. | Shared source shows labeled reveal/hide controls. VoiceOver focus and speech were unverified. |

**Device verification for a lifecycle or capture-control change**

1. On physical Android (including a supported version below API 33 and one at API 33 or later if evaluating an Overview control) and an iPhone on supported iOS, record revision, build, model, OS, capture method, and assistive settings. Import synthetic Wi-Fi with a password, a reserved-domain URL with a fake credential query value, a fake OTP provisioning link, and an ordinary QR. Where a snapshot is available, compare gallery and camera paths.
2. For Wi-Fi and the URL, compare masked, confirmed reveal, and manually hidden states. Use the platform screenshot shortcut and inspect the saved image. Check both text and QR pixels. OTP should remain masked with no reveal action. An available ordinary QR snapshot is the visible control case.
3. Inspect the actual Overview or App Switcher card in each state, including rapid entry and the settled card. Repeat via Home and return, device lock/unlock, notification shade or Control Center, and with the reveal dialog still open. Check that a proposed lifecycle fix never restores reveal on return, an earlier confirmation cannot disclose the value, and the secret is absent from both transition frames and settled cards.
4. With TalkBack and VoiceOver, verify navigation, focus, reveal warning, confirmation, hide, and remask with large text. The masked tree and speech should exclude the secret, and focus after a transition should land on a usable non-sensitive control. Verify that confirmed reveal remains usable and that Copy still requires its own confirmation. Inspect UI semantics separately from actual reader speech.
5. Start native recording and supported mirroring or screen sharing before reveal and again while already revealed. Inspect the recording and receiving device. Under the proposed default a focused, revealed result can appear in foreground capture. Check that ordinary results remain usable and that any evaluated native control suppresses only the intended capture surfaces and leaves assistive actions usable.

Keep only synthetic evidence and record untested capture paths explicitly. An emulator, a visual screenshot, or an unsigned iOS build cannot verify physical-device timing, hardware screenshot behavior, or screen-reader speech. See the [privacy assessment and recommended default](../privacy/PRIVACY.md#81-mobile-screenshots-and-app-switcher-previews).

---

### 7.5 Platform backup verification

The [F-08 evidence](https://github.com/Rouxxel/quisby_rhinestone/pull/29) is an Android 14/API 34 LocalTransport emulator run. Confirm that the synthetic SharedPreferences control restores and the scan database and representative files are absent before app launch. Legacy and device-transfer rules were inspected in source and packaged resources. For iOS, the evidence is Swift source review and a mocked method-channel test. See the [platform limits and pending verification](../privacy/PRIVACY.md#46-platform-backups).

## 8. Risk-scoring and report tests

### 8.1 Deterministic scoring tests

Given controlled evidence fixtures, verify:

- known threat match produces high risk
- credential form increases risk appropriately
- download attempt increases risk
- redirect-only does not automatically mean malicious
- unreachable page produces unknown/failure rather than low risk
- missing threat intelligence reduces confidence rather than pretending certainty

### 8.2 Explanation tests

- every report has at least one explanation when risk is elevated
- no report uses absolute “safe” language
- unknown results explain lack of evidence
- technical details are consistent with user-facing summary

### 8.3 Fixture pages

Create controlled test pages for:

- benign static content
- password form
- payment form
- fake login branding
- automatic download attempt
- permission prompt
- multiple redirects
- mixed redirect domains
- invalid TLS in controlled environment
- unreachable/slow page
- page with large resource usage

These fixtures should be locally controlled and never rely on real malicious sites.

---

## 9. Integration and end-to-end tests

### 9.1 Local integration environment

Use controlled local services where possible:

- mock target web server
- API service
- queue
- worker
- metadata storage
- artifact storage

Important: tests involving private-address rejection must not accidentally scan real infrastructure.

### 9.2 End-to-end happy path

1. scan or simulate scanning a test QR URL
2. classify as HTTPS
3. submit analysis
4. job becomes queued/running/completed
5. mobile displays final report
6. screenshot loads
7. user chooses close/copy/open externally explicitly

### 9.3 End-to-end adverse paths

- offline during scan
- API unavailable
- worker unavailable
- analysis timeout
- screenshot unavailable
- high-risk report
- expired report
- prohibited destination

---

## 10. Performance and load testing

Measure:

- QR detection responsiveness
- local classification latency
- API job-creation latency
- queue latency
- end-to-end analysis duration
- report render time
- screenshot load time

Load/abuse scenarios:

- many simultaneous analysis requests
- repeated same-URL submissions
- queue saturation
- large redirect chains
- resource-heavy target pages
- workers crashing repeatedly

Expected behavior under overload should be controlled backpressure, not unbounded resource consumption.

---

## 11. Accessibility and usability testing

Test with:

- screen readers
- large text settings
- high-contrast display settings
- one-handed/mobile layouts
- non-technical users

The [F-16 widget tests and renders](https://github.com/Rouxxel/quisby_rhinestone/pull/39) cover four full verdict labels at 1×, 1.2×, and 2× text scale on a 320 dp layout and check the spoken-label semantics. Physical screen-reader navigation and speech remain part of device QA.

Important comprehension checks:

- user understands scan did not automatically open anything
- user understands remote analysis means opening remotely
- user can distinguish unknown from low risk
- user understands no-major-indicators is not a guarantee
- warnings are understandable without jargon

---

## 12. CI/CD test gates

### Every pull request

- [Secret scanning](../../.github/workflows/security.yml)
- [Dart format, Flutter analyze, and the non-golden Flutter suite](../../.github/workflows/mobile.yml)
- [Android debug APK and AAB build](../../.github/workflows/mobile.yml)

The [unsigned iOS debug build](../../.github/workflows/mobile-ios.yml) runs manually once on the final merged backlog revision at closeout. A build alone cannot establish iOS runtime behavior.

### Backend pull request

- linting/type checks where configured
- unit tests
- API contract tests
- security regression tests for URL policy
- Docker build validation

### Before beta/release

- end-to-end integration test
- real-device smoke tests
- privacy retention test
- abuse/load test
- security checklist review
- user-copy review

---

## 13. Manual exploratory testing

Automated tests cannot cover all deception or usability cases. Manual testing should include:

- QR stickers in realistic physical contexts
- damaged/partially obscured QR codes
- unusual lighting and angles
- visually deceptive result screens
- copied/pasted test payloads
- app interruption/backgrounding
- low-storage or low-memory device conditions where practical

---

## 14. Test-data rules

- Do not use real malicious infrastructure as ordinary test fixtures.
- Use controlled local mocks and recorded/static examples where possible.
- Do not commit real personal QR payloads, tokens, private URLs, or screenshots.
- Synthetic test URLs should use reserved domains such as `example.com`, `example.net`, or locally controlled hostnames.

---

## 15. Definition of done for security-critical features

A security-critical feature is done only when:

- normal behavior is tested
- malicious input behavior is tested
- failure behavior is tested
- privacy/logging behavior is tested
- abuse behavior is considered
- documentation matches implementation
- regressions are covered by automated tests where practical

---

## Addendum: CI test execution (as implemented)

See the [canonical verification commands](../specs/TECH_STACK.md#2-canonical-cli-commands). On pushes to `main`, the mobile and backend workflows filter relevant paths. On pull requests the mobile and security checks run regardless of changed paths, and the backend workflow filters for backend or backend-workflow changes.

Environment notes discovered in practice:

- **Golden tests** are excluded in CI (`--exclude-tags golden`) because reference images were
  rendered with Windows fonts; they remain a local visual aid.
- **Browser integration tests** run on Ubuntu runners after relaxing the AppArmor
  user-namespace restriction (`sysctl kernel.apparmor_restrict_unprivileged_userns=0`) -
  the Chromium sandbox itself stays enabled, so CI tests the production configuration.
- Backend coverage threshold (80%) is enforced via `pyproject.toml`; mobile coverage is
  uploaded as an artifact.
