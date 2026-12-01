# Security and privacy verification — 2026-12-01

Evidence for the Phase 12 hardening walkthrough. Items left unticked in
`SECURITY_REQUIREMENTS.md` and `PRIVACY.md` are genuine open gaps listed at the end.

## Live verification performed against the running Compose stack

### SSRF — application layer

14 probe categories submitted to `POST /api/v1/analyses`: IPv4 loopback (incl. `127.1.2.3`),
cloud metadata `169.254.169.254`, RFC1918 (`10/8`, `172.16/12`, `192.168/16`), `localhost`,
`0.0.0.0`, decimal (`2130706433`) and hex (`0x7f000001`) encodings, IPv6 loopback/private,
link-local, CGNAT. All rejected with `403 destination_policy_blocked` before queueing
(later probes hit `429 rate_limit_exceeded`, which itself confirms rate limiting).

### SSRF — egress layer (independent of the application)

Direct probes through `egress-proxy:3128` from the worker network: metadata endpoint,
loopback, and all three RFC1918 ranges return **403 from Squid** while `http://example.com/`
returns **200**. From the API container the proxy is entirely unreachable — network
segmentation works: `control` (api+redis), `sandbox` internal-only (worker+redis+proxy),
`egress` (proxy only). The worker has no direct internet path; if the proxy fails, analysis
fails closed.

### Redis

- No host port mapping; connection from the host is refused.
- Unauthenticated commands inside the network get `NOAUTH Authentication required`;
  authenticated PING succeeds. Only the API and worker networks can reach it.

### Logging

A unique secret marker was submitted as a URL query parameter through a full analysis.
Occurrences in `docker compose logs` afterwards: api 0, worker 0, egress-proxy 0, redis 0.
Squid runs with `access_log none`; Redis keys are random UUIDs and threat-intel cache keys
are SHA-256 hostname hashes — no raw URLs in key names.

### Retention and cleanup

- Live Redis inspection: report and screenshot keys carry TTLs (counting down from ~25 min).
- Browser workspaces use `tempfile.TemporaryDirectory`, deleted after every job.
- Threat-intel cache keys expire (hash-keyed, no raw URLs).

### Mobile dependency tree

130 packages in `pubspec.lock` including transitive dependencies; scan for known
analytics/advertising/tracking SDKs (firebase, admob, amplitude, mixpanel, appsflyer,
adjust, sentry, datadog, …): **zero matches**.

### Android backup exclusions (emulator, API 34)

- Compiled APK manifest contains `fullBackupContent` and `dataExtractionRules` resource
  references (verified with aapt2 on the built APK, not just source).
- The rules exclude database/file/root/external domains from cloud backup **and**
  device-to-device transfer.
- App data directories (`app_flutter`, `files`) exist in the excluded private storage.
- End-to-end cloud backup cannot be exercised on an emulator without an active backup
  transport; physical-device confirmation remains open. iOS cannot be verified on Windows.

### gVisor evaluation

`runsc` is unavailable on Docker Desktop (Windows/macOS) — verified directly. Conditional
adoption for production Linux hosts is documented in
`documentation/architecture/decisions/ADR-0008-gvisor-evaluation.md` with an opt-in
`backend/docker-compose.gvisor.yml` override and a pre-production verification checklist.

## Open gaps (items deliberately left unticked)

**Pre-release blockers (Mandatory tier):**
- Queue backlog / worker-health monitoring, policy-violation metrics, artifact-cleanup
  failure visibility (SECURITY_REQUIREMENTS §10) — health endpoints exist, but there is no
  metrics/alerting pipeline yet.
- A user-facing privacy policy has not been written or reviewed (PRIVACY §15).

**Operations/deployment-dependent:**
- Secret rotation procedure; dev/prod secret separation; production log-access restriction;
  role-restricted auditable artifact access; image patching cadence.
- Real-device backup verification (physical Android + iOS).

**Enhancement tier (accepted as future work):**
- Play Integrity/App Attest, certificate pinning, encrypted local storage — not yet evaluated.
- Anti-abuse challenge; per-deployment policy controls.
- Alerting for SSRF violations, egress volume, browser crashes.
- gVisor/Kata/Firecracker in active use (ADR-0008 defines the conditional adoption path);
  separate sandbox infrastructure; exploitation-triggered worker replacement.
- Threat-model and incident-response documents predate implementation; a focused review
  pass against the built system is still outstanding.
