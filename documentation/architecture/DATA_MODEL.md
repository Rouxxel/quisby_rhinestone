# Data Model

## Safe QR Scanner

**Document status:** Revised for ephemeral backend state plus local-controlled mobile persistence  
**Scope:** Temporary backend analysis jobs, reports, indicators, redirects, screenshot artifacts, and local-only mobile persistence

---

## 1. Purpose

This document defines the target data model for Safe QR Scanner under the simplified product direction:

- no user accounts
- no cloud scan history
- no durable backend user database
- no permanent server-side reports
- backend data exists only while an analysis is active or temporarily retrievable
- scan history and local report copies are stored only on the mobile device using SQLite/files
- users can inspect local storage consumption and delete local data

The model is designed around three principles:

1. Backend analysis data is temporary operational state, not a user data store.
2. Reports must be explainable through structured evidence while they exist.
3. Sensitive artifacts and active/downloaded content must expire or be deleted quickly.

---

## 2. High-level model

```text
EphemeralAnalysisJob
├── embedded RedirectRecord[]
├── embedded AnalysisIndicator[]
├── embedded ThreatIntelMatch[]
├── zero or one TlsSummary
├── zero or one PageSummary
└── zero or one temporary ScreenshotArtifact reference

LocalScanHistoryEntry (mobile-only SQLite)
├── zero or one LocalAnalysisReportCopy
└── zero or more LocalArtifact records/files
```

There are no relational backend tables in the MVP model. Report data can be represented as validated JSON documents stored temporarily in Redis or an equivalent ephemeral store.

---

## 3. EphemeralAnalysisJob

The central logical object representing one URL analysis request.

### Fields

| Field | Type | Required | Description |
|---|---|---:|---|
| `id` | string/UUID/ULID | yes | Random, non-sequential public identifier |
| `status` | enum | yes | `queued`, `running`, `completed`, `failed`, `expired`, `rejected` |
| `input_url` | string | yes | URL submitted by client, treated as sensitive |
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
| `expires_at` | timestamp | yes | Expiration deadline |

### Privacy notes

- `input_url` and `final_url` may contain sensitive query parameters or tokens.
- full URLs should not be copied into logs or analytics merely because they exist in this model.
- `canonical_url_hash` should be used for deduplication where possible.

---

## 4. Temporary Redis representation

A simple implementation can store the job/report as one JSON value plus a separate binary screenshot value.

Example keys:

```text
analysis:{id}:report       JSON report/state, short TTL
analysis:{id}:screenshot   capped PNG/JPEG bytes, short TTL
analysis:{id}:lock         optional worker ownership/heartbeat lock
url:{canonical_hash}:job   optional deduplication key, short TTL
```

These keys are not a user database. They are transient coordination and report-delivery state.

### TTL expectations

- active/complete report state: minutes, generally no more than 30–60 minutes
- screenshot: minutes, generally no more than 30–60 minutes
- deduplication key: shorter than or equal to report TTL
- queue payload: deleted when processed according to queue semantics

Exact TTLs should be configurable and documented in the privacy materials.

---

## 5. Embedded report evidence

Because the report is temporary and relatively small, evidence can be embedded in the report JSON instead of split into relational tables.

### 5.1 RedirectRecord

| Field | Type | Required | Description |
|---|---|---:|---|
| `sequence` | integer | yes | Zero-based redirect sequence |
| `url` | string | yes | URL for this hop, treated as sensitive |
| `statusCode` | integer/null | no | HTTP response status |
| `responseTimeMs` | integer/null | no | Timing evidence |
| `policyBlocked` | boolean | yes | Whether this hop was stopped by policy |

### 5.2 AnalysisIndicator

| Field | Type | Required | Description |
|---|---|---:|---|
| `code` | string | yes | Stable machine-readable indicator code |
| `category` | enum | yes | `destination`, `transport`, `page_behavior`, `reputation`, `content`, `analysis_quality` |
| `severity` | enum | yes | `info`, `low`, `medium`, `high` |
| `confidence` | enum | yes | `low`, `medium`, `high` |
| `message` | text | yes | User-readable explanation |
| `technicalDetails` | object/null | no | Optional structured details |

