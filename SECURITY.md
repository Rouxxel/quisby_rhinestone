# Security Policy

Quisby-Rhinestone deliberately handles hostile input: untrusted QR codes and the web destinations they point to. Vulnerability reports are taken seriously.

## Reporting a vulnerability

**Do not open a public issue for security problems.**

Report vulnerabilities privately through GitHub's private vulnerability reporting:
[Report a vulnerability](https://github.com/Rouxxel/quisby_rhinestone/security/advisories/new)

Please include:

- a description of the issue and its potential impact
- the affected component (`mobile/`, `backend/` API, sandbox worker, infrastructure)
- steps to reproduce or a proof of concept
- any suggested mitigation

Please do not include real users' scanned URLs or personal data in reports.

## What to expect

- Reports are acknowledged, and you are kept informed during triage and fixing.
- Fixes are coordinated before public disclosure.
- Reporters are credited if they wish.

## Scope

In scope:

- escaping the sandbox worker or reaching the API/control plane from analyzed pages
- server-side request forgery (reaching localhost, private networks, link-local or cloud metadata endpoints)
- abusing the analysis service as a proxy, crawler, or scanner
- the mobile app acting on scanned content without explicit user confirmation
- exposure of scanned URLs, screenshots, reports, or local scan history
- authentication, rate-limit, or abuse-control bypasses

Out of scope:

- verdicts that miss a malicious site or flag a legitimate one (please report these as regular issues)
- denial of service through volumetric traffic
- vulnerabilities in third-party websites analyzed by the service
- issues that require a rooted/jailbroken device or physical access to an unlocked device

## Testing guidelines

- Only test against infrastructure you own or are authorized to test.
- Do not access, modify, or delete other users' data.
- Do not use the analysis service to attack third parties.

See also the [threat model](documentation/security/THREAT_MODEL.md) and [abuse policy](documentation/security/ABUSE_POLICY.md).
