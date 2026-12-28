# Operations

## Safe QR Scanner

**Document status:** Initial operations design  
**Scope:** Monitoring, alerting, maintenance, incident detection, routine operational tasks, service ownership

---

## 1. Purpose

This document defines how Safe QR Scanner should be operated once deployed. The system processes hostile input and runs hostile web content, so operational visibility is part of the security boundary.

Operations should make abuse, worker instability, privacy-control failures, and resource exhaustion visible before they become major incidents.

---

## 2. Operational responsibilities

A production deployment should have clear ownership for:

- API availability
- queue and worker health
- browser/container patching
- artifact cleanup
- abuse monitoring
- privacy/retention compliance
- incident response
- dependency updates
- threat-intelligence provider management

Even for a small project, these responsibilities should be explicitly assigned rather than assumed.

---

## 3. Service health model

### 3.1 User-visible health

A healthy service means:

- mobile clients can submit analysis jobs
- jobs progress through the queue
- workers complete analyses within expected time
- reports and screenshots are retrievable until expiration
- failures are represented accurately

### 3.2 Component health

Components to monitor:

- reverse proxy
- API service
- ephemeral Redis job/report state
- Redis/queue
- analysis workers
- browser processes
- egress proxy
- temporary screenshot artifact storage in Redis
- cleanup/retention jobs
- threat-intelligence providers

---

## 4. Metrics

### 4.1 API metrics

- requests per minute by endpoint
- validation failure count
- policy rejection count
- rate-limit count
- job-creation success/failure
- API latency percentiles
- HTTP status distribution

### 4.2 Queue metrics

- queue depth
- oldest job age
- enqueue rate
- dequeue rate
- dead-letter/failed job count
- duplicate/deduplicated submissions
- backpressure events

### 4.3 Worker metrics

- active workers
- concurrent browser jobs
- job duration percentiles
- timeout rate
- browser crash rate
- worker restart count
- memory/CPU/process usage
- cleanup failure count

### 4.4 Analysis-quality metrics

- completion rate
- unreachable target rate
- redirect-loop rate
- screenshot failure rate
- threat-intelligence lookup failure rate
- distribution of risk levels
- unknown-result rate

A sudden change in these metrics may indicate abuse, an infrastructure problem, or a change in target behavior.

### 4.5 Network/egress metrics

- bytes per job
- total egress volume
- egress proxy errors
- blocked private/loopback/link-local attempts
- nonstandard port attempts
- repeated DNS failures
- connections to unusual destination distributions

### 4.6 Storage metrics

- artifact count and size
- ephemeral artifact write/read errors
- expiration/deletion success count
- expired-but-still-present artifact count
- Redis memory/key growth
- Redis memory usage

---

## 5. Logging standards

### 5.1 What to log

- job lifecycle events with job ID
- failure/error categories
- policy-violation categories
- worker lifecycle events
- cleanup/retention events
- deployment/version information
- queue/backpressure events

### 5.2 What not to log routinely

- full scanned QR payloads
- Wi-Fi passwords or credentials
- full sensitive URLs/query strings
- screenshots or report content
- secrets, tokens, API keys
- unnecessary user/device identifiers

### 5.3 Correlation

Every analysis-related log event should include a job ID or internal correlation ID. Public responses should avoid exposing internal worker details.

---

## 6. Alerting

Recommended initial alerts:

| Alert | Trigger |
|---|---|
| API unavailable | health checks failing |
| queue backlog | oldest job age above threshold |
| worker unavailable | no healthy worker heartbeat |
| worker crash loop | repeated worker/browser restarts |
| high timeout rate | analysis timeouts above baseline |
| SSRF probing spike | repeated prohibited-destination attempts |
| egress anomaly | bytes/job or total volume above baseline |
| cleanup failure | expired artifacts not being deleted |
| ephemeral artifact failure | screenshot writes/reads failing |
| threat-intel outage | provider consistently unavailable |
| Redis degradation | connection, memory, or latency failures |

Alert thresholds should start conservative and be tuned using observed baselines.

---

## 7. Routine operational tasks

### 7.1 Daily or continuous

- monitor queue depth and worker health
- monitor policy-violation and abuse signals
- verify artifact cleanup
- check API and worker error rates

### 7.2 Weekly

