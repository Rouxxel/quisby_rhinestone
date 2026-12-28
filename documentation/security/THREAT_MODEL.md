# Threat Model

## Safe QR Scanner

**Document status:** Initial threat model  
**Scope:** Mobile application, backend API, analysis queue, sandbox workers, artifact storage, threat-intelligence integrations, operational infrastructure

---

## 1. Purpose

This document identifies the principal security threats against Safe QR Scanner and defines the assumptions and controls that must shape implementation.

The system is unusual because it intentionally accepts untrusted input and instructs infrastructure to visit potentially hostile destinations. That creates risks beyond those of a typical mobile application or REST API:

- malicious QR payloads
- phishing and scam destinations
- hostile browser content
- server-side request forgery
- abuse of the service as a proxy or crawler
- compromise of browser workers
- exposure of sensitive scanned URLs
- false user confidence in incomplete analysis

The threat model should be reviewed whenever the architecture, deployment model, data-retention policy, or analysis capabilities change.

---

## 2. Security objectives

The system should:

1. Prevent scanned QR contents from causing automatic actions on the user's device.
2. Prevent untrusted web content from executing on the user's device.
3. Contain hostile browser content inside disposable analysis environments.
4. Prevent the analysis service from reaching internal infrastructure or cloud metadata endpoints.
5. Prevent the service from becoming an open proxy, crawler, port scanner, or file-download relay.
6. Minimize collection, logging, retention, and third-party sharing of scanned content.
7. Avoid communicating false certainty to users.
8. Preserve enough evidence to explain risk decisions without retaining unnecessary sensitive data.
9. Detect and respond to abuse and compromise.
10. Fail closed or report uncertainty when evidence is incomplete.

---

## 3. Assets

### 3.1 User assets

- Device integrity
- User credentials and accounts on other services
- payment information
- network security and privacy
- scanned QR contents
- potentially sensitive URLs and tokens
- user trust and decision-making

### 3.2 Service assets

- API availability
- analysis infrastructure integrity
- queue integrity
- confidentiality of ephemeral Redis/queue state and temporary report artifacts
- cloud account credentials
- internal network boundaries
- threat-intelligence API keys
- screenshots and report artifacts
- service reputation

### 3.3 Operational assets

- logs and audit records
- deployment credentials
- container images
- egress proxy configuration
- abuse-monitoring signals
- incident-response capability

---

## 4. Threat actors

### 4.1 Opportunistic attackers

Attackers placing malicious QR stickers or distributing QR codes that lead to phishing, scams, malware, or unwanted content.

### 4.2 Targeted attackers

Attackers attempting to compromise the analysis infrastructure because they know it will visit attacker-controlled URLs.

### 4.3 Service abusers

Users or bots attempting to use the API as a proxy, crawler, URL scanner, internal-network probe, or resource-exhaustion vector.

### 4.4 Curious or malicious insiders

People with infrastructure access who might inspect sensitive scanned URLs or artifacts beyond operational need.

### 4.5 Compromised dependencies or supply chain

Malicious or vulnerable dependencies in mobile, backend, browser, container, or threat-intelligence components.

---

## 5. Trust boundaries

### 5.1 User device to mobile application

The mobile application runs on the user's device but must treat QR input as hostile. Camera data and QR contents are untrusted input.

### 5.2 Mobile application to backend API

The API must treat all client input as untrusted. Mobile apps can be modified, API keys can be extracted, and requests can be replayed.

### 5.3 API/control plane to queue

Jobs in the queue are hostile workload descriptions. Worker behavior must not depend on trusted job content.

### 5.4 Queue/control plane to sandbox worker

The worker handles hostile content. It must have minimal privileges and no unnecessary secrets.

### 5.5 Sandbox browser to target Internet content

Target pages are fully hostile. They may attempt exploitation, cloaking, fingerprinting, redirection, downloads, or resource exhaustion.

### 5.6 Sandbox worker to internal network

The worker must not be trusted with access to private networks, internal APIs, metadata services, or control-plane secrets.

