# Quisby-Rhinestone Privacy Policy (draft for review)

> **Status: draft, not yet reviewed or published.** Derived from
> [PRIVACY.md](PRIVACY.md) and the current app behavior documented there.
> Must be reviewed before any public release; placeholders in [brackets] need final values.

*Last updated: [date]*

## The short version

Quisby-Rhinestone reads QR codes on your device. Scanning works without an account, advertising, or analytics. You decide whether to check a link, send it to a configured analysis service, or hand it to another app.

## What stays on your device

- Everything you scan is decoded and classified **on your device**. Scanning a code does
  not open links, join networks, send messages, or take any other action by itself.
- When saving is enabled, the app stores History and report metadata in a local database. Eligible QR images and page screenshots are stored as separate files. The default retention is 30 days. You can turn saving off for future scans or delete existing entries and files using History and Data & Storage.
- Passwords and recognized credentials start masked. New sensitive entries omit raw content and QR images. Older saved entries can still contain private data. Revealing a password makes it visible on screen. Copying an eligible credential from a live scan asks for separate permission before placing it on the system clipboard.
- Android's backup rules allow only the shared preferences backup domain. On iOS the app marks its scan-storage directories as eligible for backup exclusion. See the [platform backup details](PRIVACY.md#46-platform-backups).

## What leaves your device and when

- **Quick Check** contacts the destination directly, so the website sees your IP address. If you set up an optional URLhaus key, abuse.ch receives the hostnames checked and your key.
- **Sandbox analysis** sends the web URL to the configured analysis service when you choose that option. The service opens it from a remote browser. The app explains each type of analysis before you first use it.
- **External actions** show the destination before handing it to your browser or another supported app. Other apps may use the information you hand them.
- **Exports** go to the app or service you choose in the system share sheet.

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

If the service is configured for URLhaus, it sends the hostname to abuse.ch and compares the returned entries with the analyzed URL. See the [list of integrated providers](PRIVACY.md#integrated-providers).

The service does not use analytics, advertising trackers, or behavioral profiling, and
its access logs do not record the URLs being analyzed.

## Exports

You can export your local data as CSV tables in a ZIP archive. The default redacted export includes items such as types, verdicts, timestamps, and web origins. A complete export may include retained content and older private data. Adding QR images or page screenshots requires you to select those options. The app asks for confirmation before creating a complete export or one with images. The recipient controls the copy you share.

## What the app does not do

- No accounts, no sign-in, no advertising, no behavioral analytics or tracking SDKs.
- No automatic actions: scanning never opens, calls, joins, or sends anything by itself.
- No selling or sharing of scan contents with data brokers.

## Data retention summary

| Data | Where | Retention |
|---|---|---|
| Scan history and report copies | Your device | Governed by your settings; deletable at any time |
| Wi-Fi passwords from new scans | Live result | Omitted from the local archive. Explicitly copying a password places it on the system clipboard |
| Analysis reports and screenshots | Analysis service | Minutes (automatic expiry), then unrecoverable |
| Browser workspaces and downloads | Analysis service | Deleted when each analysis finishes |
| Exported ZIP files | Your device (temporary) and your chosen recipient | The app attempts to delete its temporary copy when sharing returns |

## Changes to this policy

If this policy changes, the updated version will be published at [location] with a new
"last updated" date. Significant changes will be noted in the app's release notes.

## Contact

[contact information]