### 5.3 ThreatIntelMatch

| Field | Type | Required | Description |
|---|---|---:|---|
| `source` | string | yes | Provider/feed identifier |
| `matchType` | string | yes | e.g. `malware_url`, `phishing_url`, `malicious_domain` |
| `matchedValue` | string | yes | URL/domain/value that matched; sensitive |
| `confidence` | enum | yes | `low`, `medium`, `high` |
| `reference` | string/null | no | Provider reference or listing identifier |
| `observedAt` | timestamp | yes | Lookup time |

### 5.4 TlsSummary

| Field | Type | Required | Description |
|---|---|---:|---|
| `valid` | boolean | yes | Whether validation succeeded |
| `issuer` | string/null | no | Issuer summary |
| `subject` | string/null | no | Subject summary |
| `validFrom` | timestamp/null | no | Certificate validity start |
| `expiresAt` | timestamp/null | no | Certificate expiration |
| `protocol` | string/null | no | TLS protocol if captured |
| `error` | string/null | no | Safe validation/navigation error category |

### 5.5 PageSummary

| Field | Type | Required | Description |
|---|---|---:|---|
| `title` | string/null | no | Page title |
| `visibleTextSummary` | text/null | no | Limited visible-text evidence |
| `finalHttpStatus` | integer/null | no | Final navigation status |
| `requestsCredentials` | boolean | yes | Whether password/login-like fields were observed |
| `requestsPaymentInformation` | boolean | yes | Whether payment-like fields were observed |
| `requestsOtp` | boolean | yes | Whether one-time-code fields were observed |
| `requestedPermissions` | array | yes | Browser permissions requested |
| `downloadAttempts` | integer | yes | Count of download attempts |
| `popupCount` | integer/null | no | Observed popup count if implemented |
| `formCount` | integer/null | no | Number of forms observed |

The visible text summary must be length-limited. Raw HTML must not be stored as a client-accessible report artifact.

---

## 6. ScreenshotArtifact

The only client-accessible binary artifact in the simple MVP should be the analysis screenshot.

### Logical fields

| Field | Type | Required | Description |
|---|---|---:|---|
| `artifact_type` | enum | yes | `screenshot` |
| `content_type` | string | yes | e.g. `image/png` or `image/jpeg` |
| `size_bytes` | integer | yes | Artifact size |
| `sha256` | string/null | no | Optional integrity checksum |
| `created_at` | timestamp | yes | Creation time |
| `expires_at` | timestamp | yes | Expiration deadline |

### Storage posture

For the MVP, the screenshot bytes may be stored directly in Redis under a short-TTL key if compressed and size-capped. This avoids introducing object storage just to support temporary report previews.

If future scale or retention requirements make Redis inappropriate, object storage can be introduced through a deliberate architecture decision. It is not part of the simple baseline.

### Explicitly excluded artifacts

- executable downloads
- raw HTML documents
- JavaScript files
- browser cookies/storage state
- arbitrary archives/documents/media

These may exist transiently inside the sandbox but must not be exposed through the client API.

---

## 7. Mobile local persistence model

The mobile app intentionally supports local persistence while remaining privacy-preserving. Data stored here is local-only and must not synchronize to the backend. A session-only mode should still be available for users who do not want persistent history.

Local persistence has two storage layers:

1. SQLite/`sqflite` for structured history, report metadata, relational deletion state, and artifact references.
2. Application-private files for screenshot/artifact bytes.

Large binary artifacts should not normally be stored as SQLite blobs. SQLite should store metadata and paths so storage usage and deletion can be managed accurately.

### 7.1 LocalScanHistoryEntry

Represents one scanned QR payload.

