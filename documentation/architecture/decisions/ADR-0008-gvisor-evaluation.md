# ADR-0008: gVisor evaluation for the sandbox worker

**Status:** Accepted (conditional adoption)  
**Date:** 2026-12-01  
**Decision owners:** Engineering and security  
**Supersedes:** the open evaluation target in [ADR-0005](ADR-0005-sandbox-isolation-runtime.md)

---

## Context

ADR-0005 staged the sandbox isolation model: hardened Docker containers for the MVP, with a required pre-production evaluation of gVisor (`runsc`) or an equivalent stronger runtime. The worker executes hostile web content in Chromium, so kernel-attack surface matters: if a browser exploit escapes Chromium's sandbox, the next boundary in a plain Docker container is the *shared host kernel*.

gVisor interposes a user-space kernel (written in Go, with a small host-syscall surface) between the container and the host, so a container escape must defeat runsc before reaching the real kernel.

## Evaluation performed

- **Development machine (Windows, Docker Desktop/WSL2):** `runsc` is unavailable — Docker Desktop's managed VM does not support installing alternative runtimes in a supported way. `docker info` lists only `runc`; `docker run --runtime=runsc` fails with "unknown or invalid runtime name". This means gVisor **cannot be part of the developer inner loop** on Windows or macOS.
- **Chromium compatibility:** gVisor implements most, but not all, Linux syscalls. Chromium's own sandbox relies on user namespaces and seccomp-bpf in ways that historically conflict with nested sandboxing under runsc. Where a conflict appears, the accepted pattern is to disable Chromium's *internal* sandbox only inside the gVisor container — the kernel boundary is then provided by runsc instead — rather than weakening both layers. The worker already runs Chromium with its own sandbox enabled under runc (`WORKER_CHROMIUM_SANDBOX=true`); the correct nesting configuration must be verified on a Linux host before production use.
- **Operational cost:** gVisor adds per-syscall overhead. For a browser workload this is acceptable — analysis is throughput-insensitive and sessions are short — but memory usage per worker increases modestly.

## Decision

**Conditionally adopt gVisor for production Linux deployments**, keeping `runc` as the default for development:

1. `backend/docker-compose.gvisor.yml` is an opt-in override that adds `runtime: runsc` to the worker only. The API, Redis, and proxy do not handle hostile content directly and stay on the default runtime.
2. Production deployment on a native Linux host with gVisor installed:
   `docker compose -f docker-compose.yml -f docker-compose.gvisor.yml up -d`.
3. Before the first production release, a verification run on a Linux host must confirm Chromium starts and completes analyses under runsc (with its internal sandbox enabled if possible, disabled-only-inside-runsc if not), recorded in the operations documentation.
4. Development machines continue using the default hardened `runc` configuration; the security model does not depend on gVisor being present everywhere.

## Alternatives considered

### Mandatory gVisor everywhere

Rejected. It is unavailable on Docker Desktop for Windows/macOS, so it cannot gate development, and making it mandatory would either block contributors or be permanently violated.

### Kata Containers / Firecracker now

Deferred per ADR-0005. Both require bare-metal or nested-virtualization-capable hosts and substantially more operational complexity. They remain the high-assurance path for a multi-tenant or public-deployment future.

### No stronger runtime (accept runc permanently)

Rejected. For hostile-content execution, a single shared-kernel boundary is below the bar ADR-0005 set for production.

## Consequences

### Positive

- production kernel boundary no longer depends solely on Chromium's sandbox plus container hardening
- adoption is additive: no change to development workflows or CI
- the worker contract is unchanged; the override is infrastructure-only

### Negative

- the nesting behavior of Chromium-inside-gVisor must still be verified on a Linux host before production
- gVisor is not exercised in CI or local development, so runtime-specific regressions could go unnoticed until deployment
- modest additional memory/syscall overhead per analysis

## Verification checklist for the Linux production host

- [ ] `docker info` lists `runsc` among runtimes
- [ ] worker container starts with `runtime: runsc`
- [ ] a Chromium analysis of a benign page completes end-to-end
- [ ] Chromium sandbox state under runsc is recorded (enabled preferred; otherwise disabled only inside runsc, never on plain runc)
- [ ] SSRF regression probes against both the application layer and the egress proxy still pass
