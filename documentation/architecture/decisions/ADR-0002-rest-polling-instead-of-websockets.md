# ADR-0002: REST polling instead of WebSockets

**Status:** Accepted  
**Date:** 2026-11-30  
**Decision owners:** Product and engineering

---

## Context

Remote URL analysis is asynchronous and may take 10–30 seconds or longer. The mobile application needs a way to learn when analysis progresses from queued/running to completed/failed.

Possible mechanisms include REST polling, WebSockets, server-sent events, or push notifications.

The MVP should remain simple, reliable, cacheable where appropriate, and easy to operate across mobile networks.

## Decision

Use RESTful asynchronous job creation followed by client polling.

The client will:

1. submit `POST /api/v1/analyses`
2. receive an analysis ID
3. poll `GET /api/v1/analyses/{id}` with backoff
4. stop after a client-defined timeout
5. allow manual retry or later checking

WebSockets, server-sent events, and push notifications are deferred.

## Alternatives considered

### WebSockets

Not selected for the MVP. WebSockets can provide lower-latency updates but add connection-management complexity, proxy compatibility concerns, scaling concerns, and more difficult mobile background handling.

### Server-sent events

Not selected for the MVP. SSE is simpler than WebSockets but still requires persistent connections and has limited benefit for a small number of analysis state transitions.

### Push notifications

Not selected for the MVP. Push notifications introduce platform complexity, privacy/token management, user permission considerations, and backend infrastructure not needed for a foreground scan flow.

### Synchronous analysis request

Rejected because browser analysis can be slow or hang until timeout. A synchronous request would create brittle client behavior and encourage excessive server connection retention.

## Consequences

### Positive

- simple API contract
- easy debugging and testing
- works through ordinary HTTPS infrastructure
- tolerant of mobile network interruptions
- no persistent server connection required
- straightforward offline/background recovery

### Negative

- slight additional request overhead
- report completion may be delayed by polling interval
- polling can add load if clients behave poorly

### Required mitigations

- use progressive backoff
- enforce client polling timeouts
- use server rate limiting/backpressure
- document polling behavior in API specification
- consider ETags/caching only if consistent with privacy and artifact sensitivity

## Reversal criteria

This decision should be reconsidered if:

- users routinely leave analyses running for long periods
- real-time progress becomes a core product feature
- polling load becomes operationally significant
- push-based completion becomes necessary for background use

Any change should preserve the REST job model as the canonical state representation.

## Addendum (2026-12-01): implemented migration path

WebSockets may replace REST polling in the future. The implemented system is already
structured so the switch requires no business-logic or UI rewrites:

- **Mobile:** `AnalysisTransport` (`submit`, `watchStatus` as a `Stream`, `fetchScreenshot`)
  is the only contract controllers and screens know. `RestPollingTransport` is selected in a
  single Riverpod provider (`analysisTransportProvider`); a `WebSocketTransport` implementing
  the same interface replaces it there and nowhere else.
- **Backend:** `AnalysisService` and `StatusPublisher` are independent of HTTP objects; the
  REST routers are thin adapters. Configuration already reserves `transports.websocket`
  (`enabled: false`, endpoint prefix `/api/v1/ws`).
- REST remains the canonical job-state representation in either case.

### Explicit migration triggers

Revisit this decision when any of these becomes measurable:

1. **Polling load:** server request volume dominated by status polls at foreseeable user
   numbers, or rate limits (120/minute default) interfering with legitimate use.
2. **Latency/battery targets:** polling backoff demonstrably missing completion-notification
   latency or radio-usage goals on mobile networks.
3. **Live progress:** product requirements for sub-state progress (navigation stages,
   redirect-by-redirect updates) rather than coarse status changes.

Migration behavior, when triggered: WebSocket pushes status updates for one analysis after
submission, REST polling remains as the fallback during migration, and both transports
represent the same status lifecycle. See the "Future WebSocket transport" sections in
`documentation/architecture/API_SPEC.md` and `documentation/architecture/ARCHITECTURE.md`.
