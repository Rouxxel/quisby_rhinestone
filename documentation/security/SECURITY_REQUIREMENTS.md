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

- [ ] Scanning a QR code never automatically opens a URL or invokes an external action.
- [ ] Payload parsing/classification is side-effect free.
- [ ] Deep links and custom URI schemes are never invoked automatically.
- [ ] External opening requires explicit user action.
- [ ] High-risk or suspicious destinations require an additional warning before external opening.
- [ ] Backend communication uses HTTPS outside local development.
- [ ] Non-URL payloads are not submitted for remote web analysis.
- [ ] Wi-Fi passwords and token-like secrets are redacted by default.
- [ ] Target HTML, JavaScript, and downloaded files are never rendered or executed as live content in the app.

### Important

- [ ] User can disable or clear local scan history.
- [ ] Data & Storage screen accurately exposes local storage usage by category.
- [ ] Individual deletion removes associated SQLite rows and artifact files.
- [ ] “Delete all scan/report data” clears scan history, local report copies, screenshots/artifacts, and related temporary cache.
- [ ] Resetting application preferences is separate from deleting scan/report content and requires clear confirmation.
- [ ] Local retention/storage-cap cleanup cannot delete data outside application-owned storage.
- [ ] Android/iOS cloud-backup inclusion or exclusion for scan history and artifacts is explicitly configured.
- [ ] Bulk deletion accounts for SQLite vacuuming or otherwise accurately reports database file size.
- [ ] Production builds do not log full sensitive payloads or local database contents.
- [ ] API responses are validated defensively before display.
- [ ] Screenshots are rendered as images only, never as markup or active content.
- [ ] App backgrounding/interruption does not cause repeated unintended submissions.

### Enhancement

- [ ] Platform attestation such as Play Integrity/App Attest is evaluated for abuse reduction.
- [ ] Certificate/public-key pinning is evaluated carefully with operational recovery plans.
- [ ] Encrypted local history/storage is evaluated for higher-risk users, with key-management complexity explicitly considered.

---

## 3. API/control-plane requirements

### Mandatory

- [ ] API validates request body schema strictly.
- [ ] Maximum request body size is enforced.
- [ ] Maximum URL length is enforced.
- [ ] Only `http` and `https` URLs are accepted for analysis.
- [ ] malformed URLs are rejected.
- [ ] initial direct private/loopback/link-local/reserved destination validation exists.
- [ ] redirect destinations are revalidated during worker navigation.
- [ ] browsing does not occur inside the public API process/container.
- [ ] analysis jobs are asynchronous and resource bounded.
- [ ] queue/backpressure behavior prevents unbounded job accumulation.
- [ ] production error responses do not include stack traces or internal topology.

### Important

- [ ] API responses use versioned schemas.
- [ ] stable machine-readable error codes are provided.
- [ ] full URLs are minimized/redacted in application logs.
- [ ] report and artifact identifiers are random and unguessable.
- [ ] per-client and global rate limits are configured.
- [ ] duplicate canonical URL analysis is deduplicated or cooled down.

### Enhancement

- [ ] signed anti-abuse challenge or mobile attestation is implemented.
- [ ] per-deployment policy controls restrict categories of prohibited analysis.

---

## 4. SSRF/network-security requirements

### Mandatory

- [ ] Application logic blocks loopback addresses.
- [ ] Application logic blocks RFC1918 private IPv4 ranges.
- [ ] Application logic blocks link-local addresses.
- [ ] Application logic blocks cloud metadata endpoints, including `169.254.169.254`.
- [ ] Application logic blocks multicast/reserved/special-use ranges as appropriate.
- [ ] IPv6 loopback/link-local/private forms are handled.
- [ ] unusual IP representations are tested.
- [ ] redirects to prohibited destinations are blocked.
- [ ] redirects to unsupported schemes are blocked.
- [ ] egress enforcement exists independently of application-level validation.
- [ ] worker outbound traffic cannot directly access internal service subnets.
- [ ] worker outbound ports are restricted to required web ports unless explicitly justified.

### Important

- [ ] DNS resolution and connection behavior are designed to reduce rebinding/time-of-check gaps.
- [ ] egress policy violations are counted and alerted.
- [ ] egress proxy failure causes worker failure/unknown state rather than unrestricted access.

### Enhancement

- [ ] separate sandbox network namespace or dedicated worker subnet is used.
- [ ] network-level deny-by-default policy is centrally managed.

---

## 5. Browser and worker isolation requirements

### Mandatory

- [ ] Browser execution occurs outside the public API process/container.
- [ ] every job uses a fresh browser context/profile.
- [ ] browser state is destroyed after every job.
- [ ] worker/browser runs as non-root.
- [ ] strict maximum navigation/analysis duration exists.
- [ ] memory, CPU, process-count, and response-byte limits exist.
- [ ] downloaded files remain inside the sandbox.
- [ ] downloads are never exposed through the client API.
- [ ] workers do not possess unrelated persistent-data, cloud, or signing credentials.
- [ ] no sensitive host directories are mounted into browser/worker containers.