### 5.7 Backend to threat-intelligence providers

Third-party providers may receive domain or URL information. This is a privacy and confidentiality boundary as well as a dependency boundary.

### 5.8 Artifact storage to mobile client

Screenshots and reports are derived from hostile content. They are sanitized evidence but must still be treated as untrusted input by renderers.

---

## 6. Primary threats and mitigations

### 6.1 Automatic execution or invocation on the mobile device

**Threat:** Scanning a QR code automatically opens a URL, deep link, payment flow, phone action, SMS composer, Wi-Fi configuration, or external app.

**Impact:** Phishing, fraud, unwanted network exposure, malicious downloads, social engineering.

**Required mitigations:**

- Classification is side-effect free.
- No scanned payload is automatically opened or invoked.
- External actions require explicit confirmation of the canonical destination. The confirmation shows action-specific and risk warnings. Changed results invalidate previous approval.
- Wi-Fi secrets and token-like values are redacted by default.

**Priority:** Critical.

---

### 6.2 Live malicious web content on the user's device

**Threat:** The app renders or opens a hostile page directly in a WebView or browser, exposing the user device to exploits, phishing, tracking, or downloads.

**Required mitigations:**

- Use remote sandbox analysis for active web content.
- Mobile clients receive screenshots and metadata, not live HTML/JavaScript.
- Do not proxy target HTML to the client.
- Do not forward downloaded files.

**Priority:** Critical.

---

### 6.3 Server-side request forgery

**Threat:** An attacker submits URLs that cause the backend or worker to access internal services, localhost, cloud metadata endpoints, private IP ranges, or nonpublic infrastructure.

**Examples:**

- `http://127.0.0.1`
- `http://localhost`
- `http://169.254.169.254`
- private RFC1918 addresses
- IPv6 loopback/link-local forms
- decimal/octal/hex IP representations
- public URL redirecting to private infrastructure
- DNS rebinding after validation

**Required mitigations:**

- Scheme allowlist: only `http` and `https`.
- Parse and normalize hosts rigorously.
- Reject direct private/reserved/loopback/link-local/multicast addresses.
- Revalidate every redirect.
- Force worker egress through a proxy or network layer that enforces the same policy independently.
- Block nonessential outbound ports.
- Log policy-rejection categories without exposing sensitive network details.
- Add regression tests for IP encoding and redirect bypasses.

**Priority:** Critical.

---

### 6.4 Service abuse as proxy, crawler, or scanner

**Threat:** Attackers use analysis jobs to crawl websites, scan ports, fetch large files, bypass IP restrictions, or attribute malicious traffic to the service.

**Required mitigations:**

- Strict per-client and global rate limits.
- Queue backpressure and concurrency limits.
- Navigation restricted to web ports and browser-like behavior.
- Total response byte caps.
- Strict analysis duration limits.
- Deep crawling disabled.
- Download artifacts isolated and never returned.
- Per-URL cooldown/deduplication.
- Abuse detection and blocking procedures.

**Priority:** Critical.

---

### 6.5 Browser exploit and sandbox escape

**Threat:** Hostile page exploits Chromium or a browser dependency, achieves code execution inside the worker, and attempts lateral movement or data theft.

**Required mitigations:**

- Browser execution separate from API process/container.
- Non-root execution.
- fresh disposable browser profile per job.
- strict memory, CPU, process, and runtime limits.
- read-only filesystem where possible.
- dropped Linux capabilities.
- no privileged containers.
- no host-sensitive mounts.
- restricted egress.
- no control-plane secrets on workers.
- regular browser/image patching.
- production path toward gVisor, Kata Containers, Firecracker, or dedicated sandbox nodes.

**Priority:** Critical.

---

### 6.6 Sensitive URL or payload exposure

**Threat:** QR contents or URLs contain access tokens, invite links, health information, personal identifiers, or private resources. Exposure can occur through backend logs, analytics, threat-intel lookups, screenshots, long retention, device theft, unauthorized physical access, mobile malware, or backups of local application data.

