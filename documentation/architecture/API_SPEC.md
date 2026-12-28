# API Specification

## Safe QR Scanner Backend API

**Document status:** Initial API contract  
**Base path:** `/api/v1`  
**Format:** JSON unless otherwise stated

---

## 1. Purpose

This document defines the intended REST contract between the mobile application and the backend analysis service. It is a design specification, not merely generated framework documentation.

The API is asynchronous because remote browser analysis may take several seconds or longer.

---

## 2. General conventions

### 2.1 Transport

- Production traffic must use HTTPS.
- Plain HTTP is acceptable only for local development.
- Requests and responses use UTF-8 JSON unless an endpoint explicitly returns binary content.

### 2.2 Versioning

- The initial API version is `/api/v1`.
- New fields may be added to successful response objects when backward compatible.
- Existing field meanings or types must not change within v1.
- Mobile clients must tolerate unknown fields.

### 2.3 Time format

All timestamps use ISO 8601 UTC format, for example:

```text
2026-11-30T12:00:00Z
```

### 2.4 Identifier format

Analysis IDs are random, non-sequential, and difficult to guess. The service uses UUID version 4 strings (for example `3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b`). Identifiers that do not match this format are answered with `404 analysis_not_found`.

### 2.5 Request limits

Recommended initial limits:

| Limit | Value |
|---|---|
| Maximum request body | 8 KiB |
| Maximum URL length | 2048 characters |
| Client poll interval | 1–2 seconds initially, then backoff |
| Maximum client polling duration | 60 seconds |
| Analysis job timeout | 30 seconds initially |

Exact values may be adjusted, but clients and servers must both enforce timeouts.

---

## 3. Common concepts

### 3.1 Analysis status

```text
queued
running
completed
failed
expired
rejected
```

Meanings:

- `queued` — job accepted but not yet started
- `running` — worker is analyzing the URL
- `completed` — analysis finished and report fields are available
- `failed` — analysis could not finish because of an internal or navigation failure
- `expired` — report/artifact retention expired
- `rejected` — request was rejected by policy before analysis

### 3.2 Risk level

```text
high
suspicious
no_major_indicators
unknown
```

The API must not use a value named simply `safe`.

### 3.3 Error envelope

Errors should use a consistent structure:

```json
{
  "detail": "Only http and https URLs are supported.",
  "code": "unsupported_url_scheme"
}
```

Every error response uses this envelope, including framework validation errors (`422`, code `invalid_request`). Error responses never echo submitted values, because they may contain sensitive URLs.

General error codes that can occur on any endpoint:

| Status | Code | Meaning |
|---:|---|---|
| 404 | `not_found` | No such route |
| 405 | `method_not_allowed` | HTTP method not supported by the route |
| 413 | `request_too_large` | Request body exceeds the configured limit |
| 422 | `invalid_request` | Malformed JSON, missing or unexpected fields, wrong types |
| 429 | `rate_limit_exceeded` | Too many requests |
| 500 | `internal_error` | Unexpected server failure (no internal details are returned) |
| 503 | `queue_unavailable` | Analysis queue or ephemeral state store is temporarily unavailable |

---

## 4. Endpoints

## 4.1 Create analysis

```http
POST /api/v1/analyses
Content-Type: application/json
```

### Request body

```json
{
  "url": "https://example.com/path"
}
```

### Request schema

| Field | Type | Required | Description |
|---|---|---:|---|
| `url` | string | yes | HTTP or HTTPS URL to analyze. Maximum length 2048 characters. |

No device identifiers, user identifiers, location, contact data, or full scan history should be included.

### Successful response

Status: `202 Accepted`

```json
{
  "analysisId": "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b",
  "status": "queued",
  "createdAt": "2026-11-30T12:00:00Z",
  "expiresAt": "2026-11-30T12:30:00Z"
}
```

### Possible errors

| Status | Code | Meaning |
|---:|---|---|
| 400 | `invalid_url` | URL cannot be parsed or normalized |
| 400 | `unsupported_url_scheme` | Scheme is not `http` or `https` |
| 400 | `url_too_long` | URL exceeds service limit |
| 400 | `url_credentials_not_allowed` | URL embeds a username or password (`user:pass@host`) |
| 400 | `destination_unresolvable` | Destination hostname could not be resolved |
| 403 | `destination_policy_blocked` | Initial URL or any resolved address is prohibited by network policy (private, loopback, link-local, metadata, reserved ranges, blocked hostnames, or disallowed ports) |
| 413 | `request_too_large` | Request body exceeds 8 KiB |
| 422 | `invalid_request` | Body is not `{"url": "<string>"}` |
| 429 | `rate_limit_exceeded` | Too many requests or analyses |
| 503 | `queue_unavailable` | Analysis queue is temporarily unavailable or overloaded |

