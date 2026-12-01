# Performance measurements

> Phase 14 artifact. Measured 2026-12-01 with `test/performance_benchmark_test.dart`
> (reproducible: `flutter test test/performance_benchmark_test.dart`, output line
> `PERFORMANCE={...}`).

## Methodology and caveats

Measurements use the real SQLite engine via `sqflite_common_ffi` on the Windows
development host, with a database seeded to **2000 scan entries** (every 10th carrying a
full report copy with indicators and redirect hops). These are **not device numbers** —
a mid-range Android phone will be slower in absolute terms — but they validate the
scaling behavior of the queries and export pipeline, which is where performance bugs
actually live. Real-device confirmation remains an open Phase 14 task.

## Results

| Measurement | Value | Interpretation |
|---|---|---|
| Database size at 2000 entries | 2.33 MB | ~1.2 KB/entry average; years of heavy use fit in tens of MB |
| History list page fetch (50 rows, indexed) | 1–2 ms | Paginated (limit 50); the UI never loads all rows |
| Detail lookup (entry + report + indicators + hops) | 7 ms | Instant for tap-to-open |
| Payload classification | ~12 µs/payload | 8000 classifications of 8 payload types in 96 ms — scan-to-result latency is dominated by camera/decode, never parsing |
| Full-archive export (2000 entries → ZIP) | 2.85 s, 267 KB | Linear in entries; even 10k entries ≈ 15 s worst case |
| Storage usage summary | 5 ms | Settings screen feels instant |
| Write throughput while seeding | ~7 ms/scan | Includes classification, redaction, artifact bookkeeping |

## Conclusions

- **No scaling problems found** in the persistence or export paths: indexes cover the
  history queries, pagination caps memory, and export streams rows in constant memory.
- Scan-to-result latency on-device is bounded by camera frame acquisition and decoding,
  not by classification or persistence (both sub-millisecond-to-single-digit-ms).
- Cold start could not be measured meaningfully off-device; it depends on Flutter engine
  warmup and is best measured with `flutter run --profile` on a physical device — open
  Phase 14 task.