**Required mitigations:**

- Submit only required URL data.
- Avoid logging full URLs whenever possible.
- Prefer canonical hashes for deduplication.
- redact query strings in long-lived telemetry.
- short retention for reports/screenshots.
- restrict internal access to artifacts.
- evaluate threat-intelligence provider privacy implications.
- no advertising or behavioral analytics.
- scan history/report persistence remains local-only.
- New sensitive entries omit raw payloads and QR images, and sensitive saved reports retain minimized evidence. Legacy storage may still contain private values. Revealed values can appear in app-switcher views and screen captures. Copying a Wi-Fi password or eligible full link requires separate clipboard confirmation.
- users can inspect local storage usage and delete individual entries, cached artifacts, or all local data.
- local retention and storage-cap controls are available.
- SQLite/artifact deletion behavior is tested, while avoiding claims of forensic secure erasure.
- Android backup allowlists and the iOS exclusion hint limit platform backup exposure. See the [evidence and platform caveats](../privacy/PRIVACY.md#46-platform-backups).

**Priority:** Critical for privacy.

---

### 6.7 False confidence and incorrect risk communication

**Threat:** Users interpret “safe” or “low risk” as a guarantee. Attackers may use cloaking or dormant behavior to evade automated analysis.

**Required mitigations:**

- Never use absolute “safe” or “virus-free” language.
- Use `no_major_indicators` rather than `safe`.
- Include uncertainty and confidence in reports.
- Clearly explain analysis limitations.
- Treat incomplete analysis as unknown, not low risk.
- User-interface copy reviewed for misleading reassurance.

**Priority:** High.

---

### 6.8 Cloaking and scanner evasion

**Threat:** Attackers serve benign content to headless browsers, datacenter IP addresses, or scanner-like user agents while serving malicious content to victims.

**Required mitigations:**

- Capture browser/network/environment metadata necessary for reproducibility.
- Treat cloaking as an inherent residual risk.
- Consider multiple viewport/user-agent profiles later.
- Avoid claiming exhaustive detection.
- Record limitations in report copy.

**Priority:** High residual risk.

---

### 6.9 Malicious downloads

**Threat:** Target pages attempt to download executables, archives, scripts, or documents.

**Required mitigations:**

- Capture download events and file metadata.
- Keep downloads inside sandbox.
- never return downloads to mobile clients.
- delete artifacts with browser workspace.
- optionally hash or scan internally in later phases.

**Priority:** High.

---

### 6.10 Redirect-based deception

**Threat:** URL shorteners or redirect chains hide final phishing/malware destinations.

**Required mitigations:**

- Follow a bounded redirect chain.
- expose every hop in the report.
- validate each hop.
- stop on redirect loops or excessive redirects.
- distinguish hidden destination from inherently malicious behavior.

**Priority:** High.

---

### 6.11 Credential/payment phishing

**Threat:** Final pages imitate legitimate services and request credentials, payment details, MFA codes, or personal information.

**Required mitigations:**

- Detect password/payment/OTP-like form fields.
- capture screenshot and visible-text evidence.
- include plain-language warning.
- encourage users to verify services through independent trusted channels.
- avoid overclaiming impersonation unless confidence is high.

**Priority:** High.

---

### 6.12 QR sticker tampering and context mismatch

**Threat:** A malicious QR sticker is placed over a legitimate public code. Automated analysis cannot know the physical context.

**Required mitigations:**

- Warn users to inspect whether a code appears to be a sticker or replacement.
- Show destination clearly before opening.
- encourage independent verification for payments, parking, banking, and government services.

**Priority:** Medium/high; largely user-education risk.

---

### 6.13 Queue poisoning or job manipulation

**Threat:** Malformed or hostile job messages cause worker crashes, incorrect reports, resource exhaustion, or unauthorized artifact access.

**Required mitigations:**

- strict job schema validation
- signed/typed internal job contracts where practical
- worker validates jobs independently
- job IDs random and unguessable
- artifact access mediated by authorization/policy
- dead-letter handling and retry limits

**Priority:** High.

---

### 6.14 Report tampering or artifact substitution

**Threat:** A malicious worker, compromised storage account, or network attacker substitutes screenshots/results.

**Required mitigations:**

- TLS for clients
- controlled write access for workers
- object-store least privilege
- report schema validation
- integrity metadata or object versioning where justified
- separation of worker and API credentials

**Priority:** Medium/high.

---

### 6.15 Insider access to sensitive data

**Threat:** Operators or developers access scanned URLs or screenshots beyond operational need.

**Required mitigations:**

- minimize retention
- role-based access control
- audit access to production artifacts
- avoid reproducing sensitive URLs in logs
- use redacted examples in development
- operational access procedures documented

**Priority:** High privacy concern.

---

### 6.16 Dependency and supply-chain compromise

**Threat:** Vulnerable or malicious packages compromise mobile/backend behavior.

**Required mitigations:**

- pin dependencies
- use lockfiles
- prefer established maintained packages
- review new dependencies
- vulnerability scanning in CI
- browser/container patching cadence
- avoid unnecessary dependencies

**Priority:** High.

---

### 6.17 API key extraction and mobile client cloning

**Threat:** Any secret embedded in the mobile app can be extracted and reused.

**Required mitigations:**

- Do not treat embedded mobile API keys as strong authentication.
- rely on rate limits and abuse controls for anonymous MVP access.
- consider Play Integrity/App Attest later.
- design server controls assuming malicious clients.

**Priority:** Medium/high.

---

## 7. Privacy threats

### 7.1 Sensitive data in URLs

URLs may contain tokens, email addresses, reset links, document identifiers, or personal information.

### 7.2 Screenshots capturing personal content

A target page may display personalized or sensitive information if a URL contains an access token.

### 7.3 Third-party threat-intelligence sharing

Lookup providers may infer scanned destinations if full URLs are sent.

### 7.4 Logs and analytics

Operationally convenient logs can become accidental long-term stores of sensitive user activity.

### Required privacy posture

- Collect the minimum needed.
- Retain artifacts briefly.
- Avoid analytics by default.
- Treat URLs and screenshots as sensitive.
- Document third-party sharing precisely.
- Give users local-only scanning/classification where possible.

---

## 8. Abuse cases requiring explicit tests

The implementation must include regression tests for:

1. Loopback and localhost URLs.
2. RFC1918 private IPv4 ranges.
3. IPv6 loopback and link-local addresses.
4. Cloud metadata IP `169.254.169.254`.
5. Decimal, octal, hexadecimal, and mixed IP representations.
6. Public URL redirecting to private address.
7. Redirect loops and excessive redirects.
8. URLs with embedded credentials.
9. extremely long URLs.
10. unsupported schemes such as `file:`, `ftp:`, `javascript:`, and custom app schemes.
11. large-response/resource-exhaustion behavior.
12. repeated job submission abuse.
13. malformed queue messages.
14. expired artifact access attempts.
15. hostile screenshot/image handling.

---

## 9. Security assumptions

- Mobile clients may be modified or malicious.
- Target pages may attempt exploitation and evasion.
- Browser compromise is possible.
- Containers alone are not an impenetrable security boundary.
- Public API infrastructure will be scanned and abused.
- URLs and screenshots may contain sensitive personal information.
- Threat intelligence is incomplete and sometimes unavailable.
- Automated analysis cannot detect every scam or malicious page.

---

## 10. Residual risks

Even after mitigation, important residual risks remain:

- Browser zero-days may bypass isolation layers.
- Attackers may cloak content from scanners.
- Static and behavioral analysis may miss fraud or phishing.
- Users may ignore warnings.
- Physical QR sticker replacement cannot be detected from payload alone.
- Sensitive data may appear in screenshots before expiration.
- Third-party intelligence providers may have visibility into some lookups.
- A low-indicator result may still be dangerous.

The product must communicate these limitations honestly.

---

## 11. Threat-model review triggers

This document must be reviewed when:

- adding live webpage rendering to the mobile app
- adding user accounts or cloud synchronization
- adding file-download inspection or malware analysis
- changing sandbox runtime or deployment provider
- adding threat-intelligence providers
- extending retention periods
- adding analytics/crash reporting
- adding deep crawling or active scanning
- supporting authenticated destination analysis
- changing external-open behavior

---

## 12. Highest-priority control checklist

Before the first real-user deployment, all of the following must be true:

- [ ] Scanning never automatically invokes content.
- [ ] API and browser workers are separate processes/containers.
- [ ] Browser state is fresh and disposable per job.
- [ ] Workers run without control-plane secrets.
- [ ] Private/loopback/link-local/metadata destinations are blocked in application logic.
- [ ] Equivalent restrictions are enforced at egress/network level.
- [ ] Redirects are individually validated.
- [ ] Analysis has strict time, CPU, memory, process, and byte limits.
- [ ] Downloads are never sent to clients.
- [ ] URLs are minimized or redacted in logs.
- [ ] Report language avoids absolute safety claims.
- [ ] SSRF regression tests exist and pass.
- [ ] Backend data-retention behavior is implemented and documented.
- [ ] Local persistence, storage visibility, and deletion behavior are implemented and documented.

---

## Addendum: export-related threats (post-implementation review)

| Threat | Mitigation as implemented |
|---|---|
| Exported CSV opened in a spreadsheet executes a formula crafted in QR content | Formula-injection escaping: leading `=`, `+`, `-`, `@`, tab, CR are prefixed with an apostrophe (OWASP guidance) |
| Complete or image-bearing export reveals private content | Default is redacted with images off. Complete exports and any image opt-ins require confirmation that describes the profile, date range, and chosen image types. Older retained private data can be present in the complete profile. |
| Shared export persists in a third-party cloud (Drive etc.) outside app control | The export UI explains that the receiving app or provider controls the copy sent through the system share sheet. |
| Export artifacts left in temp storage | The app attempts to remove its ZIP from temporary storage when sharing returns. Export generation failures are recorded in `export_jobs`. |
| Future OAuth integration (Google Drive) token theft | Not implemented; when added, tokens must use platform secure storage and minimal scopes (`drive.file`) - recorded in ADR-0009 |

## Trust boundaries (as deployed)

```mermaid
flowchart TD
    subgraph user_device[User device - trust zone 1]
        APP[Flutter app - on-device classification]
        DB[(Local SQLite and private image files)]
    end
    subgraph server[Server - trust zone 2 - control plane]
        API[FastAPI]
        REDIS[(Redis - no host exposure)]
    end
    subgraph sandbox_zone[Sandbox - trust zone 3 - untrusted execution]
        WRK[Worker + Chromium]
    end
    INTERNET[Untrusted internet]
    APP -->|Configured sandbox - submitted URL| API
    APP -->|User-initiated Quick Check| INTERNET
    API --> REDIS
    REDIS --> WRK
    WRK -->|via egress proxy only| INTERNET
    API -.->|cannot reach proxy or internet| BLOCKED[segmentation verified]
```

*Boundary verification evidence: [VERIFICATION-2026-12-01](VERIFICATION-2026-12-01.md) -
SSRF blocked at both application and egress layers, Redis unexposed, zero URL leakage in logs.*


## Residual risk: non-browser evasion in the static tier

The on-device Quick Check fetches a bounded document through a plain web client. Pages can behave differently in a browser. The static verdict requires complete, usable HTML to show **No major warning signs**. Missing optional reputation evidence lowers confidence. Missing page evidence leads to **Unknown** unless stronger indicators support a higher verdict. The network and scoring constraints are described in the [Quick Check product requirements](../product/PRD.md#74-on-device-quick-check).

Quick Check connects directly. The website sees the user's IP address, as disclosed before the first check. A mixed-script lookalike warning can require confirmation after this disclosure. The destination policy governs the original URL, DNS results, and each followed redirect.
