# Incident Response

## Safe QR Scanner

**Document status:** Initial incident-response plan  
**Scope:** Security, privacy, abuse, sandbox compromise, service misuse, data exposure, operational integrity incidents

---

## 1. Purpose

This document defines how to respond to incidents affecting Safe QR Scanner. It is designed for a small team but assumes the service handles hostile input and therefore must treat compromise and abuse as realistic possibilities.

The primary goals are:

1. Protect users.
2. Contain hostile or abused infrastructure.
3. Preserve necessary evidence.
4. Minimize sensitive-data exposure.
5. Restore safe operation.
6. Learn and update controls.

---

## 2. Incident categories

### 2.1 Sandbox or worker compromise

Evidence that browser content escaped expected boundaries, compromised a worker, accessed unauthorized network resources, or altered unrelated jobs/artifacts.

### 2.2 SSRF or egress-control failure

Evidence that analysis infrastructure reached loopback, private networks, metadata endpoints, internal services, or otherwise prohibited destinations.

### 2.3 Sensitive-data exposure

Accidental exposure of scanned URLs, QR payloads, screenshots, report artifacts, tokens, logs, or user-related information.

### 2.4 Service abuse

Use of the service as a proxy, crawler, scanner, malware distribution aid, or resource-exhaustion vector at scale.

### 2.5 Authentication/secrets compromise

Exposure or suspected exposure of cloud credentials, database credentials, API keys, threat-intelligence keys, signing keys, or deployment secrets.

### 2.6 Data integrity incident

Reports, artifacts, or job states appear tampered with, substituted, or incorrectly attributed.

### 2.7 Availability incident

Attack, failure, or misconfiguration makes scanning/analysis unavailable or severely degraded.

---

## 3. Severity levels

| Severity | Description | Examples |
|---|---|---|
| SEV1 | Active compromise, sensitive-data exposure, or large-scale abuse requiring immediate containment | Sandbox escape, secrets leak, public artifact exposure |
| SEV2 | Serious control failure or abuse with limited/uncertain impact | SSRF policy bypass, repeated worker compromise indicators |
| SEV3 | Isolated failure, suspicious behavior, or minor privacy/control deviation | cleanup failure affecting small artifact set |
| SEV4 | Low-impact operational/security anomaly | single malformed-job crash without broader effect |

Severity may change as evidence emerges.

---

## 4. Response phases

```text
Detect → Triage → Contain → Preserve evidence → Eradicate → Recover → Review
```

### 4.1 Detect

Detection sources include:

- alerts for SSRF-policy violations
- egress/network anomalies
- browser/worker crash loops
- artifact-access anomalies
- abuse reports
- cloud/security tooling
- user or researcher reports
- manual log review

### 4.2 Triage

Initial triage questions:

- What happened?
- When did it start?
- Which components are affected?
- Is hostile activity ongoing?
- Are user URLs/screenshots/secrets exposed?
- Can the service continue operating safely?
- What is the minimum containment action?

Assign an incident owner immediately.

### 4.3 Contain

Containment depends on incident type but may include:

- pausing or draining the analysis queue
- stopping worker instances
- blocking abusive source ranges
- disabling external analysis temporarily
- revoking/rotating credentials
- tightening egress rules
- disabling artifact access
- isolating affected nodes/containers
- reverting a vulnerable deployment

Containment takes priority over keeping the service available.

### 4.4 Preserve evidence

Evidence may include:

- relevant job IDs and timestamps
- worker/container versions
- egress logs/policy events
- access-control events
- infrastructure configuration snapshots
- artifact-access records
- deployment/commit/image hashes

Evidence collection must still respect privacy. Do not copy sensitive scan content more broadly than necessary.

### 4.5 Eradicate

Remove the cause:

- patch vulnerable browser/dependencies
- fix SSRF/egress logic
- rotate compromised credentials
- replace suspect worker nodes/images
- remove malicious or exposed artifacts
- correct retention/logging misconfiguration

### 4.6 Recover

Restore service in stages:

1. verify fixes in test/staging
2. run security regression tests
3. enable workers with reduced concurrency
4. monitor abuse/egress/error metrics closely
5. restore normal capacity gradually

### 4.7 Review

After the incident:

- timeline and root cause
- what controls worked/failed
- user/privacy impact
- whether notification is required
- corrective actions and owners
- threat model/documentation updates
- new regression tests

---

## 5. Scenario-specific playbooks

## 5.1 Suspected sandbox compromise

### Immediate actions

- stop accepting new analysis jobs or pause the queue
- stop affected worker(s)
- isolate worker host/network where possible
- preserve high-level job IDs, timestamps, image versions, and egress events
- do not casually inspect malicious artifacts outside controlled conditions

### Investigation questions

- Did content escape the browser process?
- Did it access internal network ranges?
- Were control-plane credentials present on the worker?
- Were unrelated jobs or artifacts affected?
- Which browser/image versions were running?

### Recovery requirements

- replace suspect worker/container/node rather than merely restarting it
- patch or roll back affected browser/runtime
- verify egress restrictions before reenabling
- consider stronger isolation implementation