### Behavior notes

- The server may deduplicate concurrent identical canonical URLs. If it does, it may return an existing active job ID.
- The server must preserve enough information to distinguish original input and canonicalized form internally.
- A `202` response means the job was accepted, not that the destination is safe.

---

## 4.2 Get analysis

```http
GET /api/v1/analyses/{analysisId}
```

### Path parameters

| Field | Type | Description |
|---|---|---|
| `analysisId` | string | Identifier returned by analysis creation |

### Queued response

Status: `200 OK`

```json
{
  "analysisId": "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b",
  "status": "queued",
  "inputUrl": "https://example.com/path",
  "createdAt": "2026-11-30T12:00:00Z",
  "expiresAt": "2026-11-30T12:30:00Z"
}
```

### Running response

```json
{
  "analysisId": "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b",
  "status": "running",
  "inputUrl": "https://example.com/path",
  "createdAt": "2026-11-30T12:00:00Z",
  "startedAt": "2026-11-30T12:00:02Z",
  "expiresAt": "2026-11-30T12:30:00Z"
}
```

### Completed response

```json
{
  "analysisId": "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b",
  "status": "completed",
  "inputUrl": "https://short.example/abc",
  "canonicalUrlHash": "sha256:example",
  "finalUrl": "https://destination.example/login",
  "riskScore": 72,
  "riskLevel": "high",
  "confidence": "medium",
  "summary": "This link hides its destination through redirects and appears to request account credentials.",
  "redirects": [
    {
      "sequence": 0,
      "url": "https://short.example/abc",
      "statusCode": 302
    },
    {
      "sequence": 1,
      "url": "https://destination.example/login",
      "statusCode": 200
    }
  ],
  "tls": {
    "valid": true,
    "issuer": "Example CA",
    "subject": "destination.example",
    "expiresAt": "2027-01-01T00:00:00Z"
  },
  "page": {
    "title": "Sign in",
    "visibleTextSummary": "Sign in to continue",
    "requestsCredentials": true,
    "requestsPaymentInformation": false,
    "requestedPermissions": ["notifications"],
    "downloadAttempts": 0
  },
  "indicators": [
    {
      "code": "redirect_chain",
      "category": "destination",
      "severity": "medium",
      "confidence": "high",
      "message": "The link redirects before reaching its final destination."
    },
    {
      "code": "credential_form",
      "category": "page_behavior",
      "severity": "high",
      "confidence": "medium",
      "message": "The final page appears to request account credentials."
    }
  ],
  "threatIntel": {
    "matches": [],
    "sourcesChecked": ["urlhaus"],
    "checkedAt": "2026-11-30T12:00:17Z"
  },
  "screenshotUrl": "/api/v1/analyses/3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b/screenshot",
  "reportVersion": 1,
  "createdAt": "2026-11-30T12:00:00Z",
  "startedAt": "2026-11-30T12:00:02Z",
  "completedAt": "2026-11-30T12:00:18Z",
  "expiresAt": "2026-11-30T12:30:00Z"
}
```

### Failed response

```json
{
  "analysisId": "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b",
  "status": "failed",
  "inputUrl": "https://example.com/path",
  "riskLevel": "unknown",
  "error": {
    "code": "navigation_timeout",
    "message": "The destination did not finish loading before the analysis timeout."
  },
  "createdAt": "2026-11-30T12:00:00Z",
  "startedAt": "2026-11-30T12:00:02Z",
  "completedAt": "2026-11-30T12:00:32Z",
  "expiresAt": "2026-11-30T12:30:00Z"
}
```

### Analysis outcome codes

A finished analysis that did not produce a report has status `failed` or `rejected`, `riskLevel: "unknown"`, and an `error` object:

| Status | `error.code` | Meaning |
|---|---|---|
| `rejected` | `destination_policy_blocked` | The link, a redirect hop, or a client-side redirect led to a prohibited destination; the sandbox never contacted it |
| `failed` | `navigation_timeout` | The destination did not finish loading before the navigation timeout |
| `failed` | `navigation_failed` | The destination could not be loaded (connection error, too many redirects, and similar) |
| `failed` | `destination_unresolvable` | The destination host could not be resolved inside the sandbox |
| `failed` | `analysis_timeout` | The complete analysis exceeded its overall time limit |
| `failed` | `analysis_error` | An unexpected sandbox error occurred (no internal details are exposed) |
| `failed` | `worker_lost` | The worker stopped while processing; the job is not re-run automatically |

Failed or rejected analyses are never retried automatically, so a hostile destination is not visited repeatedly.


### Possible errors

| Status | Code | Meaning |
|---:|---|---|
| 404 | `analysis_not_found` | Unknown, malformed, or expired analysis identifier |

