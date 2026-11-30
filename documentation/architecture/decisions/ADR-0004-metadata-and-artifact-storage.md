# ADR-0004: Metadata and artifact storage

**Status:** Superseded by ADR-0006  
**Date:** 2026-11-30  
**Decision owners:** Engineering and privacy

---

## Supersession note

This decision was written before the product scope was clarified as a simple privacy-preserving scanner with no durable backend user data and local-only mobile persistence. It is preserved for historical context but is no longer the active storage decision. See `ADR-0006-ephemeral-storage-no-backend-database.md` and `ADR-0007-local-only-sqlite-persistence.md`.

## Context

The analysis system produces two different kinds of data:

1. Structured metadata such as job state, redirect chains, TLS summaries, indicators, risk results, and timestamps.
2. Binary or large artifacts such as screenshots.

The data is potentially sensitive and intentionally temporary. The system needs a storage design that supports querying/reporting while respecting expiration and separation of concerns.

## Decision

Use PostgreSQL for durable analysis metadata and object/file storage for approved binary artifacts.

Redis may be used for queue state, short-lived cache entries, rate limiting, and deduplication, but it will not be the sole long-term report store.

Local ephemeral filesystem storage is acceptable for development artifacts. Production artifacts should use S3-compatible object storage or an equivalent controlled object-store mechanism.

## Alternatives considered

### Redis-only storage

Rejected beyond small prototypes because it weakens auditing, relational querying, schema evolution, retention workflows, and recovery semantics.

### PostgreSQL-only storage including screenshots

Rejected as the target design because screenshots are binary objects and are better managed through object storage lifecycle mechanisms. Storing them in relational rows complicates backup size and artifact management.

### Local filesystem production storage

Not preferred for production because it complicates replication, cleanup, scaling, access control, and recovery. It may still be acceptable in a single-node demonstration deployment if expiration and access controls are explicit.

### No persistent metadata

Rejected because debugging, report retrieval, retention enforcement, and abuse analysis become difficult. Some structured metadata is necessary even if retention is short.

## Consequences

### Positive

- clear separation of structured metadata and binary artifacts
- relational constraints for report integrity
- object lifecycle rules can enforce artifact expiration
- Redis remains focused on queue/cache responsibilities
- retention/deletion workflows easier to reason about

### Negative

- more infrastructure than a Redis-only prototype
- backup policies must account for intentionally temporary data
- deletion correctness requires operational monitoring
- PostgreSQL/object-store credentials require least-privilege design

### Required controls

- every job and artifact has expiration metadata
- screenshots are not publicly exposed by default
- object keys are random/non-user-controlled
- raw downloads/HTML are not stored as client-accessible artifacts
- backups do not silently defeat retention commitments
- cleanup failures are monitored

## Implementation notes

Expected logical stores:

```text
PostgreSQL
├── analysis_jobs
├── redirect_records
├── analysis_indicators
├── threat_intel_matches
├── tls_summaries
├── page_summaries
└── report_artifacts metadata

Object/file storage
└── screenshots and other approved binary artifacts

Redis
├── queue broker state
├── deduplication keys
├── rate-limit state
└── short-lived caches
```

## Reversal criteria

This decision should be reconsidered if:

- operational simplicity is proven more important than durability for an early prototype
- deployment constraints make PostgreSQL impractical
- artifact volume is so small that a simpler single-node design is sufficient temporarily

Any simplification must still preserve expiration, privacy, and artifact-access controls.
