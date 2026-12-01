# Local data

Everything the app remembers lives on the device, in the backup-excluded application-private
directory. Nothing is synchronized, and there is no server-side history. This document describes
what is stored, how it ages out, how deletion works, and the export format.

Related: [ADR-0007](../../documentation/architecture/decisions/ADR-0007-local-only-sqlite-persistence.md)
(local-only persistence) · [DATA_MODEL §7](../../documentation/architecture/DATA_MODEL.md) ·
[Privacy design](../../documentation/privacy/PRIVACY.md)

## SQLite schema

Schema version 1, created and migrated by `lib/data/database/app_database.dart`. Migrations are
numbered, append-only steps: the database version is bumped and a new step is added; existing
steps are never edited. `PRAGMA foreign_keys = ON` and incremental auto-vacuum are enabled at
open. All timestamps are Unix milliseconds UTC.

```mermaid
erDiagram
    scan_entries ||--o{ analysis_report_copies : "has at most one"
    scan_entries ||--o{ scan_process_events : "records"
    scan_entries ||--o{ local_artifacts : "owns"
    analysis_report_copies ||--o{ analysis_indicators : "explains"
    analysis_report_copies ||--o{ redirect_hops : "traverses"
    analysis_report_copies ||--o{ local_artifacts : "screenshot"

    scan_entries {
        text id PK
        integer scanned_at
        text source
        text payload_type
        text payload_preview "redacted, capped at 500 chars"
        text payload_full "null when sensitive or oversized"
        integer payload_sensitive
        integer payload_size
        text payload_hash "sha256 over what is stored"
        text classification_json
        text local_heuristics_json
        text local_severity
        text verdict
        text remote_analysis_id
        text analysis_status
        integer is_pinned
    }
    analysis_report_copies {
        text id PK
        text scan_entry_id FK
        text remote_analysis_id
        text input_url
        text final_url
        integer risk_score
        text risk_level
        text confidence
        text summary
        text report_json "sanitized backend report"
        integer report_version
        integer captured_at
    }
    analysis_indicators {
        integer id PK
        text report_copy_id FK
        integer position
        text code
        text category
        text severity
        text confidence
        text message
    }
    redirect_hops {
        integer id PK
        text report_copy_id FK
        integer sequence
        text url
        integer status_code
    }
    local_artifacts {
        text id PK
        text scan_entry_id FK
        text report_copy_id FK
        text artifact_type "qrSnapshot fullFrame pageScreenshot thumbnail"
        text storage_class "retained or cache"
        text relative_path "never absolute"
        text mime_type
        integer byte_size
        integer width
        integer height
        text sha256
    }
    scan_process_events {
        integer id PK
        text scan_entry_id FK
        text stage
        integer occurred_at
        text detail_json
    }
    export_jobs {
        text id PK
        integer created_at
        integer completed_at
        text status
        text profile "redacted or complete"
        text file_name
        integer byte_size
        integer entry_count
        text error
    }
```

*The seven tables and their relationships. All child rows cascade-delete with their scan entry.*

Key facts:

- **Secrets are never written.** Wi-Fi passwords do not reach any table — not even
  `classification_json`. Token-like URL parameters are masked in previews.
- **Images are files, not blobs.** `local_artifacts` holds only metadata: relative path (never
  absolute), MIME type, byte size, dimensions, and SHA-256. Files live in `artifacts/` and are
  referenced by UUID filenames, so a tampered database row cannot point outside the sandbox —
  deletion validates ownership with `AppDirectories.owns(path)` first.
- **Report copies are historical.** They are labeled in the UI as captured at analysis time,
  never as live results.
- Multi-table writes and deletions run in single transactions.

## Scan persistence pipeline

```mermaid
flowchart TD
    A[QR detected in viewfinder] --> B[decoded bytes]
    B --> C[classified locally - pure and side-effect free]
    C --> D[offline link heuristics]
    D --> E{persistence enabled?}
    E -- session-only mode --> F[nothing written]
    E -- yes --> G["one transaction: entry + events + snapshot artifact"]
    G --> H{user requests sandbox analysis?}
    H -- no --> J[done]
    H -- yes --> I[remoteRequested event]
    I --> K[report copy + indicators + hops + screenshot artifact]
    K --> L[verdict updated on the entry]
```

