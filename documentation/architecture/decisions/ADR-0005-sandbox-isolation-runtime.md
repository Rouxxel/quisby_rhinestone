# ADR-0005: Sandbox isolation runtime

**Status:** Accepted with staged implementation  
**Date:** 2026-11-30  
**Decision owners:** Engineering and security

---

## Context

The product requires execution of hostile web content. Browser compromise is a realistic threat because target pages may contain exploit code, malformed content, resource-exhaustion behavior, or social-engineering lures.

A browser running inside the same process or host environment as the public API would expose control-plane infrastructure. Ordinary containers provide useful isolation but are not a perfect security boundary against kernel exploits or container escapes.

The project needs an isolation strategy that is practical for an MVP while leaving a credible path to stronger production assurance.

## Decision

Use a staged isolation model:

1. **Initial development/MVP:** separate Dockerized browser worker containers with strict resource, privilege, filesystem, and network controls.
2. **Pre-production hardening target:** evaluate and preferably adopt gVisor or an equivalent stronger runtime.
3. **High-assurance production path:** dedicated sandbox nodes, Kata Containers, Firecracker microVMs, or a combination of these controls.

The public API and browser execution environment must remain separate regardless of which runtime is chosen.

## Alternatives considered

### Run browser inside the API process/container

Rejected. This collapses the trust boundary and exposes the public API host to hostile content.

### Ordinary Docker as the permanent final answer

Not accepted as the final high-assurance model. Docker is useful and practical but insufficient as the only meaningful isolation layer against a serious browser exploit.

### Immediate Firecracker microVMs for the MVP

Deferred. Firecracker can provide strong isolation but introduces substantial operational complexity before the product and deployment model are validated.

### Third-party hosted browser isolation service

Not selected as the default core architecture because it would transfer sensitive URLs and reduce control over privacy, retention, cost, and analysis behavior. It may be evaluated as an optional future implementation path.

## Consequences

### Positive

- MVP remains implementable without excessive infrastructure complexity
- clear upgrade path toward stronger isolation
- worker interface can remain stable while runtime hardening evolves
- security posture is honest rather than overstating Docker isolation

### Negative

- initial MVP isolation is weaker than the desired final posture
- production readiness depends on hardening milestones rather than initial implementation alone
- runtime selection depends on deployment provider capabilities
- stronger isolation may increase operational cost and complexity

## Mandatory baseline controls

Regardless of runtime:

- separate worker process/container from API
- non-root browser execution
- fresh disposable browser profile per job
- strict memory/CPU/process/runtime/network limits
- no privileged containers
- no sensitive host mounts
- no unrelated control-plane secrets
- controlled egress with private/internal destination blocking
- automatic browser workspace cleanup
- regular browser image patching

## Evaluation criteria for production runtime

The production runtime decision should evaluate:

- resistance to browser/kernel exploitation
- deployment-provider support
- startup time and resource overhead
- network-policy enforcement
- patching/upgrade complexity
- observability and debugging
- operational maturity of the team
- cost at expected analysis volume

## Reversal criteria

This decision should be revisited when:

- the first production deployment target is selected
- real analysis volume is understood
- a browser/container escape affects the service
- deployment infrastructure natively supports stronger isolation
- cost or latency makes a different model preferable

The key invariant is not the specific container technology. The invariant is that hostile browser execution must be isolated from users and control-plane infrastructure using layered controls.
