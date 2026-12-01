# Quisby-Rhinestone Privacy Policy (draft for review)

> **Status: draft, not yet reviewed or published.** Derived from
> [PRIVACY.md](PRIVACY.md) §14 and the implemented behavior verified in Phase 12.
> Must be reviewed before any public release; placeholders in [brackets] need final values.

*Last updated: [date]*

## The short version

Quisby-Rhinestone reads QR codes on your device and never acts on them automatically.
You choose what happens next — always. Scanning works without an account, without
advertising, and without analytics. If you ask for a remote safety analysis of a web link,
only that link is sent to the analysis service, where it is opened inside a disposable
browser environment and then discarded on a short timer.

## What stays on your device

- Everything you scan is decoded and classified **on your device**. Scanning a code does
  not open links, join networks, send messages, or take any other action by itself.
- Your scan history, saved report copies, and QR snapshots are stored in a local database
  on your device. How much is kept is governed by **your** retention settings.
- You can inspect exactly how much storage the app uses and delete individual entries,
  whole categories, or everything — at any time, from the Data & Storage screen.
- Wi-Fi passwords are never saved at all: they are shown once so you can use them, and
  then forgotten. They cannot appear in history, backups, or exports because they are
  never written down.
- Local app data is excluded from cloud backups and device-to-device transfer where the
  platform allows it (Android backup rules are configured accordingly).

## What leaves your device — and when

The app transmits data in exactly one situation: **you explicitly ask for a remote
analysis of a web link.** In that case:

- **Only the URL** is sent to the analysis service. No other scan content, no device
  identifiers, no history, no account information (there are no accounts).
- Non-web payloads — Wi-Fi details, contact cards, phone numbers, messages, calendar
  entries — are interpreted locally and are **never** sent for remote analysis.
- If you share an export (see below), the exported file goes wherever you choose to send
  it. The app itself never uploads anything.

## What the analysis service does with a URL

When you request an analysis, the service:

1. Validates the link and refuses destinations that point at private or internal networks.
2. Opens it in a **disposable browser environment** isolated from the service itself.
3. Produces a safety report — redirect chain, security indicators, threat-intelligence
   matches — and a screenshot of the rendered page.
4. Keeps the report and screenshot **temporarily** (on the order of tens of minutes) so
   your app can retrieve them, then deletes them automatically. After expiry they cannot
   be recovered — by anyone, including us.
5. Deletes the browser workspace, profile, and any downloaded content when the analysis
   finishes. Nothing the page tries to save persists.

To assess the link, the service checks it against threat-intelligence blocklists
(including URLhaus by abuse.ch). This lookup shares the URL's hostname in hashed or
lookup form with those providers — it does not include any information about you.

The service does not use analytics, advertising trackers, or behavioral profiling, and
its access logs do not record the URLs being analyzed.

## Exports

You can export your local data as CSV files inside a ZIP archive. Exports are always
initiated by you. The default export is **redacted** — it contains types, verdicts,
timestamps, and hashes rather than raw scan content. A complete export is available but
requires confirming an additional warning. Once you share an export through your device's
sharing options, the file is governed by the provider you send it to and the security of
your own accounts.

## What the app does not do

- No accounts, no sign-in, no advertising, no behavioral analytics or tracking SDKs.
- No automatic actions: scanning never opens, calls, joins, or sends anything by itself.
- No selling or sharing of scan contents with data brokers — there is nothing to sell,
  because scan contents do not leave your device except as described above.

## Data retention summary

| Data | Where | Retention |
|---|---|---|
| Scan history and report copies | Your device | Governed by your settings; deletable at any time |
| Wi-Fi passwords | Nowhere | Never stored |
| Analysis reports and screenshots | Analysis service | Minutes (automatic expiry), then unrecoverable |
| Browser workspaces and downloads | Analysis service | Deleted when each analysis finishes |
| Exported ZIP files | Your device (temporary) | Deleted after sharing completes |

## Changes to this policy

If this policy changes, the updated version will be published at [location] with a new
"last updated" date. Significant changes will be noted in the app's release notes.

## Contact

[contact information]
