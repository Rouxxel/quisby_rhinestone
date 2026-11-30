# ADR-0007: Local-only SQLite persistence and storage management

**Status:** Accepted  
**Date:** 2026-11-30  
**Decision owners:** Product, engineering, and privacy

---

## Context

The product should remain simple and privacy-preserving: no user accounts, no cloud synchronization, no server-side scan history, and no durable backend database. At the same time, completely session-only behavior can be inconvenient. Users may want to revisit prior scan outcomes after temporary backend reports expire.

Local persistence is therefore useful if it remains transparent and controlled by the user. It also introduces a concrete product obligation: users must be able to understand how much space the app consumes and delete local data without needing server support.

The target mobile persistence requirements are:

- scan history stored only on-device
- locally retained report summaries/details available after backend expiration
- screenshot/artifact caching bounded and visible
- a dedicated Data & Storage screen
- individual, category-level, cache, all-scan/report-content deletion, and separately confirmed app reset
- configurable local retention and storage caps
- session-only/no-history mode remains available
- no cloud synchronization or account dependency

## Decision

Implement local persistence as a first-class mobile feature using:

- SQLite through `sqflite` for structured scan-history entries, local report copies, artifact metadata, and relational deletion behavior
- `shared_preferences` for simple retention/privacy settings
- `path_provider` and application-private files for screenshots/artifacts
- a dedicated Data & Storage screen for storage visibility and deletion controls

Do not store large screenshot artifacts as ordinary SQLite blobs by default. Store artifact bytes as files in application-private storage and keep their paths, sizes, timestamps, and ownership relationships in SQLite.

Do not use cloud synchronization or a backend database for this feature. Backend state remains ephemeral as defined in ADR-0006.

## Alternatives considered

### Session-only/in-memory history

Rejected as the sole product behavior because users lose useful scan outcomes and cannot revisit prior reports. It remains an important optional mode, but not the only mode.

### Cloud-synchronized history

Rejected because it conflicts with the desired simple privacy posture, requires accounts or device identity, creates server-side user data, and significantly expands privacy/security obligations.

### SQLite blobs for screenshots

Rejected as the default. Large binary blobs make database size growth, backup behavior, deletion, and storage measurement harder to reason about. Application-private files with SQLite metadata are simpler.

### File-only JSON storage

Rejected for structured history because querying, ordering, migrations, cascading deletion, and relational consistency become manual implementation work.

### Platform key-value storage only

Rejected because scan history and report associations are relational and grow over time. Key-value storage is appropriate only for simple settings.

## Consequences

### Positive

- users can revisit prior scan outcomes after backend expiration
- no server-side user database or account system is required
- storage usage can be transparent and measurable
- deletion can be implemented locally without backend coordination
- SQLite provides mature transactions, indexes, migrations, and querying
- artifact files can be size-capped and evicted independently

### Negative

- local data can contain sensitive URLs and payload previews
- device theft, unauthorized physical access, mobile malware, or platform backups may expose local data
- deletion is application-level deletion, not forensic secure erasure
- database/file consistency must be tested carefully
- migrations become part of app maintenance
- local storage caps and cleanup can confuse users if not explained clearly

### Required controls

- Data & Storage screen shows total and category-level local usage
- users can delete individual entries, cached screenshots/artifacts, scan history/report copies, temporary cache, or all scan/report content; resetting app preferences is a separate clearly labeled action
- deleting entries removes associated SQLite rows and artifact files consistently
- orphaned artifact files are detectable and cleanable
- retention duration and screenshot/artifact caps are configurable; the recommended starting defaults are 30 days and 50 MB
- oldest screenshots/artifacts are evicted before basic history entries when a storage cap is reached
- sensitive non-URL payload secrets are redacted or omitted from persistent history
- session-only mode writes nothing to persistent scan history
- no scan contents are synchronized or uploaded merely because local persistence exists
- production logging does not expose local database contents
- bulk deletion considers SQLite vacuuming so reclaimed space is visible
- Android/iOS cloud-backup behavior for scan data is explicit; sensitive local history/artifacts should be excluded where platform controls permit
- deletion and migration behavior are covered by automated tests

## Implementation notes

Recommended local data split:

```text
SQLite database
├── scan_entries
├── local_analysis_reports
└── local_artifacts

Application-private files
├── screenshots/
├── thumbnails/
└── temporary cache/
```

The Data & Storage screen should compute usage live from the database file, artifact files, and temporary cache. It should not rely on a stale analytics snapshot.

## Reversal criteria

This decision should be revisited if:

- the product intentionally adds accounts or synchronized history
- platform backup/encryption behavior creates unacceptable privacy exposure
- SQLite migration complexity becomes disproportionate to the product's simplicity
- users need explicit encrypted history or stronger local-data protection
- scan history is removed entirely in favor of session-only behavior

Any move toward cloud synchronization is a major product/privacy change requiring a new ADR.