The service uses `404` for both unknown and expired identifiers so that it never reveals whether an analysis previously existed.

---

## 4.3 Get screenshot

```http
GET /api/v1/analyses/{analysisId}/screenshot
```

### Successful response

Status: `200 OK`  
Content-Type: `image/png`, `image/jpeg`, or `image/webp`  
Cache-Control: `no-store, private`

Binary screenshot data.

### Requirements

- Response must include correct `Content-Type`.
- Response must never contain target HTML, JavaScript, or downloaded files.
- Response should include caching controls appropriate for sensitive temporary artifacts.
- Unauthorized or expired access must fail cleanly.

### Possible errors

| Status | Meaning |
|---:|---|
| 404 | `analysis_not_found`: unknown, malformed, or expired analysis |
| 404 | `screenshot_not_found`: the analysis is not completed or has no screenshot |

---

## 4.4 Health

```http
GET /api/v1/health
```

### Successful response

```json
{
  "status": "ok",
  "queue": "available",
  "ephemeralStateStore": "available",
  "artifactStore": "available",
  "version": "1.0.0"
}
```

### Notes

- Health output must not reveal internal IP addresses, queue topology, credentials, or detailed infrastructure information.
- `status` is `degraded` when the Redis-backed components are unavailable or disabled; the component fields are then `unavailable` or `disabled`.
- A lightweight liveness endpoint may be separated from a deeper readiness endpoint later.

---

## 5. Data schemas

### 5.1 Redirect record

| Field | Type | Required | Description |
|---|---|---:|---|
| `sequence` | integer | yes | Zero-based redirect sequence |
| `url` | string | yes | URL at this hop, subject to privacy/minimization policy |
| `statusCode` | integer | no | HTTP status where available |

### 5.2 TLS summary

| Field | Type | Required | Description |
|---|---|---:|---|
| `valid` | boolean | yes | Whether certificate validation succeeded |
| `issuer` | string | no | Certificate issuer summary |
| `subject` | string | no | Certificate subject summary |
| `expiresAt` | timestamp | no | Certificate expiration time |

### 5.3 Indicator

| Field | Type | Required | Description |
|---|---|---:|---|
| `code` | string | yes | Stable machine-readable indicator code |
| `category` | string | yes | `destination`, `transport`, `page_behavior`, `reputation`, or `content` |
| `severity` | string | yes | `info`, `low`, `medium`, `high` |
| `confidence` | string | yes | `low`, `medium`, `high` |
| `message` | string | yes | User-readable explanation of what was observed |

Every code, its wording, classification, and scoring weight is defined in the shared indicator catalog [`backend/src/core_specs/catalog/indicator_catalog.json`](../../backend/src/core_specs/catalog/indicator_catalog.json). Clients should use the catalog's `title` and `explanation` for display and must tolerate unknown codes.

### 5.4 Threat-intelligence result

| Field | Type | Required | Description |
|---|---|---:|---|
| `matches` | array | yes | Matching threat-intelligence records |
| `sourcesChecked` | array | yes | Sources that answered |
| `sourcesFailed` | array | yes | Enabled sources that were unconfigured, unreachable, or failing |
| `checkedAt` | timestamp | no | Lookup time |

A match object:

```json
{
  "source": "urlhaus",
  "type": "malware_download",
  "confidence": "high",
  "scope": "url",
  "active": true,
  "reference": "https://urlhaus.abuse.ch/url/123456/"
}
```

- `scope` is `url` when the exact analyzed link is listed and `host` when only the website has reports.
- `active` tells whether the report is current (`true`) or historical (`false`).
- An empty `matches` list is never proof that a link is trustworthy; check `sourcesFailed`.

### 5.5 Risk rating

`riskScore` (0–100), `riskLevel`, and `confidence` are computed deterministically:

- The score is the sum of the catalog weights of the distinct indicators found, plus a bonus when a password, payment, or code form appears on an untrustworthy destination (no HTTPS, invalid certificate, different website, or raw IP address), capped at 100.
- A currently active listing of the exact link (`known_malicious_url`, `reputation_list_match`) always yields `high`.
- Otherwise the score maps to `high`, `suspicious`, or `no_major_indicators` using the thresholds in the backend configuration (`risk_scoring`).
- `confidence` starts at `high` and is lowered when no reputation source answered, the page was too large to analyze fully, or no screenshot could be taken; it is `low` when the page did not load successfully.
- With `low` confidence and no warning signs the result is `unknown` (with no `riskScore`): an incomplete analysis is never presented as low risk.
- `summary` names the most important warning signs in plain language and never promises safety.

---

## 6. Client polling behavior

Recommended mobile behavior:

1. Poll once after submission.
2. Continue every 1–2 seconds while `queued` or `running`.
3. Increase interval progressively after 10 seconds.
4. Stop after a client-defined maximum, usually 60 seconds.
5. Let the user manually retry or check again.
6. Treat app-backgrounding safely; do not assume continuous polling.

