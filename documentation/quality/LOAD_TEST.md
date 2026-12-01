# Backend load test results

> Phase 14 artifact. Measured 2026-12-01 against the production-configuration Compose
> stack (1 worker, `dramatiq --processes 1 --threads 1`, all hardening enabled) using
> `backend/scripts/load_test.py` (reusable) plus a targeted queue-depth probe.
> Target URL: `https://example.com` through the egress proxy.

## Methodology notes

- **Deduplication affects methodology.** The API reuses the existing job for identical
  canonical URLs that are still queued/running (correct, documented behavior). An early
  version of this test submitted identical URLs and inadvertently measured one job —
  caught because completion latencies were physically impossible for a serial worker.
  All numbers below use unique query strings so every submission is a real job.
- Single-client tests are bounded by the per-client rate limit (10 analyses/minute);
  multi-client aggregate load was not simulated (would require multiple source IPs).

## Results

### Burst beyond the rate limit (15 rapid submissions)

| Outcome | Count |
|---|---|
| Accepted (202) | 9 — the window already contained 1 baseline request, so 9 of the 10/min budget remained |
| Rejected (429) | 6 |
| Other/error responses | 0 |

**Backpressure signaling works exactly as designed**: excess load is rejected cleanly
with 429, never silently queued or erroring.

### Sustained at-limit submission (27 submissions at 9/min over 3 minutes)

| Metric | Value |
|---|---|
| Completed | 19/19 accepted — zero lost, zero failed, zero timed out |
| Baseline service time (empty queue) | 4.0–6.0 s per analysis |
| End-to-end latency, steady state | median 6.0 s, max 6.1 s |
| Queue wait in steady state | ~0 s |

Steady-state queue wait is zero because the rate limit (10/min) is at or below the
worker's service rate (~12/min at ~5 s/job) — a single client cannot backlog the queue
no matter how long it runs. This is a deliberate equilibrium: **the rate limiter is the
first layer of backpressure, and it is correctly calibrated below service capacity.**

### Queue-depth probe (8 unique jobs submitted in one burst)

Completion latencies form a near-perfect arithmetic progression:

| Completion order | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|
| Latency (s) | 4.6 | 9.4 | 14.0 | 18.5 | 23.0 | 27.5 | 33.7 | 39.7 |

~5.0 s per queue position — position N completes at ≈ N × service time, exactly what a
serial FIFO worker must produce. All 8 jobs completed; none lost or reordered.
**The queue absorbs bursts correctly: depth converts into bounded, linear,
client-visible latency rather than loss or corruption.**

## Conclusions

1. Backpressure operates at two independent layers, both verified: rate limiting (429
   signaling) at the edge, FIFO queue absorption in the middle.
2. The serial worker's throughput is ~12 analyses/minute for lightweight pages; heavy or
   slow pages cost more (navigation timeout caps at 30 s). Scaling guidance in
   DEPLOYMENT.md §14 (add worker replicas) remains the correct lever for multi-client load.
3. No job loss, duplication, or corruption under any tested condition.
4. One caveat worth noting in operations: because identical in-flight URLs dedupe to one
   job, many users scanning the same viral link simultaneously cost the backend only one
   analysis — a accidental but real amplification-resistant property.

## Reproducing

```bash
cd backend
python scripts/load_test.py --sustained-minutes 3 --rate-per-minute 9
# report written to scripts/load_test_report.json
```