---

## 5.2 SSRF/egress failure

### Immediate actions

- pause analysis or block affected destinations
- disable direct worker egress if proxy enforcement failed
- review affected job categories and network logs

### Investigation questions

- Was validation bypassed through redirect, DNS, IP encoding, or proxy misconfiguration?
- What internal addresses were contacted?
- Was any internal service response captured?
- Was failure caused by application logic or network enforcement?

### Recovery requirements

- add regression tests for the exact bypass
- independently verify egress enforcement
- deploy fix before reopening analysis

---

## 5.3 Sensitive-data exposure

### Immediate actions

- restrict access to exposed artifacts/logs
- rotate affected tokens/credentials if applicable
- determine scope: users, URLs, screenshots, time period, access events
- stop continued leakage

### Investigation questions

- What exact data was exposed?
- Was it publicly accessible or internally overexposed?
- Who accessed it and when?
- Are notification/legal obligations triggered?

### Recovery requirements

- correct access control/logging/retention flaw
- delete exposed data where appropriate and possible
- document exposure timeline and remediation
- update privacy controls and tests

---

## 5.4 Secrets compromise

### Immediate actions

- revoke/rotate exposed credentials immediately
- remove secrets from logs/artifacts/repository going forward
- review use of compromised credentials

### Important rule

Deleting a secret from a file or Git history is not sufficient. It must be rotated because it may already have been copied.

---

## 5.5 Large-scale service abuse

### Immediate actions

- tighten rate limits or concurrency
- pause queue if infrastructure or third parties are being harmed
- block abusive patterns where feasible
- preserve minimal evidence needed for enforcement

### Investigation questions

- Is the service being used as proxy/crawler/scanner?
- Are private networks or third parties affected?
- Is abuse distributed or concentrated?
- Are existing controls insufficient or misconfigured?

---

## 5.6 Report/artifact integrity incident

### Immediate actions

- disable report serving or artifact access if tampering is suspected
- isolate affected storage/worker credentials
- compare metadata, hashes, and storage records where available

### Recovery requirements

- replace compromised credentials/workers
- restore trusted report generation
- invalidate suspect artifacts/reports

---

## 6. Communication

### 6.1 Internal communication

For each incident, record:

- incident owner
- severity
- start/detection time
- affected systems
- containment actions
- evidence locations
- next update time

### 6.2 User communication

User notification may be required if sensitive scan data or reports were exposed. The exact decision requires legal/privacy review.

Any communication should be honest and avoid minimizing impact.

### 6.3 External security researchers

Provide a clear security contact path before production launch. Vulnerability reports should be acknowledged and triaged without exposing additional sensitive information.

---

## 7. Evidence and privacy constraints

During incidents:

- collect the minimum evidence required
- restrict access to incident evidence
- do not paste sensitive URLs/screenshots into broad chat channels or tickets
- document retention/deletion of incident evidence
- separate operational indicators from personal content where possible

---

## 8. Incident records

A post-incident record should include:

```text
Incident ID
Severity
Detection time
Start time
Containment time
Resolution time
Incident owner
Affected components
Suspected/root cause
User/privacy impact
Evidence reviewed
Actions taken
Follow-up actions
Lessons learned
Regression tests added
Documentation updated
```

---

## 9. Pre-production readiness checklist

- [ ] Incident owner/backup owner identified.
- [ ] security contact path established.
- [ ] queue pause/drain procedure exists.
- [ ] worker shutdown/replacement procedure exists.
- [ ] credential rotation procedure exists.
- [ ] egress lockdown procedure exists.
- [ ] artifact access-disable procedure exists.
- [ ] evidence-handling privacy rules understood.
- [ ] at least one tabletop incident exercise completed.

---

## 10. First incidents to simulate

Before production, simulate:

1. worker compromise suspected after malicious page execution
2. redirect bypass reaching private IP range
3. screenshot artifact accidentally publicly accessible
4. threat-intelligence API key committed accidentally
5. sudden queue-flooding abuse

These exercises will expose missing operational controls before real incidents do.

---

## Addendum: triage flow

```mermaid
flowchart TD
    ALERT[Alert or user report] --> TRI{What is affected?}
    TRI -->|suspected sandbox escape| ESC[SEVERE: stop worker containers - preserve images for forensics - rotate secrets]
    TRI -->|SSRF or egress bypass| SSRF[SEVERE: block destination at proxy - audit Redis keys - review reports generated]
    TRI -->|secret leak| LEAK[Rotate REDIS_PASSWORD and ABUSE_CH_AUTH_KEY - review gitleaks history - force-push remediation if committed]
    TRI -->|data retention failure| RET[Audit TTLs - delete offending keys - patch and redeploy]
    TRI -->|availability only| AVAIL[Scale workers - check rate limiting - review queue backlog]
    ESC --> POST[Post-incident: update this document and the threat model]
    SSRF --> POST
    LEAK --> POST
    RET --> POST
    AVAIL --> POST
```
