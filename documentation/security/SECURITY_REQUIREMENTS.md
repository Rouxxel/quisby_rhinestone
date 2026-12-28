# Security Requirements

## Safe QR Scanner

**Document status:** Initial enforceable security checklist  
**Scope:** Mobile application, backend API, workers, browser sandbox, storage, deployment, dependencies, logging, operations

---

## 1. Purpose

This document translates the architecture and threat model into concrete implementation requirements. It should be used as a review checklist before beta or production exposure.

Requirements are grouped by severity:

- **Mandatory:** required before real users can scan arbitrary real-world URLs through the service
- **Important:** required for a polished beta or strongly recommended for production
- **Enhancement:** valuable hardening beyond the initial production baseline

---

## 2. Mobile security requirements

### Mandatory

- [x] Scanning a QR code never automatically opens a URL or invokes an external action.
- [x] Payload parsing/classification is side-effect free.
- [x] Deep links and custom URI schemes are never invoked automatically.
- [x] External opening requires confirmation of the validated destination. The confirmation includes relevant risk or action warnings and is invalidated if the scan changes.
- [x] Quick Check requires a user action and shows a separate confirmation for a mixed-script lookalike even after general disclosure. Quick Check applies destination policy and deadlines to its static inspection.
- [x] Sandbox analysis requires a configured API origin and an explicit user action after first-use disclosure.
- [x] Backend communication uses HTTPS outside local development.
- [x] Non-URL payloads are not submitted for remote web analysis.
- [x] Wi-Fi passwords, authenticator data, and recognized URL credentials start masked. Copying a Wi-Fi password or an eligible full link from a live scan requires separate clipboard confirmation.
- [x] Target HTML, JavaScript, and downloaded files are never rendered or executed as live content in the app.

### Important

