# ADR-0009: CSV export and user-initiated cloud upload

**Status:** Accepted  
**Date:** 2026-12-01  
**Decision owners:** Engineering and privacy

---

## Context

Scan history is local-only by design (ADR-0007). Users still need a way to take their data
off the device — for backup, analysis in a spreadsheet, or moving to a new phone — without
the app gaining a cloud backend, accounts, or synchronization.

Export is a privacy-sensitive operation: a QR archive can contain links with tokens, contact
details, Wi-Fi network names, and location data. Once a file leaves the device, the app no
longer controls it.

## Decision

1. **Export format:** a ZIP containing `manifest.json` plus RFC 4180 CSV tables mirroring the
   SQLite schema, UTF-8 encoded, ISO 8601 UTC timestamps, CRLF record endings. Artifact image
   files are optional inclusions, not embedded in the CSVs.
2. **Spreadsheet formula-injection protection is mandatory:** values beginning with `=`, `+`,
   `-`, `@`, tab, or carriage return are apostrophe-escaped, because CSVs opened in Excel or
   Google Sheets otherwise interpret such values as formulas — a QR code could weaponize that.
3. **Two profiles:** **redacted** (default; no raw payloads or classification detail) and
   **complete** (only after an explicit extra warning). Wi-Fi passwords cannot appear in either
   because they are never stored at all.
4. **Delivery through the system share sheet first.** The share sheet already reaches Google
   Drive, Files, email, and any other installed provider, with zero credentials inside the app.
   The temporary ZIP is deleted as soon as the sheet closes.
5. **Direct Google Drive upload deferred, not rejected.** If added later, it must use
   `google_sign_in` with the minimal `drive.file` scope (only files the app itself created),
   resumable uploads, a user-chosen folder, and OAuth tokens stored only in platform secure
   storage — never in SQLite or `shared_preferences`.
6. **Google Cloud Storage direct upload is rejected** for end users: it is developer
   infrastructure whose authentication model (service accounts) cannot be shipped safely in
   a mobile app.
7. **Every export is recorded** in the local `export_jobs` table (profile, counts, byte size,
   status), because the export itself is a security-relevant event.
8. Copy in the UI must state that once shared, the file is governed by the chosen provider and
   the user's account security there.

## Alternatives considered

### Cloud sync or backup built into the app

Rejected, consistent with ADR-0007: accounts and server-side history contradict the product's
privacy posture. Export remains user-initiated, never automatic.

### Unfiltered CSV export only

Rejected. Raw payload text can carry secrets and personal data; making the redacted profile
the default keeps casual use safe while the complete profile serves deliberate archival.

### Direct Drive integration now

Deferred. The share sheet covers the same providers without OAuth complexity; a wrong scope
or token-storage choice would create more risk than convenience.

## Consequences

### Positive

- users control their data without any backend
- redacted default limits accidental exposure of sensitive content
- no credentials of any cloud provider exist inside the app today
- formula-injection protection closes a realistic weaponization path

### Negative

- moving data to a new phone is manual (export, transfer, no import yet)
- the share-sheet flow depends on providers the user has installed
- a future Drive integration adds OAuth token custody that must be designed carefully