### Important

- [ ] containers run without privileged mode.
- [ ] Linux capabilities are dropped where practical.
- [ ] root filesystem is read-only where practical.
- [ ] writable storage is limited to temporary per-job directories.
- [ ] browser/container images are patched on a defined cadence.
- [ ] worker failure cannot poison subsequent jobs.

### Enhancement

- [ ] gVisor, Kata Containers, Firecracker, or equivalent stronger isolation is used.
- [ ] sandbox workers run on separate infrastructure from control-plane services.
- [ ] browser exploitation alerts trigger worker-node replacement.

---

## 6. Artifact security requirements

### Mandatory

- [ ] Only approved artifact types are exposed, initially screenshots and JSON metadata.
- [ ] artifacts expire automatically.
- [ ] artifact access is mediated by the API or short-lived controlled URLs.
- [ ] artifact storage keys are non-user-controlled and unguessable.
- [ ] raw HTML/JavaScript/downloads are not client-accessible artifacts.
- [ ] screenshots are served with correct content types and safe cache controls.

### Important

- [ ] artifact deletion failures are monitored.
- [ ] artifact checksums or integrity metadata are stored where useful.
- [ ] artifact storage permissions follow least privilege.

---

## 7. Data protection and privacy requirements

### Mandatory

- [ ] Analysis requests contain only the URL needed for analysis.
- [ ] No advertising or behavioral analytics receive scan contents.
- [ ] Sensitive values are redacted in mobile UI by default.
- [ ] report/screenshot retention is implemented and time-limited.
- [ ] browser workspaces are deleted after jobs.
- [ ] secrets are never written to logs.
- [ ] full URLs are avoided or minimized in routine logs.

### Important

- [ ] production access to artifacts is role-restricted and auditable.
- [ ] local history can be disabled/cleared.
- [ ] local storage usage is visible and deletion behavior is tested.
- [ ] sensitive non-URL payloads are redacted or omitted from persistent local history according to settings.
- [ ] threat-intelligence provider sharing is documented and minimized.
- [ ] crash reporting, if added, strips scan contents and URLs.

---

## 8. Dependency and supply-chain requirements

### Mandatory

- [ ] backend dependencies are pinned in a valid UTF-8 requirements/lock file.
- [ ] mobile dependencies are pinned through lockfiles.
- [ ] production builds do not use unknown floating dependency versions.
- [ ] unnecessary dependencies are avoided.
- [ ] browser and container base images come from trusted sources.

### Important

- [ ] dependency vulnerability scanning runs in CI.
- [ ] newly introduced packages are reviewed for maintenance, license, and security posture.
- [ ] image vulnerability scanning is performed before production deployment.
- [ ] browser automation dependencies are updated regularly because web exploits evolve quickly.

---

## 9. Secrets-management requirements

### Mandatory

- [ ] No production secrets are committed to the repository.
- [ ] `.env` files containing real secrets are excluded from Git and Docker build contexts.
- [ ] threat-intelligence keys and infrastructure credentials have least privilege.
- [ ] worker environments do not receive unnecessary secrets.

### Important

- [ ] secret rotation procedure exists.
- [ ] development secrets differ from production secrets.
- [ ] accidental secret exposure triggers revocation, not merely deletion from history.

---

## 10. Logging and monitoring requirements

### Mandatory

- [ ] Security-relevant worker failures are visible operationally.
- [ ] queue backlog and worker health are monitored.
- [ ] policy-violation categories are measurable.
- [ ] logs do not contain secrets or routine full scan payloads.
- [ ] artifact cleanup failures are visible.

### Important

- [ ] alerts exist for repeated SSRF-policy violations.
- [ ] alerts exist for unusual egress traffic volume.
- [ ] alerts exist for repeated browser crashes/timeouts.
- [ ] access to production logs is restricted.

---

## 11. Secure report-content requirements

### Mandatory

- [ ] API and UI avoid absolute safety claims.
- [ ] failed/incomplete analysis maps to `unknown`, not low risk.
- [ ] report explanations are tied to evidence indicators.
- [ ] high-risk/suspicious external-open actions require explicit warning.

### Important

- [ ] report confidence is represented separately from risk where feasible.
- [ ] technical details are available but not required for basic comprehension.

---

## 12. Release-readiness checklist

Before exposing the service to real users:

- [ ] All Mandatory items in this document are implemented or a documented exception exists.
- [ ] SSRF regression suite passes.
- [ ] artifact expiration has been tested.
- [ ] worker isolation review is complete.
- [ ] privacy checklist is complete.
- [ ] logging review found no routine sensitive payload leakage.
- [ ] threat model has been updated for the actual implementation.
- [ ] incident-response document has been reviewed.
- [ ] abuse policy is enforceable through technical controls.
- [ ] backend packaging and deployment build are reproducible.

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
