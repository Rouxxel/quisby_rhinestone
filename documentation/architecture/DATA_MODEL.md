# Data Model

## Safe QR Scanner

**Document status:** Initial logical data model  
**Scope:** Analysis jobs, reports, indicators, redirects, artifacts, retention, mobile-side local data

---

## 1. Purpose

This document defines the target data model for Safe QR Scanner. It describes logical entities and relationships independent of a specific database implementation, while noting where relational storage or object storage is appropriate.

The model is designed around three principles:

1. Analysis data is temporary and potentially sensitive.
2. Reports must be explainable through structured evidence.
3. Binary artifacts and active/downloaded content must be separated carefully.

---

## 2. High-level entity diagram

```text
AnalysisJob
├── many RedirectRecord
├── many AnalysisIndicator
├── many ThreatIntelMatch
├── zero or one TlsSummary
├── zero or one PageSummary
└── zero or one ReportArtifact

LocalScanHistoryEntry (mobile-only, optional)
└── may reference a remote analysis ID/report summary
```

---

## 3. AnalysisJob

The central entity representing one URL analysis request.

### Fields

| Field | Type | Required | Description |
|---|---|---:|---|
| `id` | string/UUID/ULID | yes | Random, non-sequential public identifier |
| `status` | enum | yes | `queued`, `running`, `completed`, `failed`, `expired`, `rejected` |
| `input_url` | string | yes | URL submitted by client, treated as sensitive |
| `canonical_url` | string | no | Canonical form used internally |
| `canonical_url_hash` | string | yes | Hash used for deduplication/minimized lookup |
| `final_url` | string/null | no | Final observed destination |
| `risk_score` | integer/null | no | Numeric score, usually 0–100 |
| `risk_level` | enum/null | no | `high`, `suspicious`, `no_major_indicators`, `unknown` |
| `confidence` | enum/null | no | `low`, `medium`, `high` |
| `summary` | text/null | no | User-readable concise explanation |
| `report_version` | integer | yes | Schema/version of report generation logic |
| `error_code` | string/null | no | Stable failure/rejection category |
| `error_message` | text/null | no | Safe user-readable failure message |
| `created_at` | timestamp | yes | Job creation time |
| `started_at` | timestamp/null | no | Worker start time |
| `completed_at` | timestamp/null | no | Completion/failure time |
| `expires_at` | timestamp | yes | Retention deadline |
| `worker_id` | string/null | no | Operational worker identifier; should not be exposed publicly |
| `egress_region` | string/null | no | Optional operational metadata if multiple egress locations exist |

### Privacy notes

- `input_url`, `canonical_url`, and `final_url` may contain sensitive information.
- `canonical_url_hash` should be used for deduplication where possible.
- Full URLs should not be copied into logs or analytics merely because they exist in this model.

---

## 4. RedirectRecord

Represents one observed redirect or navigation hop.

### Fields

| Field | Type | Required | Description |
|---|---|---:|---|
| `id` | integer/UUID | yes | Internal record identifier |
| `analysis_id` | reference | yes | Parent analysis job |
| `sequence` | integer | yes | Zero-based sequence number |
| `url` | string | yes | URL for this hop, treated as sensitive |
| `status_code` | integer/null | no | HTTP response status |
| `response_time_ms` | integer/null | no | Timing evidence |
| `policy_blocked` | boolean | yes | Whether this hop was stopped by policy |

### Notes

- Redirect URLs may carry tokens in query strings and require the same privacy treatment as input/final URLs.
- A policy-blocked redirect should produce an explicit indicator.

---

## 5. AnalysisIndicator

Structured evidence contributing to the report and score.

### Fields

| Field | Type | Required | Description |
|---|---|---:|---|
| `id` | integer/UUID | yes | Internal identifier |
| `analysis_id` | reference | yes | Parent analysis job |
| `code` | string | yes | Stable machine-readable indicator code |
| `category` | enum | yes | `destination`, `transport`, `page_behavior`, `reputation`, `content`, `analysis_quality` |
| `severity` | enum | yes | `info`, `low`, `medium`, `high` |
| `confidence` | enum | yes | `low`, `medium`, `high` |
| `message` | text | yes | User-readable explanation |
| `technical_details` | JSON/null | no | Optional structured details for advanced display/debugging |
| `created_at` | timestamp | yes | Creation time |