- [x] User can disable or clear local scan history.
- [x] Data & Storage screen accurately exposes local storage usage by category.
- [x] Individual deletion removes associated SQLite rows and artifact files.
- [x] “Delete all scan/report data” clears scan history, local report copies, screenshots/artifacts, and related temporary cache.
- [x] Resetting application preferences is separate from deleting scan/report content and requires clear confirmation.
- [x] Local retention/storage-cap cleanup cannot delete data outside application-owned storage.
- [x] Android backup allowlists and the iOS exclusion hint are configured. See [platform backup evidence and limits](../privacy/PRIVACY.md#46-platform-backups).
- [x] Bulk deletion accounts for SQLite vacuuming or otherwise accurately reports database file size.
- [x] Production builds do not log full sensitive payloads or local database contents.
- [x] API responses are validated defensively before display.
- [x] Screenshots are rendered as images only, never as markup or active content.
- [x] App backgrounding/interruption does not cause repeated unintended submissions.

### Enhancement

- [ ] Evaluate lifecycle remasking and verify its effect on app-switcher images and assistive interaction before considering native capture controls. See the [screen capture assessment](../privacy/PRIVACY.md#81-mobile-screenshots-and-app-switcher-previews).
- [ ] Platform attestation such as Play Integrity/App Attest is evaluated for abuse reduction.
- [ ] Certificate/public-key pinning is evaluated carefully with operational recovery plans.
- [ ] Encrypted local history/storage is evaluated for higher-risk users, with key-management complexity explicitly considered.

---

## 3. API/control-plane requirements

### Mandatory

- [x] API validates request body schema strictly.
- [x] Maximum request body size is enforced.
- [x] Maximum URL length is enforced.
- [x] Only `http` and `https` URLs are accepted for analysis.
- [x] malformed URLs are rejected.
- [x] initial direct private/loopback/link-local/reserved destination validation exists.
- [x] redirect destinations are revalidated during worker navigation.
- [x] browsing does not occur inside the public API process/container.
- [x] analysis jobs are asynchronous and resource bounded.
- [x] queue/backpressure behavior prevents unbounded job accumulation.
- [x] production error responses do not include stack traces or internal topology.

### Important

- [x] API responses use versioned schemas.
- [x] stable machine-readable error codes are provided.
- [x] full URLs are minimized/redacted in application logs.
- [x] report and artifact identifiers are random and unguessable.
- [x] per-client and global rate limits are configured.
- [x] duplicate canonical URL analysis is deduplicated or cooled down.

### Enhancement

- [ ] signed anti-abuse challenge or mobile attestation is implemented.
- [ ] per-deployment policy controls restrict categories of prohibited analysis.

---

## 4. SSRF/network-security requirements

### Mandatory

- [x] Application logic blocks loopback addresses.
- [x] Application logic blocks RFC1918 private IPv4 ranges.
- [x] Application logic blocks link-local addresses.
- [x] Application logic blocks cloud metadata endpoints, including `169.254.169.254`.
- [x] Application logic blocks multicast/reserved/special-use ranges as appropriate.
- [x] IPv6 loopback/link-local/private forms are handled.
- [x] unusual IP representations are tested.
- [x] redirects to prohibited destinations are blocked.
- [x] redirects to unsupported schemes are blocked.
- [x] egress enforcement exists independently of application-level validation.
- [x] worker outbound traffic cannot directly access internal service subnets.
- [x] worker outbound ports are restricted to required web ports unless explicitly justified.

### Important

- [x] DNS resolution and connection behavior are designed to reduce rebinding/time-of-check gaps.
- [ ] egress policy violations are counted and alerted.
- [x] egress proxy failure causes worker failure/unknown state rather than unrestricted access.

### Enhancement

- [x] separate sandbox network namespace or dedicated worker subnet is used.
- [x] network-level deny-by-default policy is centrally managed.

---

## 5. Browser and worker isolation requirements

### Mandatory

- [x] Browser execution occurs outside the public API process/container.
- [x] every job uses a fresh browser context/profile.
- [x] browser state is destroyed after every job.
- [x] worker/browser runs as non-root.
- [x] strict maximum navigation/analysis duration exists.
- [x] memory, CPU, process-count, and response-byte limits exist.
- [x] downloaded files remain inside the sandbox.
- [x] downloads are never exposed through the client API.
- [x] workers do not possess unrelated persistent-data, cloud, or signing credentials.
- [x] no sensitive host directories are mounted into browser/worker containers.

### Important

- [x] containers run without privileged mode.
- [x] Linux capabilities are dropped where practical.
- [x] root filesystem is read-only where practical.
- [x] writable storage is limited to temporary per-job directories.
- [ ] browser/container images are patched on a defined cadence.
- [x] worker failure cannot poison subsequent jobs.

### Enhancement

- [ ] gVisor, Kata Containers, Firecracker, or equivalent stronger isolation is used.
- [ ] sandbox workers run on separate infrastructure from control-plane services.
- [ ] browser exploitation alerts trigger worker-node replacement.

---

## 6. Artifact security requirements

### Mandatory

- [x] Only approved artifact types are exposed, initially screenshots and JSON metadata.
- [x] artifacts expire automatically.
- [x] artifact access is mediated by the API or short-lived controlled URLs.
- [x] artifact storage keys are non-user-controlled and unguessable.
- [x] raw HTML/JavaScript/downloads are not client-accessible artifacts.
- [x] screenshots are served with correct content types and safe cache controls.

### Important

- [ ] artifact deletion failures are monitored.
- [x] artifact checksums or integrity metadata are stored where useful.
- [x] artifact storage permissions follow least privilege.

---

## 7. Data protection and privacy requirements

### Mandatory

- [x] Analysis requests contain only the URL needed for analysis.
- [x] No advertising or behavioral analytics receive scan contents.
- [x] Sensitive values are redacted in mobile UI by default.
- [x] report/screenshot retention is implemented and time-limited.
- [x] browser workspaces are deleted after jobs.
- [x] secrets are never written to logs.
- [x] full URLs are avoided or minimized in routine logs.

### Important

- [ ] production access to artifacts is role-restricted and auditable.
- [x] local history can be disabled/cleared.
- [x] local storage usage is visible and deletion behavior is tested.
- [x] New sensitive entries omit raw data and images. Sensitive report copies retain only minimized evidence, and legacy rows remain readable with masked previews.
- [x] Redacted exports omit raw content, stored hashes and legacy file paths. Complete exports and opted-in images require confirmation before the archive is created.
- [x] threat-intelligence provider sharing is documented and minimized.
- [x] crash reporting, if added, strips scan contents and URLs.

---

## 8. Dependency and supply-chain requirements

### Mandatory

- [x] backend dependencies are pinned in a valid UTF-8 requirements/lock file.
- [x] mobile dependencies are pinned through lockfiles.
- [x] production builds do not use unknown floating dependency versions.
- [x] unnecessary dependencies are avoided.
- [x] browser and container base images come from trusted sources.

### Important

- [x] dependency vulnerability scanning runs in CI.
- [x] newly introduced packages are reviewed for maintenance, license, and security posture.
- [x] image vulnerability scanning is performed before production deployment.
- [x] browser automation dependencies are updated regularly because web exploits evolve quickly.

---

## 9. Secrets-management requirements

### Mandatory

- [x] No production secrets are committed to the repository.
- [x] `.env` files containing real secrets are excluded from Git and Docker build contexts.
- [x] threat-intelligence keys and infrastructure credentials have least privilege.
- [x] worker environments do not receive unnecessary secrets.

### Important

- [ ] secret rotation procedure exists.
- [ ] development secrets differ from production secrets.
- [x] accidental secret exposure triggers revocation, not merely deletion from history.

---

## 10. Logging and monitoring requirements

### Mandatory

- [x] Security-relevant worker failures are visible operationally.
- [ ] queue backlog and worker health are monitored.
- [ ] policy-violation categories are measurable.
- [x] logs do not contain secrets or routine full scan payloads.
- [ ] artifact cleanup failures are visible.

### Important

- [ ] alerts exist for repeated SSRF-policy violations.
- [ ] alerts exist for unusual egress traffic volume.
- [ ] alerts exist for repeated browser crashes/timeouts.
- [ ] access to production logs is restricted.

---

## 11. Secure report-content requirements

### Mandatory

- [x] API and UI avoid absolute safety claims.
- [x] failed/incomplete analysis maps to `unknown`, not low risk.
- [x] report explanations are tied to evidence indicators.
- [x] high-risk/suspicious external-open actions require explicit warning.

### Important

- [x] report confidence is represented separately from risk where feasible.
- [x] technical details are available but not required for basic comprehension.

---

## 12. Release-readiness checklist

Before exposing the service to real users:

- [ ] All Mandatory items in this document are implemented or a documented exception exists.
- [x] SSRF regression suite passes.
- [x] artifact expiration has been tested.
- [x] worker isolation review is complete.
- [ ] privacy checklist is complete.
- [x] logging review found no routine sensitive payload leakage.
- [ ] threat model has been updated for the actual implementation.
- [ ] incident-response document has been reviewed.
- [x] abuse policy is enforceable through technical controls.
- [x] backend packaging and deployment build are reproducible.

---

## 13. Exceptions

Any deviation from a Mandatory requirement must record:

- what requirement is not met
- why the exception is necessary
- scope and duration of the exception
- compensating controls
- approval/owner
- removal or remediation date

Temporary exceptions must not silently become permanent architecture.