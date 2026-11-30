# ADR-0006: Ephemeral storage with no backend database

**Status:** Accepted  
**Date:** 2026-11-30  
**Supersedes:** ADR-0004  
**Decision owners:** Product, engineering, and privacy

---

## Context

The initial storage decision assumed durable analysis metadata in PostgreSQL and object/file storage for report artifacts. After further product clarification, that model is heavier than the desired application.

The intended product is closer to a simple built-in QR scanner:

- scan and inspect without automatic actions
- no user accounts
- no server-side scan history
- no cloud synchronization
- no durable database of scanned URLs or reports
- backend sessions/history are not intentionally preserved
- scan history/report persistence exists only locally on the mobile device, using SQLite/files as defined in ADR-0007

The backend still needs temporary state while an analysis is queued, running, and briefly retrievable. That state is operational and ephemeral; it is not a user database.

## Decision

Do not use PostgreSQL or another durable backend database for the target product.

Use Redis or an equivalent short-lived store for:

- queue broker state
- temporary analysis job status
- temporary report JSON
- deduplication keys
- rate-limit/backpressure state
- size-capped screenshot bytes with aggressive TTLs

Use local-only SQLite/`sqflite` on the mobile device for scan history/report persistence as defined in ADR-0007. Session-only/no-history use must remain available.

Do not deploy object storage in the simple MVP unless Redis screenshot memory usage or scale makes it necessary. Introducing object storage later would be a scaling decision, not a change into a persistent user-data product.

## Alternatives considered

### PostgreSQL for durable analysis metadata

Rejected for the target product because it creates unnecessary persistence, operational complexity, backup/retention concerns, and a stronger expectation of stored user activity.

### Redis-only ephemeral state

Accepted. Redis is already needed for queueing and can hold short-lived report state. This is appropriate because scan reports are intended to expire quickly.

### Local filesystem/object storage for screenshots

Deferred. It adds operational complexity that is unnecessary if screenshots are compressed, size-capped, and expire quickly. It may be revisited for scale.

### No backend state at all

Rejected because asynchronous job coordination and report retrieval still require temporary state. Purely synchronous browsing would couple client requests too tightly to slow or unreliable analysis jobs.

## Consequences

### Positive

- simpler infrastructure
- stronger privacy posture
- no durable scan-history database to protect or breach
- reduced backup and migration complexity
- deployment closer to a lightweight scanner utility
- natural alignment with short-lived analysis reports

### Negative

- reports cannot be recovered after expiration
- Redis memory must be managed carefully, especially for screenshots
- debugging historical analyses is limited
- scaling/compliance requirements may eventually require a more elaborate design
- Redis persistence/backups must be configured carefully so ephemeral data does not accidentally become durable scan history

### Required controls

- every report/screenshot key has a TTL
- screenshots are compressed and size-capped
- browser workspaces/downloads are deleted immediately after each job
- Redis is not publicly exposed
- Redis persistence is not used to create long-term scan history
- local mobile history/report persistence is local-only, user-visible, and user-deletable
- no user account or cloud synchronization functionality is added without a new ADR and privacy review

## Implementation notes

Recommended temporary keys:

```text
analysis:{id}:report       JSON report/state, short TTL
analysis:{id}:screenshot   capped PNG/JPEG bytes, short TTL
analysis:{id}:lock         optional worker ownership/heartbeat lock
url:{canonical_hash}:job   optional deduplication key, short TTL
```

Recommended mobile storage:

```text
settings/preferences      shared_preferences or platform equivalent
local scan history        local SQLite/sqflite and private files only
```

## Reversal criteria

This decision should be revisited only if the product intentionally adds one of the following:

- user accounts
- synchronized scan history
- report sharing
- durable report archives
- organizational dashboards
- long-term abuse/evidence retention requirements

Any such change is a significant product and privacy change, not merely a storage optimization.
