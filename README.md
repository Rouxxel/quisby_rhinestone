# Quisby-Rhinestone

**Scan QR codes without trusting them.**

Quisby-Rhinestone is a privacy-focused mobile app for inspecting QR codes before acting on them. Scanning never opens, joins, calls, messages, pays, or installs anything automatically. The app decodes and classifies every code on the device, and web links can optionally be opened inside a disposable remote browser sandbox that returns a screenshot and a risk report, so untrusted pages never run on the phone.

> **Status:** under active development.

## System overview

```mermaid
flowchart LR
    subgraph Device
        A[Flutter app - scan classify display]
        B[(Local SQLite - user-controlled)]
        A <--> B
    end
    subgraph Backend
        C[FastAPI control plane]
        D[(Redis - TTL-bound ephemeral state)]
        E[Sandboxed worker - disposable Chromium]
        F[Squid egress proxy]
        C <--> D
        D <--> E
        E --> F
    end
    A -->|HTTPS - URL only| C
    F --> G[Target website]
```


## Key principles

- **Never auto-act.** Every external action needs an explicit user decision.
- **Isolate active content.** Untrusted pages are opened only in a disposable sandbox worker, never on the device and never inside the public API process.
- **Local-first privacy.** No accounts, no cloud scan history, no durable backend database. Scan history lives only on the device (SQLite) and is fully visible and deletable by the user.
- **Honest risk communication.** Reports explain evidence and uncertainty; the app never claims a link is "safe".

## Repository layout

| Path | Contents |
|---|---|
| [`mobile/`](mobile/) | Flutter application for Android and iOS |
| [`backend/`](backend/) | FastAPI REST API and sandbox analysis worker |
| [`documentation/`](documentation/) | Product, architecture, security, privacy, operations, and quality documentation |

## Quick start

### Mobile

Requires the Flutter stable SDK.

```bash
cd mobile
flutter pub get
flutter run
flutter test
```

### Backend

Requires Python 3.12+ and Docker. See [`backend/README.md`](backend/README.md) for setup, configuration, and running the API and worker.

## Documentation

| Area | Documents |
|---|---|
| Product | [PRD](documentation/product/PRD.md), [Roadmap](documentation/product/ROADMAP.md) |
| Architecture | [Architecture](documentation/architecture/ARCHITECTURE.md), [Tech stack](documentation/architecture/TECH_STACK.md), [API specification](documentation/architecture/API_SPEC.md), [Data model](documentation/architecture/DATA_MODEL.md), [Decision records](documentation/architecture/decisions/) |
| Security | [Threat model](documentation/security/THREAT_MODEL.md), [Security requirements](documentation/security/SECURITY_REQUIREMENTS.md), [Abuse policy](documentation/security/ABUSE_POLICY.md) |
| Privacy | [Privacy design](documentation/privacy/PRIVACY.md), [User content policy](documentation/privacy/USER_CONTENT_POLICY.md) |
| Operations | [Deployment](documentation/operations/DEPLOYMENT.md), [Operations](documentation/operations/OPERATIONS.md), [Incident response](documentation/operations/INCIDENT_RESPONSE.md) |
| Quality | [Test strategy](documentation/quality/TEST_STRATEGY.md) |

## Contributing and security

- Contribution workflow: [`CONTRIBUTING.md`](CONTRIBUTING.md)
- Reporting vulnerabilities: [`SECURITY.md`](SECURITY.md)

## License

Licensed under the [Apache License 2.0](LICENSE).