| Field | Type | Required | Description |
|---|---|---:|---|
| `id` | UUID/string | yes | Local identifier |
| `scanned_at` | timestamp | yes | Scan time |
| `payload_type` | enum/string | yes | Local classification |
| `payload_preview` | string | yes | Potentially redacted human-readable preview |
| `payload_full` | string/null | conditional | Full payload where appropriate and permitted by settings |
| `payload_sensitive` | boolean | yes | Whether full payload is treated as sensitive |
| `remote_analysis_id` | string/null | no | Backend analysis ID if submitted; temporary and not a permanent backend reference |
| `analysis_status` | enum/string/null | no | Last known local/remote analysis state |
| `local_risk_notes` | JSON/array/null | no | Local heuristic observations |
| `is_pinned` | boolean | no | Optional future/manual preservation control |
| `created_at` | timestamp | yes | Row creation time |
| `updated_at` | timestamp | yes | Row update time |

New sensitive entries retain a redacted preview and sanitized classification and heuristic metadata. This includes Wi-Fi passwords, authenticator setup data, and URLs with recognized credential material. The raw payload and QR image are omitted. The stored digest is computed from the redacted preview instead of the original sensitive payload. The scanner rejects oversized input before writing a History entry or image. Existing rows remain readable without a migration and may still contain older retained data. History masks those previews. A stored sensitive URL can offer a redacted copy action. Only an eligible, unchanged saved target can offer analysis or browser handoff.

### 7.2 LocalAnalysisReportCopy

Represents a locally retained Quick Check or sandbox report. Sensitive copies retain status, verdict, indicator metadata, and URL origins, without a page screenshot or free-form diagnostics. Older report copies can omit Quick Check hostname findings. The process timeline stores failed Quick Check categories. When there is no stored verdict, History displays a failure if the latest completed Quick Check failed.

| Field | Type | Required | Description |
|---|---|---:|---|
| `id` | UUID/string | yes | Local report copy identifier |
| `scan_entry_id` | foreign key | yes | Owning scan-history entry |
| `remote_analysis_id` | string/null | no | Original backend analysis ID, which may expire remotely |
| `input_url` | string/null | conditional | Submitted URL, reduced to its origin for a sensitive copy |
| `final_url` | string/null | no | Final observed URL, reduced to its origin for a sensitive copy |
| `risk_score` | integer/null | no | Score displayed to user |
| `risk_level` | enum/null | no | High/suspicious/no-major-indicators/unknown |
| `confidence` | enum/null | no | Low/medium/high |
| `summary` | text/null | no | User-readable report summary |
| `report_json` | JSON/text | yes | Sanitized report details retained locally |
| `report_version` | integer | yes | Report schema version |
| `backend_expires_at` | timestamp/null | no | When the backend copy expired or is expected to expire |
| `created_at` | timestamp | yes | Local creation time |
| `updated_at` | timestamp | yes | Local update time |

The local copy allows users to revisit prior outcomes after the backend artifact expires. It must be clearly represented as a historical local record rather than a live reanalysis.

### 7.3 LocalArtifact

Represents a local artifact file such as a screenshot or thumbnail.

| Field | Type | Required | Description |
|---|---|---:|---|
| `id` | UUID/string | yes | Artifact identifier |
| `report_copy_id` | foreign key/null | no | Owning local report copy |
| `scan_entry_id` | foreign key/null | no | Optional direct scan association |
| `artifact_type` | enum/string | yes | `screenshot`, `thumbnail`, or other approved local type |
| `file_path` | string | yes | Application-private relative path |
| `mime_type` | string | yes | Image/content type |
| `byte_size` | integer | yes | Size used for storage accounting |
| `created_at` | timestamp | yes | Creation time |
| `last_accessed_at` | timestamp/null | no | Helps cache/eviction policy |
| `checksum` | string/null | no | Optional integrity/deduplication aid |

### 7.4 SQLite schema expectations

The implemented schema (version 1, `mobile/lib/data/database/app_database.dart`) uses the tables `scan_entries`, `analysis_report_copies`, `analysis_indicators`, `redirect_hops`, `local_artifacts`, `scan_process_events`, and `export_jobs`, with incremental auto-vacuum enabled. The relational shape below is the original minimal design; the implementation names the report table `analysis_report_copies`, stores artifact paths relative to the private artifacts directory, and records SHA-256, dimensions, and a storage class (`retained` or `cache`) per artifact.

The implementation should use normal SQLite capabilities:

- foreign keys with cascading deletion where appropriate
- indexes on `scanned_at`, `payload_type`, and report associations
- schema versioning/migrations through `sqflite` database versions
- transactions for multi-table deletion
- sized previews so enormous payloads cannot create unbounded database rows

A minimal relational shape is:

```text
scan_entries
├── id PRIMARY KEY
├── scanned_at
├── payload_type
├── payload_preview
├── payload_full NULL
├── payload_sensitive
├── remote_analysis_id NULL
└── local_risk_notes NULL

local_analysis_reports
├── id PRIMARY KEY
├── scan_entry_id REFERENCES scan_entries(id) ON DELETE CASCADE
├── remote_analysis_id NULL
├── input_url/final_url
├── risk_score/risk_level/confidence
├── summary
├── report_json
└── timestamps

local_artifacts
├── id PRIMARY KEY
├── report_copy_id REFERENCES local_analysis_reports(id) ON DELETE CASCADE
├── scan_entry_id REFERENCES scan_entries(id) ON DELETE CASCADE
├── artifact_type
├── file_path
├── mime_type
├── byte_size
└── timestamps
```

### 7.5 Data & Storage screen model

The dedicated Data & Storage screen does not need a separate persisted analytics model. It should compute live usage from:

- SQLite database file size
- screenshot/artifact file sizes recorded in `local_artifacts` and verified on disk
- temporary cache directory size
- miscellaneous application-private storage where attributable

Useful displayed categories:

| Category | Examples |
|---|---|
| Scan history/report metadata | SQLite rows and database overhead |
| Cached screenshots/artifacts | image files retained for reports |
| Temporary cache | incomplete/transient files safe to clear |
| Total app data | combined local footprint |

Deletion operations should distinguish:

- delete one scan entry and its associated report/artifacts
- clear screenshots/artifacts only
- clear scan history and report copies
- clear temporary cache
- delete all scan/report content
- reset application preferences as a separate, clearly labeled action

Deletion must remove database rows and files together. Orphaned files should be cleaned up opportunistically and counted as reclaimable cache/storage where appropriate. Because deleting SQLite rows does not necessarily shrink the database file, bulk deletion should trigger `VACUUM` or an incremental-vacuum strategy when appropriate so the Data & Storage screen reflects reclaimed space.

