# ADR-0003: Queue technology

**Status:** Accepted  
**Date:** 2026-11-30  
**Decision owners:** Engineering

---

## Context

URL analysis jobs are resource-intensive and must not run inside the public FastAPI request path. The system needs a queue so browser analysis can happen in separate workers with independent scaling, isolation, and failure behavior.

The desired MVP properties are:

- simple operational model
- separate worker processes/containers
- retry/failure visibility
- compatibility with Python
- low infrastructure complexity
- easy migration to stronger isolation later

## Decision

Use Redis-backed Dramatiq as the initial task-queue technology.

Redis will act as the broker. Short-lived analysis metadata and report state may also use Redis TTL keys, but they are temporary coordination/report data rather than a durable user database.

## Alternatives considered

### Celery

Celery is mature and widely deployed. It remains an acceptable alternative. It was not selected initially because the desired MVP favors a smaller conceptual model and Celery deployments often introduce additional operational complexity.

### Redis Queue (RQ)

RQ is simple and mature. It remains a reasonable fallback, particularly if Dramatiq licensing, behavior, or Windows/development concerns become problematic.

### arq

Not selected because the project is currently in maintenance-only mode, making it less attractive as a new foundational dependency despite its asyncio-friendly design.

### Custom Redis queue

Rejected. A custom queue would appear simple initially but would require reinventing retries, worker lifecycle handling, failure semantics, backpressure, and observability.

### RabbitMQ-backed queue

Deferred. RabbitMQ is robust but unnecessary for the initial scale and adds another broker system to operate.

## Consequences

### Positive

- clear separation between API and workers
- mature distributed task processing model
- Redis infrastructure can also support controlled caching/deduplication
- simpler than introducing a larger broker ecosystem immediately
- workers can be deployed in separate containers or hosts

### Negative

- Redis becomes critical operational infrastructure
- queue contents may contain sensitive URLs or job references and require protection
- Dramatiq licensing and operational behavior must be reviewed
- job retries must be designed carefully to avoid amplifying abuse or repeatedly contacting hostile destinations

### Required implementation rules

- queue messages should contain job IDs and minimal payloads rather than unnecessary report data
- workers must validate jobs independently
- retry count must be strictly limited
- repeated hostile navigation must not be infinitely retried
- queue depth and failure metrics are mandatory
- queue access must be private and least-privilege

## Reversal criteria

This decision should be reconsidered if:

- Redis cannot meet durability/reliability requirements
- licensing is unacceptable
- operationally significant job loss occurs
- the team already has stronger Celery/RabbitMQ expertise
- worker isolation requirements make a different execution system preferable
