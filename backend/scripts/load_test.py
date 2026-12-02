"""Load test for the Quisby-Rhinestone analysis backend.

Runs against a live Compose stack (default http://localhost:8000) and verifies:

- Phase A (burst): submitting beyond the per-client rate limit produces 429
  backpressure signaling rather than silent queueing or errors.
- Phase B (sustained): submitting at the configured rate limit for several
  minutes — every accepted analysis reaches a terminal state (completed/failed),
  none are lost, and end-to-end latency is measured.
- Backpressure observation: queue wait time is derived by subtracting a baseline
  single-analysis processing time from end-to-end latency; growth during the
  sustained phase shows backlog accumulation, and the drain after submissions
  stop shows recovery.

Usage: python scripts/load_test.py [--base-url http://localhost:8000]

Writes a JSON report to scripts/load_test_report.json.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import statistics
import time
from datetime import UTC, datetime
from pathlib import Path
from typing import TypedDict

import httpx

TARGET_URL = "https://example.com"
REPORT_PATH = Path(__file__).parent / "load_test_report.json"


class WaitResult(TypedDict):
    """Terminal-state timing for one analysis."""

    id: str
    status: str
    latency: float


async def submit(client: httpx.AsyncClient) -> tuple[int, str | None]:
    """Submit one analysis; return (status_code, analysis_id)."""
    try:
        r = await client.post("/api/v1/analyses", json={"url": TARGET_URL}, timeout=10)
        if r.status_code == 202:
            return 202, r.json().get("analysisId")
        return r.status_code, None
    except Exception:
        return 0, None


async def wait_terminal(client: httpx.AsyncClient, analysis_id: str, deadline_seconds: float = 600) -> WaitResult:
    """Poll until the analysis reaches a terminal state; return timing details."""
    start = time.monotonic()
    while time.monotonic() - start < deadline_seconds:
        try:
            r = await client.get(f"/api/v1/analyses/{analysis_id}", timeout=10)
            if r.status_code == 200:
                body = r.json()
                status = body.get("status")
                if status in ("completed", "failed", "rejected"):
                    return {
                        "id": analysis_id,
                        "status": status,
                        "latency": time.monotonic() - start,
                    }
        except Exception as exc:  # transient poll failure; keep waiting until the deadline
            print(f"  poll error for {analysis_id}: {exc}")
        await asyncio.sleep(2)
    return {"id": analysis_id, "status": "timeout", "latency": deadline_seconds}


async def baseline(client: httpx.AsyncClient) -> float:
    """Measure single-analysis processing time with an empty queue."""
    code, aid = await submit(client)
    if code != 202 or not aid:
        raise RuntimeError(f"baseline submission failed: {code}")
    result = await wait_terminal(client, aid)
    return result["latency"]


async def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--base-url", default="http://localhost:8000")
    parser.add_argument("--sustained-minutes", type=float, default=3.0)
    parser.add_argument("--rate-per-minute", type=float, default=9.0)
    args = parser.parse_args()

    report: dict[str, object] = {"started_at": datetime.now(UTC).isoformat(), "config": vars(args)}

    async with httpx.AsyncClient(base_url=args.base_url) as client:
        # Baseline processing time with an empty queue
        print("measuring baseline processing time...")
        base = await baseline(client)
        report["baseline_seconds"] = base
        print(f"  baseline: {base:.1f}s")

        # Phase A: burst beyond the rate limit (10/minute configured)
        print("phase A: bursting 15 submissions (limit is 10/min)...")
        results = await asyncio.gather(*(submit(client) for _ in range(15)))
        accepted = sum(1 for code, _ in results if code == 202)
        rejected_429 = sum(1 for code, _ in results if code == 429)
        other = [code for code, _ in results if code not in (202, 429)]
        report["burst"] = {"accepted": accepted, "rejected_429": rejected_429, "other_codes": other}
        print(f"  accepted={accepted} 429s={rejected_429} other={other}")
        burst_ids = [aid for code, aid in results if code == 202 and aid]

        # Wait for burst analyses to drain before the sustained phase
        print("  waiting for burst analyses to reach terminal state...")
        await asyncio.gather(*(wait_terminal(client, aid) for aid in burst_ids))

        # Phase B: sustained submission at the configured rate
        interval = 60.0 / args.rate_per_minute
        count = int(args.sustained_minutes * args.rate_per_minute)
        print(f"phase B: {count} submissions at {args.rate_per_minute}/min...")
        submitted: list[tuple[str, float]] = []
        submit_failures = 0
        waiters: list[asyncio.Task[WaitResult]] = []
        for i in range(count):
            t0 = time.monotonic()
            code, aid = await submit(client)
            if code == 202 and aid:
                submitted.append((aid, time.monotonic()))
                waiters.append(asyncio.create_task(wait_terminal(client, aid)))
            else:
                submit_failures += 1
            if (i + 1) % 5 == 0:
                print(f"  submitted {i + 1}/{count} (failures={submit_failures})")
            elapsed = time.monotonic() - t0
            await asyncio.sleep(max(0, interval - elapsed))

        report["sustained"] = {"submitted": len(submitted), "submit_failures": submit_failures}

        print("  all submitted; waiting for terminal states (queue drain)...")
        outcomes = list(await asyncio.gather(*waiters))

        completed = [o for o in outcomes if o["status"] == "completed"]
        failed = [o for o in outcomes if o["status"] in ("failed", "rejected", "timeout")]
        latencies = [o["latency"] for o in completed]
        report["outcomes"] = {
            "completed": len(completed),
            "failed_or_timeout": len(failed),
            "lost": len(submitted) - len(outcomes),
        }
        if latencies:
            queue_waits = [max(0.0, lat - base) for lat in latencies]
            report["latency_seconds"] = {
                "min": min(latencies),
                "median": statistics.median(latencies),
                "p90": sorted(latencies)[int(len(latencies) * 0.9) - 1],
                "max": max(latencies),
                "mean": statistics.mean(latencies),
            }
            report["queue_wait_seconds"] = {
                "median": statistics.median(queue_waits),
                "max": max(queue_waits),
                "grew_during_test": max(queue_waits) > statistics.median(queue_waits) * 1.5,
            }
        report["finished_at"] = datetime.now(UTC).isoformat()

    REPORT_PATH.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"\nreport written to {REPORT_PATH}")
    keys = ("baseline_seconds", "burst", "outcomes", "latency_seconds", "queue_wait_seconds")
    print(json.dumps({k: v for k, v in report.items() if k in keys}, indent=2))


if __name__ == "__main__":
    asyncio.run(main())