### Example indicator codes

- `url_shortener`
- `redirect_chain`
- `cross_domain_redirect`
- `ip_literal_host`
- `unusual_port`
- `embedded_credentials`
- `punycode_domain`
- `http_not_https`
- `tls_invalid`
- `credential_form`
- `payment_form`
- `download_attempt`
- `permission_request`
- `redirect_loop`
- `policy_blocked_destination`
- `analysis_timeout`
- `threat_intel_match`
- `threat_intel_unavailable`

Indicator definitions should be stable enough for clients to localize or customize display.

---

## 6. ThreatIntelMatch

Represents a normalized match from a reputation or threat-intelligence source.

### Fields

| Field | Type | Required | Description |
|---|---|---:|---|
| `id` | integer/UUID | yes | Internal identifier |
| `analysis_id` | reference | yes | Parent analysis job |
| `source` | string | yes | Provider/feed identifier |
| `match_type` | string | yes | e.g. `malware_url`, `phishing_url`, `malicious_domain` |
| `matched_value` | string | yes | URL/domain/value that matched; sensitive |
| `confidence` | enum | yes | `low`, `medium`, `high` |
| `reference` | string/null | no | Provider reference or listing identifier |
| `observed_at` | timestamp | yes | Lookup time |

### Notes

- Absence of a match must not be interpreted as proof of legitimacy.
- Provider-specific raw payloads should not be exposed verbatim through the public report API unless needed.

---

## 7. TlsSummary

Optional transport-security evidence.

### Fields

| Field | Type | Required | Description |
|---|---|---:|---|
| `analysis_id` | reference | yes | Parent analysis job |
| `valid` | boolean | yes | Whether validation succeeded |
| `issuer` | string/null | no | Issuer summary |
| `subject` | string/null | no | Subject summary |
| `valid_from` | timestamp/null | no | Certificate validity start |
| `expires_at` | timestamp/null | no | Certificate expiration |
| `protocol` | string/null | no | TLS protocol if captured |
| `error` | string/null | no | Safe validation/navigation error category |

---

## 8. PageSummary

Passive page-content and behavior observations.

### Fields

| Field | Type | Required | Description |
|---|---|---:|---|
| `analysis_id` | reference | yes | Parent analysis job |
| `title` | string/null | no | Page title |
| `visible_text_summary` | text/null | no | Limited visible-text evidence |
| `final_http_status` | integer/null | no | Final navigation status |
| `requests_credentials` | boolean | yes | Whether password/login-like fields were observed |
| `requests_payment_information` | boolean | yes | Whether payment-like fields were observed |
| `requests_otp` | boolean | yes | Whether one-time-code fields were observed |
| `requested_permissions` | JSON array | yes | Browser permissions requested |
| `download_attempts` | integer | yes | Count of download attempts |
| `popup_count` | integer/null | no | Observed popup count if implemented |
| `form_count` | integer/null | no | Number of forms observed |
| `external_redirects` | integer/null | no | Cross-domain navigation count |

### Constraints

- `visible_text_summary` must be length-limited.
- raw HTML must not be stored as a report artifact for ordinary users.
- sensitive visible content should be treated with the same care as screenshots.

---

## 9. ReportArtifact

Reference to binary or large artifacts derived from analysis.

### Fields

| Field | Type | Required | Description |
|---|---|---:|---|
| `id` | string/UUID | yes | Artifact identifier |
| `analysis_id` | reference | yes | Parent analysis job |
| `artifact_type` | enum | yes | Initially `screenshot` only |
| `storage_backend` | string | yes | `local`, `s3`, or implementation-specific value |
| `storage_key` | string | yes | Internal object key/path, not user-controlled |
| `content_type` | string | yes | e.g. `image/png` |
| `size_bytes` | integer | yes | Artifact size |
| `sha256` | string/null | no | Integrity checksum |
| `created_at` | timestamp | yes | Creation time |
| `expires_at` | timestamp | yes | Expiration/deletion deadline |