See the [platform backup configuration and evidence](../privacy/PRIVACY.md#46-platform-backups).

### 7.6 Local retention settings

Preferences govern the on-device archive. Saving is enabled by default. Users can use session-only mode, choose retention of 7, 30, or 90 days or keep scans until manual deletion, and set an artifact cap of 10, 25, 50, 100, or 250 MB. The defaults are 30 days and 50 MB. With saving enabled, a non-sensitive scan can retain an available cropped QR image. Keeping a full camera frame is opt-in.

Artifact-cap cleanup evicts older page images before QR snapshots. Age-based retention and explicit deletion govern the history rows.

---

## 8. Derived fields and scoring inputs

The following values may be derived rather than separately stored:

- final domain
- redirect count
- cross-domain redirect count
- whether host is IP literal
- whether URL uses unusual port
- whether page requested sensitive information
- number of threat-intelligence matches

Because reports are temporary, simplicity is preferable to maintaining elaborate derived persistence.

---

## 9. Retention model

```text
created → active analysis → completed/failed → short temporary retrieval window → expired/deleted
```

Required backend deletion behavior:

- expired Redis keys become inaccessible automatically
- browser profiles/workspaces deleted immediately after job completion
- transient downloads deleted immediately after job completion
- no server-side scan history is maintained
- cleanup failures and unexpected Redis growth are operationally visible

Required local deletion behavior:

- individual deletion removes scan rows, local report rows, and artifact files consistently
- “clear local data” removes SQLite history/report data and artifact files
- temporary cache deletion must not remove intentionally retained history or report copies
- retention and storage-cap cleanup run in the background and surface failures rather than silently accumulating data
- storage usage shown to the user is recalculated after deletion

---

## 10. Data validation invariants

The implementation should enforce these invariants:

- A completed analysis must have `completed_at`.
- A failed analysis must have an error code.
- `risk_level` must be `unknown` if analysis evidence is insufficient.
- `expires_at` must always be present.
- redirect sequences must be unique within an analysis.
- public API responses must not expose worker internals or Redis key names.
- raw target downloads must never be exposed as report artifacts.
- screenshot size must not exceed configured limits.

---

## 11. Schema evolution

Use `report_version` to manage report-generation changes.

Rules:

- Additive optional fields are preferred.
- Existing fields should not change type or meaning within API v1.
- Mobile clients must tolerate unknown fields.
- Major incompatible changes require a new API version or migration plan.

Because backend reports are temporary, long-term migration infrastructure is unnecessary.

---

## 12. Explicitly out of scope

The simplified target product does not include:

- server-side user accounts
- server-side scan history
- relational user tables
- persistent public/private report archives
- cloud synchronization
- durable object-storage report libraries
- long-term analytics tied to scan contents

Introducing any of these would materially change the privacy and architecture model and would require new documentation and decision records.

---

## 13. Data-model open questions

1. What exact Redis TTL should balance user convenience and privacy?
2. Should query strings be redacted even in temporary reports after scoring?
3. Should local mobile history store full payloads at all for sensitive types, or only type/preview/metadata?
4. Should screenshot bytes be capped aggressively enough for Redis memory safety?
5. Does a 50 MB screenshot/artifact cap remain appropriate after measuring real compressed screenshot sizes?

---

## 14. Implemented SQLite schema and diagrams (post-implementation reference)

> **Alignment note.** Sections 1-13 above capture the design-time model. This section
> records the schema as actually implemented by drift migrations in
> `mobile/lib/data/database/app_database.dart`. The full column reference is maintained in
> [mobile/docs/LOCAL_DATA.md](../../mobile/docs/LOCAL_DATA.md).

### 14.1 Final tables

| Table | Purpose |
|---|---|
| `scan_entries` | one row per scan: payload type, redacted preview, optional raw content for eligible non-sensitive entries, verdict cache, notes |
| `analysis_report_copies` | server report JSON copies, linked to a scan entry, `is_stale` flag when server TTL expires |
| `analysis_indicators` | flattened indicator rows for querying |
| `redirect_hops` | redirect chains per report |
| `scan_process_events` | per-scan transport/progress events for the timeline UI |
| `local_artifacts` | metadata for QR snapshots and screenshots stored as files (never in-SQLite blobs) |
| `export_jobs` | every export attempt: profile, file name, byte size, entry count, status, error |
| schema migration metadata | drift-managed version rows |

```mermaid
erDiagram
    scan_entries ||--o{ analysis_report_copies : has
    scan_entries ||--o{ scan_process_events : records
    scan_entries ||--o{ local_artifacts : may_have
    analysis_report_copies ||--o{ analysis_indicators : flattened_into
    analysis_report_copies ||--o{ redirect_hops : flattened_into
    analysis_report_copies ||--o{ local_artifacts : screenshot_linkage
    scan_entries {
        int id PK
        string payload_type
        string redacted_preview
        string full_content
        string verdict
        datetime scanned_at
    }
    analysis_report_copies {
        int id PK
        int scan_entry_id FK
        string analysis_id
        string report_json
        bool is_stale
    }
    export_jobs {
        int id PK
        string status
        string profile
        string file_name
        int byte_size
        int entry_count
        string error
    }
```

### 14.2 Server-side ephemeral lifecycle

```mermaid
flowchart LR
    POST[POST accepted] --> Q[queue key]
    Q --> ST[status key: queued]
    ST --> RUN[status: running]
    RUN --> R[report key + TTL]
    RUN --> SCR[screenshot key + TTL]
    R --> EXP[TTL expiry - key gone]
    SCR --> EXP
    EXP --> NF[GET returns 404 - indistinguishable from never existed]
```

*TTL expectations in section 4 remain accurate: report and screenshot keys carry countdown
TTLs (verified live in Phase 12); queue entries are consumed by workers. Redis keys are
random UUIDs and SHA-256 hostname hashes - no raw URLs are used as key material.*
