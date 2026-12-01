# Sandbox worker

The worker (`src/worker/`) is the only component that ever touches hostile web content. It is a
Dramatiq consumer that opens each URL in a brand-new headless Chromium and extracts passive
evidence. The API process never browses anything.

## Job lifecycle

```mermaid
flowchart TD
    A[dequeue analysis ID] --> B[claim job with heartbeat-refreshed lock]
    B --> C[mark running]
    C --> D[fresh temporary workspace - HOME TMPDIR profile]
    D --> E[launch fresh headless Chromium through egress proxy]
    E --> F[navigate; every request and redirect hop revalidated]
    F --> G[settle; capture evidence + capped JPEG screenshot]
    G --> H[consult threat intelligence - hostnames only]
    H --> I[derive indicators from evidence and catalog]
    I --> J[risk engine: score level confidence summary]
    J --> K[store report + screenshot in Redis with TTL]
    K --> L[destroy browser profile and workspace]
    B -. worker dies .-> M[lock expires; job ends failed worker_lost]
    F -. policy violation .-> N[abort and record indicator]
```

*Every job is isolated: fresh browser, fresh profile, fresh workspace, all destroyed afterwards.*

## Isolation settings

Defense in depth, outside-in:

1. **Networks** — the worker sits on the internal-only `sandbox` network with no direct route
   to the internet or the control plane. Its only way out is the egress proxy.
2. **Container** — non-root user, `cap_drop: ALL`, `no-new-privileges`, read-only root
   filesystem, writable space limited to tmpfs and the per-job workspace, custom seccomp
   profile (`docker/worker/seccomp_profile.json`) that permits exactly what Chromium's sandbox
   needs (user namespaces, `chroot`) and nothing more.
3. **Chromium's own sandbox** — enabled (`worker.chromium_sandbox = true`). Renderer processes
   run in separate user namespaces. Never disable this outside a gVisor deployment; see
   [ADR-0008](../../documentation/architecture/decisions/ADR-0008-gvisor-evaluation.md).
4. **Per-job isolation** — each analysis gets a fresh browser process, profile, and temporary
   workspace, all destroyed afterwards. No cookies, storage, or state survive between jobs.
5. **Resource bounds** — navigation timeout, redirect cap, response-byte cap, screenshot cap,
   settle-time cap, and Compose-level memory/CPU/pids limits.

Optional stronger isolation for production Linux hosts: `docker-compose.gvisor.yml` runs the
worker under gVisor (`runsc`).

## Per-request SSRF validation

The application-layer validation before queueing is only the first of three independent layers.
Inside the worker, Chrome DevTools `Fetch` interception pauses **every** request — the main
document, every redirect hop, client-side redirects, and subresources — and checks it against
the destination policy before allowing it:

```mermaid
flowchart TD
    A[request paused by Fetch interception] --> B{scheme http or https?}
    B -- no --> X[abort and count]
    B -- yes --> C{port 80 or 443?}
    C -- no --> X
    C -- yes --> D{hostname not blocked?}
    D -- no --> X
    D -- yes --> E{resolve; destination in blocked networks?}
    E -- yes --> X
    E -- no --> F[allow request to continue]
    X --> G[record blocked_network_requests indicator]
```

*Every navigation, redirect hop, and subrequest is revalidated; a blocked main document aborts the analysis.*

The third layer is the egress proxy, which independently refuses private/loopback/link-local/
metadata/reserved destinations and non-web ports — verified live against the running stack.

## Analysis status lifecycle

```mermaid
stateDiagram-v2
    [*] --> queued: POST accepted
    queued --> running: worker claims job
    running --> completed: report stored
    running --> failed: error timeout or worker lost
    queued --> rejected: destination policy or unsupported URL
    running --> rejected: navigation blocked by policy
    completed --> expired: TTL elapses
    failed --> expired: TTL elapses
    rejected --> expired: TTL elapses
    expired --> [*]
```

*Terminal states expire with the report TTL; unknown and expired IDs both answer 404.*

## Indicators

Indicators are the explainable atoms of a report. Each has a stable `code`, `category`,
`severity`, `confidence`, a `weight` for scoring, a short `title`, a `message` (optionally with
`{source}` interpolation), and a plain-language `explanation`. The catalog is shared with the
mobile app: `src/core_specs/catalog/indicator_catalog.json` is copied to
`mobile/assets/catalog/indicator_catalog.json`, and a mobile test fails if they differ.

Current categories: reputation, destination, transport, page behavior, analysis quality.

### Adding an indicator

1. Add the entry to `backend/src/core_specs/catalog/indicator_catalog.json` with all fields;
   choose the weight against the existing scale (`known_malicious_url` 90 is decisive,
   weak signals are below 20).
2. Derive it in `src/worker/indicators.py` (`derive_indicators` for evidence-based,
   `domain_indicators` for URL-structure, `threat_intel_indicators` for reputation) from the
   passive evidence already collected — or extend `BrowserEvidence`/`evidence.py` if a new
   observation is needed.
3. Copy the catalog to `mobile/assets/catalog/indicator_catalog.json` (the app renders
   explanations locally).
4. Add tests: scoring weight behavior in `tests/test_risk_scoring.py`, derivation in
   `tests/test_worker.py` or a fixture-page test (below).
5. Never let an indicator claim safety; absence of indicators is not evidence of legitimacy.

## Fixture-page testing

`tests/fixture_site.py` serves a local site on `127.0.0.1` under `*.fixture.test` hostnames,
which Chromium maps to loopback with `--host-resolver-rules` — so real navigation, redirects,
TLS, forms, and downloads can be tested without touching the internet or weakening the SSRF
policy (the tests exercise the policy against fixture redirect endpoints deliberately).

`tests/test_browser_analyzer.py` runs the real analyzer against those pages: plain pages,
redirect chains, redirects into prohibited destinations (must raise `NavigationBlockedError`),
forms, downloads, popups, and permission requests.

These tests launch real Chromium. On Linux hosts with restricted unprivileged user namespaces
(Ubuntu 23.10+, including CI runners), Chromium's sandbox needs
`kernel.apparmor_restrict_unprivileged_userns=0` — the CI workflow applies this on the
ephemeral runner; production containers enforce their own seccomp profile instead.
