# Abuse Policy

## Safe QR Scanner Analysis Service

**Document status:** Initial abuse prevention and enforcement policy  
**Scope:** Use of the mobile application, backend analysis API, worker infrastructure, and network egress

---

## 1. Purpose

Safe QR Scanner intentionally visits user-submitted URLs in a controlled environment. This capability can be abused. This document defines prohibited uses, technical enforcement expectations, detection signals, and response actions.

The policy exists to protect users, the service infrastructure, third-party websites, network operators, and the broader Internet.

---

## 2. Intended use

The service is intended to:

- inspect individual URLs obtained from QR codes
- help users understand risk before opening a destination
- produce limited, passive security evidence
- provide a screenshot and metadata report for user decision-making

The service is not intended to provide general-purpose crawling, scanning, proxying, or content-retrieval functionality.

---

## 3. Prohibited uses

Users and automated clients must not use the service to:

### 3.1 Network abuse

- scan internal or private networks
- probe localhost, loopback, link-local, or cloud metadata services
- port-scan or service-scan remote systems
- exploit server-side request forgery protections
- test whether internal infrastructure exists
- bypass network restrictions or attribution

### 3.2 Proxy or crawler abuse

- use the service as an open proxy
- retrieve content for purposes unrelated to QR safety analysis
- crawl websites broadly or recursively
- repeatedly fetch the same site to monitor changes
- use the service to circumvent robots, access controls, rate limits, geographic restrictions, or IP reputation controls
- download large files or media through analysis jobs

### 3.3 Security-testing abuse

- perform active vulnerability scanning
- brute-force authentication
- exploit target systems
- test payloads against third-party websites
- measure exploitability of remote systems
- bypass authentication or authorization boundaries

Passive observation of a page reached through normal browser navigation is within scope. Intrusive security testing is not.

### 3.4 Malicious content distribution

- use the service to distribute malware or exploit kits
- use reports to lend credibility to malicious destinations
- deliberately poison threat intelligence or reports
- host or transmit unlawful content through artifacts or report mechanisms

### 3.5 Service degradation

- intentionally exhaust queue capacity, browser workers, memory, CPU, bandwidth, or storage
- submit malformed jobs designed to crash workers
- exploit analysis timeouts or redirects to create amplification effects
- bypass rate limits or cooldowns
- automate excessive job creation beyond legitimate use

### 3.6 Privacy abuse

- submit URLs primarily to expose another person's private information
- analyze URLs containing access tokens or private resources without authorization
- use screenshots/reports to collect or redistribute sensitive personal information
- attempt to infer other users' scan activity

---

## 4. Restricted content categories

The service may refuse analysis or apply additional controls for categories such as:

- child sexual abuse material or exploitation content
- direct malware download endpoints
- credential-harvesting infrastructure already known to be malicious
- content whose analysis would create legal or safety risk
- URLs clearly designed to access private authenticated resources
- non-public network resources

Exact handling must balance user protection, legal obligations, privacy, and the value of warning users about malicious destinations.

---

## 5. Technical enforcement controls

### 5.1 Request controls

- strict request body and URL length limits
- schema validation
- supported-scheme restrictions
- per-client and global rate limits
- analysis concurrency limits
- queue backpressure
- repeated canonical URL cooldown/deduplication

### 5.2 Network controls

- block loopback/private/link-local/metadata destinations
- enforce restrictions independently at egress/network layer
- revalidate each redirect
- restrict outbound ports
- cap response bytes and navigation duration
- deny direct access from workers to internal networks

### 5.3 Browser controls

- no recursive crawling
- no persistent browser profiles
- download capture but no download forwarding
- strict memory/CPU/process/runtime limits
- automatic browser termination and cleanup

### 5.4 Artifact controls

- no executable file downloads through the API
- no arbitrary file proxying
- expiring screenshots/reports
- no direct exposure of raw target HTML or scripts

---

## 6. Abuse signals

Operational monitoring should watch for:

- repeated attempts to reach private or reserved IP ranges
- repeated cloud metadata endpoint attempts
- high redirect-chain frequency
- large numbers of unique domains from one client
- repeated analysis of unrelated domains in short periods
- high job failure or timeout rates from one client
- unusually large egress volume
- repeated worker crashes associated with particular submitters/destinations
- use of many IP addresses with identical submission patterns
- rapid polling or API scraping behavior

Signals should be evaluated in context; a single blocked request may be a mistake rather than abuse.

---

## 7. Enforcement responses

Possible responses, in increasing severity:

1. reject individual policy-violating requests
2. return rate-limit/backpressure responses
3. apply temporary per-client cooldowns
4. reduce concurrency or throughput for abusive clients
5. block IP ranges, clients, or request patterns where technically feasible
6. disable or restrict specific analysis categories
7. preserve limited evidence for security investigation under privacy constraints
8. report severe unlawful abuse to appropriate parties when legally and ethically required

Responses should be proportionate and documented.

---

## 8. False positives and legitimate research

Some users may be security researchers or administrators investigating QR threats. Legitimate research does not automatically exempt usage from limits. Future researcher-oriented capabilities may require:

- authentication
- explicit terms
- tighter audit controls
- separate rate limits
- controlled private deployments

The public anonymous service should remain conservative.

---

## 9. Third-party protection

The service should minimize harm to third-party websites:

- limit requests to what is necessary for one page analysis
- do not recursively crawl
- do not brute-force or enumerate resources
- cap bandwidth and duration
- identify traffic honestly where operationally appropriate
- provide contact/remediation information for site operators if practical

Whether to use a custom user agent is an open design decision because attacker-controlled pages may cloak against obvious scanners. If a scanner-identifiable user agent is used, reports must acknowledge increased evasion risk.

---

## 10. Evidence handling

When abuse is detected:

- retain only necessary security evidence
- avoid retaining full sensitive URLs longer than needed
- restrict access to abuse logs
- define deletion timelines
- do not use abuse evidence for unrelated profiling

---

## 11. User-facing enforcement copy

The service should avoid accusatory language when rejecting requests. Example:

> This destination cannot be analyzed because it is restricted by the service's network-safety policy.

For rate limits:

> Too many analysis requests were submitted. Please wait before trying again.

The service should not expose detailed internal policy logic that would help attackers bypass controls.

---

## 12. Reporting and contact

Before production launch, the service should provide a way for:

- users to report incorrect risk assessments
- site operators to ask questions about analysis traffic
- security researchers to report service vulnerabilities
- abuse victims to report misuse

A security contact or `security.txt` should be considered once deployment details exist.

---

## 13. Policy review

This policy must be reviewed when:

- adding authenticated or researcher features
- adding deeper crawling
- adding file analysis
- changing network isolation
- changing retention of abuse evidence
- integrating new third-party intelligence providers
- expanding public API access

---

## 14. Implementation checklist

- [ ] Network-policy rejection categories implemented.
- [ ] Rate limits and backpressure implemented.
- [ ] Queue concurrency limits implemented.
- [ ] Redirect validation implemented.
- [ ] Download artifacts isolated.
- [ ] Abuse metrics exist.
- [ ] user-facing rejection copy avoids sensitive internals.
- [ ] evidence retention for abuse events is minimized and documented.
- [ ] operational owner for abuse review is identified.
