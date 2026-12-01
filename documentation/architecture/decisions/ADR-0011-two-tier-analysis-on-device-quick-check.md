# ADR-0011: Two-tier analysis — on-device static quick-check before the remote sandbox

**Status:** Accepted  
**Date:** 2026-12-21  
**Decision owners:** Product and engineering

---

## Context

[ADR-0001](ADR-0001-remote-sandbox-instead-of-local-webview.md) established that active web content must
never execute on the user's device, and rejected *static URL inspection only* as the sole analysis mechanism
because redirects, page behavior, TLS evidence, and screenshots require actually visiting the destination.
That rejection concerned static inspection **as a replacement** for behavioral analysis. It remains correct.

In practice, however, the remote sandbox tier has a hard operational cost: it only exists when the user (or
someone) operates the backend on an always-on server. A user who has not deployed the backend — or is
somewhere without connectivity to it — currently gets *no analysis at all* beyond the offline link
heuristics, even though a meaningful fraction of the report's evidence does not require executing the page:

- the redirect chain (an HTTP client can follow it without running JavaScript)
- TLS certificate evidence
- security-relevant response headers and cookies
- static HTML structure: credential forms, hidden frames, obfuscated scripts, cross-origin form actions
- threat-intelligence lookups

The question was whether the phone can offer this partial evidence honestly, without weakening the
isolation model of ADR-0001.

## Decision

Adopt a **two-tier analysis design**:

1. **Tier 1 — on-device static quick-check.** The app fetches the destination with a plain HTTP client and
   inspects it statically. **No JavaScript ever runs, no HTML is ever rendered, no subresources are ever
   loaded.** The same destination policy (SSRF protection) that the backend enforces is ported to Dart and
   applied before every connection, including every redirect hop. Threat-intelligence lookups query
   hostnames only, exactly as the backend does. The result is presented with explicitly capped confidence
   and the label "static inspection — no JavaScript was run".

2. **Tier 2 — remote sandbox analysis.** Unchanged from ADR-0001: full behavioral evidence and a screenshot,
   available whenever a backend is configured.

The quick-check is a first tier, not a substitute: the UI offers it first and offers the sandbox as the
deeper tier. The two tiers produce reports in the **same JSON shape**, so verdict caching, history,
timelines, and export treat them uniformly; the tier is recorded in the report and in the scan timeline.

## Honest limitations, stated to the user

- **Non-browser evasion:** sophisticated phishing detects non-browser clients and serves benign-looking
  content. A clean quick-check is therefore weaker evidence than a clean sandbox report; confidence is
  capped and the UI says so.
- **IP exposure:** in tier 1 the destination server sees the user's IP address (in tier 2 it sees the
  sandbox server's). This is disclosed in the consent dialog before the first quick-check.
- **No screenshot, no behavioral evidence:** downloads, popups, permission requests, and client-side
  redirects that only exist in JavaScript execution are invisible to tier 1.

## Alternatives considered

### Full browser sandboxing on-device

Rejected as architecturally impossible (see threat-model discussion): even a perfectly isolated WebView
leaves the blast radius on the user's device and LAN — a hostile page probes the home network from inside
it, a renderer zero-day compromises the phone itself, and iOS permits only WKWebView. Android's
Virtualization Framework is reserved for system use.

### Backend-only analysis (status quo)

Rejected as the only tier because it makes the core safety feature unavailable to users who do not run a
server, which in practice is most moments of exposure (scanning a code in the wild).

### No fetching at all — offline heuristics only

Already exists and is kept; rejected as sufficient because it cannot observe redirects, TLS, or page content.

## Consequences

- The SSRF destination policy exists in two implementations (Python, Dart) that must remain behaviorally
  identical; parity is enforced by a shared test corpus ported to the Dart test suite.
- The quick-check must never become a LAN probe: private/loopback/link-local/metadata destinations are
  refused *before connecting*, after DNS resolution, at every redirect hop.
- Threat-intelligence lookups from the device require the user's own URLhaus key (entered in settings,
  stored only on the device). Without a key the tier degrades honestly: confidence is lowered and the
  report says the source was not checked.