*From detection to storage; remote analysis is always a separate, confirmed step.*

## Retention and storage-cap cleanup

Maintenance runs in the background at every app start (`data/storage_service.dart`).

```mermaid
flowchart TD
    A[app start] --> B[expire entries older than retention]
    B --> B1["retention: 7 / 30 default / 90 days or manual; pinned entries are kept"]
    B1 --> C[enforce artifact byte cap - default 50 MB]
    C --> D["evict cache-class artifacts first: page screenshots"]
    D --> E["then oldest snapshots; history rows are never evicted"]
    E --> F[delete files orphaned on disk]
    F --> G[drop artifact rows whose file is missing]
    G --> H[incremental vacuum reclaims space]
```

*Cleanup order: age first, then the size cap, then orphaned files; rows are never deleted by the cap.*

## Deletion actions

Every destructive action on the Data &amp; Storage screen asks for confirmation first and
states exactly what it removes.

```mermaid
flowchart LR
    subgraph actions
        A[delete one scan]
        B[clear images]
        C[clear history]
        D[clear temporary files]
        E[delete all scan data]
        F[reset settings]
    end
    A --> A1[entry row + cascade rows + owned files]
    B --> B1[artifact rows + files only; entries stay]
    C --> C1[all scan entries + cascades + files]
    D --> D1[contents of the temporary directory]
    E --> E1[history + reports + artifacts + export records + temporary files]
    F --> F1[preferences only; scan data untouched]
    A1 --> V[vacuum after bulk deletion]
    C1 --> V
    E1 --> V
```

*What each deletion action removes; settings reset is deliberately separate from data deletion.*

## Export format

```mermaid
sequenceDiagram
    participant U as User
    participant S as Export screen
    participant X as ExportService
    participant DB as SQLite
    participant SH as Share sheet
    U->>S: choose profile, date range, artifact options
    S->>S: complete profile requires explicit extra warning
    U->>S: Export and share
    S->>X: export(options)
    X->>DB: record export_jobs row - running
    X->>DB: read entries and child rows
    DB-->>X: rows
    X->>X: RFC 4180 CSVs + formula-injection escaping + ISO 8601 UTC
    X->>X: manifest.json + optional artifact files
    X->>DB: record completed with byte size and entry count
    X-->>S: temporary ZIP file
    S->>SH: system share sheet
    SH-->>S: sheet closed - shared or cancelled
    S->>X: delete temporary ZIP
```

*The export flow; the temporary ZIP always exists only between creation and the share sheet closing.*

The ZIP contains `manifest.json` (version, creation time, profile, filters, per-table counts,
format notes) and these RFC 4180, UTF-8, CRLF-terminated CSV tables: `scan_entries.csv`,
`analysis_reports.csv`, `analysis_indicators.csv`, `redirect_hops.csv`,
`scan_process_events.csv`, `artifacts.csv`. Timestamps are ISO 8601 UTC. Values starting with
`=`, `+`, `-`, `@`, tab, or carriage return are apostrophe-escaped so spreadsheet applications
cannot interpret them as formulas.

Two profiles exist:

- **redacted** (default): no `payload_full`, no `classification_json`/`local_heuristics_json`.
  What remains is types, verdicts, timestamps, previews (already redacted at scan time), and
  the report copies — enough for statistics and review without raw scan content.
- **complete**: adds raw payloads and classification detail, and requires an explicit extra
  warning in the UI. Wi-Fi passwords cannot appear even here because they are never stored.

## Settings that affect local data

`data/local_settings.dart` (`shared_preferences`, never SQLite):

| Setting | Values | Default |
|---|---|---|
| persistence enabled | on / off (session-only) | on |
| retention | 7, 30, 90 days, manual | 30 days |
| image storage cap | bytes | 50 MB |
| full-frame snapshots | opt-in per scan | off |
| remote-analysis disclosure seen | bool | false |

## Platform backup exclusion

Scan data never leaves the device through operating-system backups:

- **Android:** `res/xml/data_extraction_rules.xml` (12+) and `res/xml/backup_rules.xml` (≤11)
  exclude database/file/root/external domains from cloud backup and device transfer.
- **iOS:** private directories are marked with `NSURLIsExcludedFromBackupKey` through the
  `io.github.rouxxel.quisbyrhinestone/backup` platform channel.