### Explicitly excluded artifact types in v1

- executable downloads
- raw HTML documents
- JavaScript files
- browser cookies/storage state
- arbitrary archives/documents/media

Such artifacts may exist transiently in the sandbox for internal detection but must not be exposed through the client API.

---

## 10. Mobile local model

Local mobile storage is separate from backend storage.

### LocalScanHistoryEntry

| Field | Type | Required | Description |
|---|---|---:|---|
| `id` | UUID/string | yes | Local identifier |
| `scanned_at` | timestamp | yes | Scan time |
| `payload_type` | enum/string | yes | Local classification |
| `payload_preview` | string | yes | Potentially redacted preview |
| `payload_sensitive` | boolean | yes | Whether full payload is treated as sensitive |
| `remote_analysis_id` | string/null | no | Backend analysis ID if submitted |
| `local_risk_notes` | JSON/array/null | no | Local heuristic observations |
| `user_notes` | string/null | no | Future optional field |

### Local requirements

- local-only by default
- no cloud synchronization in MVP
- user can delete individual/all entries
- secrets are redacted by default
- full payload storage should be minimized or opt-in if particularly sensitive

---

## 11. Derived fields and scoring inputs

The following values may be derived rather than independently stored:

- final domain
- redirect count
- cross-domain redirect count
- whether host is IP literal
- whether URL uses unusual port
- whether page requested sensitive information
- number of threat-intelligence matches

Storing redundant derived fields can simplify report generation but increases consistency requirements. The preferred approach is to store raw structured evidence and calculate risk deterministically.

---

## 12. Retention model

Every analysis job and artifact should carry expiration metadata.

```text
created_at → analysis execution → completed/failed → expires_at → deletion/anonymization
```

### Required deletion behavior

- expired screenshots deleted or inaccessible
- browser profiles deleted at job completion
- transient downloads deleted at job completion
- metadata expired according to policy
- cleanup failures visible through operational monitoring

### Hash-based long-term statistics

If long-term aggregate statistics are needed, prefer non-reversible canonical URL hashes without paths/query strings or aggregate counters that cannot reveal scanned destinations.

---

## 13. Database implementation guidance

### PostgreSQL mapping

Suggested relational tables:

```text
analysis_jobs
redirect_records
analysis_indicators
threat_intel_matches
tls_summaries
page_summaries
report_artifacts
```

Use foreign keys and cascading behavior carefully. Deletion must respect privacy and audit requirements.

### Redis usage

Redis may contain short-lived:

- queue data
- deduplication keys
- job-status acceleration
- rate-limit state
- threat-intel cache entries

Redis should not be the sole long-term record unless explicitly designed for persistence.

### Object storage

Screenshots and other approved binary artifacts belong in object or file storage, not relational rows.

---

## 14. Data validation invariants

The implementation should enforce these invariants:

- A completed analysis must have `completed_at`.
- A failed analysis must have an error code.
- `risk_level` must be `unknown` if analysis evidence is insufficient.
- `expires_at` must always be present.
- artifact expiration must not exceed configured maximum retention.
- redirect sequences must be unique within an analysis.
- public API responses must not expose worker internals or storage keys.
- raw target downloads must never be exposed as report artifacts.

---

## 15. Schema evolution

Use `report_version` to manage report-generation changes.

Rules:

- Additive optional fields are preferred.
- Existing fields should not change type or meaning within API v1.
- Mobile clients must tolerate unknown fields.
- Major incompatible changes require a new API version or migration plan.

---

## 16. Data-model open questions

1. Should query strings be stored in full for short-term analysis reports, or redacted after scoring?
2. Should the data model support user feedback on false positives/negatives?
3. Should artifacts support encrypted-at-rest envelope keys separate from database credentials?
4. Is PostgreSQL required in the first implementation milestone, or is a Redis-only prototype acceptable temporarily?
5. Should local mobile history store full payloads at all for sensitive types, or only type/preview/metadata?