The server remains responsible for actual job timeout enforcement.

### 6.1 Client-side retention after backend expiration

`expiresAt` describes backend availability only. A mobile client may retain a local report copy or eligible screenshot after backend expiration according to its persistence settings. Sensitive report copies use minimized evidence and omit screenshots. See the [implemented local persistence rules](DATA_MODEL.md#71-localscanhistoryentry). Such a copy must be represented as historical evidence captured at analysis time, not as a live or continuously validated assessment. Local copies remain governed by the mobile Data & Storage deletion/retention controls.

---

## 7. Security requirements

- HTTPS required outside development.
- Only URL input accepted for analysis.
- no authentication credentials or browser state accepted from clients in v1.
- private/internal destinations rejected.
- redirects revalidated server-side.
- artifact access must expire.
- errors must not expose internal network details.
- responses must not include raw target HTML or JavaScript.
- report fields should avoid promising safety.

---

## 8. Privacy requirements

- Do not require user identity for analysis in v1.
- Do not include device fingerprints in requests.
- Avoid storing full URLs in verbose logs.
- Treat `inputUrl`, `finalUrl`, redirect URLs, screenshots, and visible text as potentially sensitive.
- Apply expiration consistently.
- Consider redacting query strings in long-lived telemetry.

---

## 9. Future API extensions

Possible later endpoints, not part of the initial contract:

```text
POST /api/v1/payloads/classify
POST /api/v1/reports/{id}/feedback
GET  /api/v1/reports/{id}/export
POST /api/v1/analyses/{id}/cancel
```

These require separate privacy and abuse review.

---

## 10. Compatibility rules

Mobile clients should:

- ignore unknown fields
- handle missing optional fields
- handle `unknown` risk level
- handle absent screenshots
- handle incomplete threat-intelligence sections
- avoid assuming analysis always succeeds

Backend changes should:

- preserve existing field names/types within v1
- add optional fields rather than repurposing old ones
- document new indicator codes
- use a new API version for incompatible changes

## Analysis status lifecycle

```mermaid
stateDiagram-v2
    [*] --> queued: POST accepted
    queued --> running: worker claims job
    running --> completed: report stored
    running --> failed: error timeout or worker lost
    queued --> rejected: policy rejection
    running --> rejected: navigation blocked
    completed --> expired: TTL elapses
    failed --> expired: TTL elapses
    rejected --> expired: TTL elapses
    expired --> [*]
```

*Unknown and expired analysis IDs both return 404, so clients cannot probe whether an analysis ever existed.*

## Submit, poll, and screenshot sequence

```mermaid
sequenceDiagram
    participant M as Mobile app
    participant A as API
    M->>A: POST /api/v1/analyses
    A-->>M: 202 analysisId
    loop backoff 1s then 1.5s then 3s stopping at 60s
        M->>A: GET /api/v1/analyses/id
        A-->>M: queued or running
    end
    M->>A: GET /api/v1/analyses/id
    A-->>M: completed report
    M->>A: GET /api/v1/analyses/id/screenshot
    A-->>M: image bytes - rendered strictly as an image
```
## Future WebSocket transport (not implemented)

> **Status: future design, not part of the current contract.** REST polling is the only
> transport today. See [ADR-0002](decisions/ADR-0002-rest-polling-instead-of-websockets.md)
> for the migration triggers.

The intended shape, when polling load, latency/battery targets, or live-progress requirements
justify it:

```mermaid
sequenceDiagram
    participant M as Mobile app
    participant A as API
    M->>A: POST /api/v1/analyses - unchanged
    A-->>M: 202 analysisId
    M->>A: WS /api/v1/ws/analyses/id
    A-->>M: status queued
    A-->>M: status running
    A-->>M: status completed + report - same JSON as REST
    M->>A: GET screenshot over REST - unchanged
```

Design constraints when implemented:

- **Same canonical state.** The WebSocket pushes the identical status/report JSON as the REST
  `GET`; REST remains authoritative and the fallback during migration.
- **Authentication/rate limiting:** same per-client limits as REST; connection count and
  messages per connection are bounded; subscriptions are limited to analysis IDs the client
  just created (no enumeration — unknown or expired IDs close the socket indistinguishably).
- **Reconnection:** clients reconnect with backoff and resynchronize with one REST `GET`;
  missing pushes never corrupt state because REST remains the source of truth.
- **No server affinity requirement:** pushes are driven by the Redis-backed `StatusPublisher`,
  so either transport can serve any analysis.
- The mobile side swaps `RestPollingTransport` for a `WebSocketTransport` inside
  `analysisTransportProvider` only — controllers, persistence, and UI are untouched.
