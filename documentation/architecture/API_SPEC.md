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

Analysis IDs should be random, non-sequential, and difficult to guess. A ULID, UUID, or equivalent identifier is acceptable.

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

Validation errors generated automatically by the framework may include additional field details, but application-generated errors should include a stable machine-readable `code` where practical.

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
  "analysisId": "01JEXAMPLE0000000000000000",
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
| 403 | `destination_policy_blocked` | Initial URL is prohibited by network policy |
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
  "analysisId": "01JEXAMPLE0000000000000000",
  "status": "queued",
  "inputUrl": "https://example.com/path",
  "createdAt": "2026-11-30T12:00:00Z",
  "expiresAt": "2026-11-30T12:30:00Z"
}
```

### Running response

```json
{
  "analysisId": "01JEXAMPLE0000000000000000",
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
  "analysisId": "01JEXAMPLE0000000000000000",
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
  "screenshotUrl": "/api/v1/analyses/01JEXAMPLE0000000000000000/screenshot",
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
  "analysisId": "01JEXAMPLE0000000000000000",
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

### Possible errors

| Status | Code | Meaning |
|---:|---|---|
| 404 | `analysis_not_found` | Unknown or expired analysis identifier |
| 410 | `analysis_expired` | Report existed but retention expired, if distinct expiry semantics are desired |

`404` may be used for both unknown and expired identifiers if the service does not want to reveal prior existence.

---

## 4.3 Get screenshot

```http
GET /api/v1/analyses/{analysisId}/screenshot
```

### Successful response

Status: `200 OK`  
Content-Type: `image/png` or `image/jpeg`

Binary screenshot data.

### Requirements

- Response must include correct `Content-Type`.
- Response must never contain target HTML, JavaScript, or downloaded files.
- Response should include caching controls appropriate for sensitive temporary artifacts.
- Unauthorized or expired access must fail cleanly.

### Possible errors

| Status | Meaning |
|---:|---|
| 404 | Unknown analysis or no screenshot available |
| 410 | Screenshot expired, if distinct expiry semantics are implemented |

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
| `message` | string | yes | User-readable explanation |

### 5.4 Threat-intelligence result

| Field | Type | Required | Description |
|---|---|---:|---|
| `matches` | array | yes | Matching threat-intelligence records |
| `sourcesChecked` | array | yes | Sources successfully or unsuccessfully consulted |
| `checkedAt` | timestamp | no | Lookup time |

A match object may include:

```json
{
  "source": "urlhaus",
  "type": "malware_url",
  "confidence": "high",
  "reference": "optional-provider-reference"
}
```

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

`expiresAt` describes backend availability only. A mobile client may retain a user-controlled local report copy or screenshot after backend expiration according to the app's local persistence settings. Such a copy must be represented as historical evidence captured at analysis time, not as a live or continuously validated assessment. Local copies remain governed by the mobile Data & Storage deletion/retention controls.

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
