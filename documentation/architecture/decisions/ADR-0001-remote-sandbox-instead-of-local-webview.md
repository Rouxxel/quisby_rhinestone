# ADR-0001: Remote sandbox instead of local WebView

**Status:** Accepted  
**Date:** 2026-11-30  
**Decision owners:** Product and engineering

---

## Context

Safe QR Scanner must help users inspect unknown URLs without exposing their devices to hostile content. A simple implementation would open scanned URLs inside an in-app WebView or directly in the system browser after scanning.

That approach is convenient but does not satisfy the product's security goal. Web content may include phishing interfaces, browser exploits, malicious downloads, tracking scripts, or deceptive redirection. Mobile operating-system sandboxes reduce some risk, but they do not provide the desired VM-like assurance for arbitrary active content rendered on the user's device.

The product requires a stronger model in which active content executes away from the user's device.

## Decision

Use a remote sandboxed analysis environment for URL inspection.

The mobile application will:

- scan and classify QR payloads locally
- never automatically open scanned content
- submit only HTTP/HTTPS URLs to the backend when the user chooses remote analysis
- receive sanitized reports, metadata, and screenshots
- avoid rendering target HTML or executing target JavaScript locally

The backend will use separate browser workers or isolated execution environments to open target URLs.

## Alternatives considered

### Direct system-browser opening

Rejected as the default behavior because it exposes the device immediately and provides no pre-inspection.

It may remain an explicit user-selected action after warnings.

### In-app WebView preview

Rejected as the primary isolation mechanism because active content still executes on the user device. A hardened WebView may reduce some functionality but cannot honestly promise VM-like isolation.

### Static URL inspection only

Rejected as insufficient for the desired product because redirects, screenshots, page behavior, and TLS evidence require actually visiting the destination.

### Remote screenshot-only third-party service

Not selected as the core architecture because depending entirely on a third party would reduce control over privacy, analysis behavior, cost, data retention, and security claims.

## Consequences

### Positive

- significantly reduces direct exposure of user devices
- enables controlled redirect, TLS, behavior, and screenshot analysis
- supports disposable browser state and centralized hardening
- creates a clear trust boundary

### Negative

- requires backend infrastructure and operational complexity
- introduces privacy concerns because URLs are sent to the service
- analysis can be slow relative to immediate opening
- attackers may attempt to attack or abuse the sandbox
- scanner evasion/cloaking remains possible

### Required follow-up controls

- separate API and browser-worker execution planes
- strict egress and SSRF controls
- artifact expiration
- clear privacy disclosures
- honest report language avoiding absolute safety claims

## Notes

This decision is foundational. Any proposal to render live target pages on-device must be treated as a security-model change and requires a new ADR and threat-model review.