- review dependency/security advisories
- review abuse patterns
- inspect unusual unknown/high-risk analysis shifts
- verify Redis persistence/configuration does not create unintended scan retention
- review Redis memory growth and temporary artifact volume

### 7.3 Monthly or release-based

- update Chromium/Playwright and worker images
- update API dependencies after testing
- review threat-model assumptions
- review privacy/retention implementation
- test disaster recovery or redeployment
- review scanner/user-agent fingerprinting and cloaking implications

---

## 8. Browser and dependency patching

Browser automation is part of the attack surface. Chromium and Playwright should have an explicit patching cadence.

Recommended process:

1. monitor upstream releases/advisories
2. update worker image in development
3. run worker/integration/security regression tests
4. deploy to staging
5. deploy to production with rollback available
6. record deployed browser/image version

Do not delay browser updates merely because analysis behavior changes; document behavior changes and adjust tests instead.

---

## 9. Capacity management

Browser analysis is expensive. Capacity planning should track:

- average and peak job duration
- memory per browser job
- CPU per browser job
- maximum safe concurrent jobs per worker node
- queue wait time at peak
- bandwidth per completed analysis

Operational levers:

- reduce per-worker concurrency
- increase worker count
- tighten analysis timeouts
- reduce duplicate analysis through caching
- enforce stricter rate limits
- temporarily return `503 queue_unavailable` under extreme load

---

## 10. Retention and cleanup operations

Cleanup tasks must be observable, not assumed.

Operational checks:

- expired screenshots deleted
- expired reports deleted or anonymized
- temporary worker directories removed
- dead browser processes absent
- queue failure/dead-letter entries reviewed

Audit Redis report and screenshot key TTLs against the configured retention. The current deployment stores both in Redis. See [ephemeral state and artifact deployment](DEPLOYMENT.md#9-ephemeral-state-and-artifact-deployment).

---

## 11. Abuse operations

Abuse review should include:

- top policy-violation categories
- repeated source patterns
- unusual URL distributions
- evidence of internal-network probing
- attempts to use the service as a crawler/proxy
- worker crashes correlated with particular submitters/destinations

Possible actions:

- tighten rate limits
- block abusive source ranges where lawful and practical
- adjust queue/backpressure rules
- add new validation tests
- update abuse documentation
- escalate severe incidents through incident response

---

## 12. Threat-intelligence operations

For each provider, track:

- availability
- response latency
- quota usage
- lookup failures
- key expiration/rotation
- privacy/terms changes
- false-positive/false-negative feedback where available

The service should continue operating in a degraded mode when providers are unavailable, but confidence and reporting must reflect that degradation.

---

## 13. Deployment operations

Standard production release flow:

1. merge reviewed changes
2. build and scan artifacts/images
3. deploy to staging
4. run smoke/integration/security regression tests
5. schedule or approve production deployment
6. deploy with rollback artifact available
7. monitor queue/worker/API metrics after release
8. record deployed version

Rollback should restore both API and worker compatibility. Schema migrations require explicit backward/forward compatibility planning.

---

## 14. Incident detection signals

Potential incident indicators include:

- browser worker attempts to contact internal services
- egress policy bypass or misconfiguration
- unexpected data volume leaving workers
- repeated browser compromise/crash indicators
- artifact access anomalies
- secrets appearing in logs
- retention cleanup disabled or failing silently
- unexpected public exposure of Redis or report/artifact access paths

These should trigger incident-response review rather than being treated as ordinary noise.

---

## 15. Operational runbooks to develop

Before production, create short runbooks for:

- queue backlog
- worker crash loop
- browser timeout spike
- SSRF probing spike
- egress proxy failure
- artifact cleanup failure
- Redis outage
- threat-intel outage
- suspected sandbox compromise
- sensitive-data exposure

---

## 16. Service ownership checklist

Before beta/production:

- [ ] Named owner for API operations.
- [ ] Named owner for worker/sandbox operations.
- [ ] Named owner for abuse review.
- [ ] Named owner for privacy/retention controls.
- [ ] Named owner for security incident response.
- [ ] Alert delivery mechanism configured.
- [ ] Browser patching cadence defined.
- [ ] Retention cleanup monitoring implemented.
- [ ] On-call or response expectations documented, even if informal.
