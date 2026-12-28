# Store listing drafts (for review)

> **Status: draft.** Written to satisfy [THREAT_MODEL §6.7](../security/THREAT_MODEL.md)
> — no absolute safety claims — and [PRD §4.3](../product/PRD.md) "be honest about
> uncertainty". Every description below avoids words like "safe", "guaranteed",
> "protects you", and instead describes what the app does and what its limits are.

## App name

Quisby-Rhinestone

## Short description (80 characters, Google Play)

Scan QR codes without trusting them. Nothing opens unless you choose it.

## Full description (Google Play / App Store)

**Scan first. Decide after.**

Quisby-Rhinestone reads QR codes and shows you what they contain — before anything
happens. Scanning never opens a link, joins a network, or sends a message by itself.
Every action waits for your explicit choice.

**What's inside a code?**

Web links, Wi-Fi credentials, phone numbers, messages, contact cards, calendar events —
decoded and explained in plain language, right on your device. Sensitive details like
passwords and tokens are masked by default.

**Want a second opinion on a link?**

Choose Quick Check to inspect the link's page directly from your phone without running it. The website sees your IP address. A clean result describes what the static check could observe. Some links require a separate lookalike warning before the check begins.

If a remote analysis service is configured, you can send the link to a disposable browser there for a deeper inspection. The report shows redirects, observed warning signs, and a screenshot when available. Both checks describe the evidence they could collect at the time.

**Private by design**

- No accounts, no advertising, no analytics or tracking.
- Scanning and classification happen on your device.
- You choose whether to contact a website with Quick Check, send a link to a configured analysis service, hand a destination to another app, or share an export.
- Analysis reports on the service expire automatically within minutes and cannot be
  recovered afterward.
- Your history stays on your device under your control: inspect storage usage, delete
  individual entries or everything, or export selected history as CSV files in a ZIP. Redacted export is the default, and images are optional.

**What this app does not do**

It does not make the internet safe. It cannot tell you with certainty that a link is
harmless — no tool honestly can. It gives you information, evidence, and time to think.
The decision stays with you.

## Keywords / tags (App Store)

qr scanner, qr reader, privacy, offline, barcode, link checker

## Category suggestion

Utilities (primary), Tools (secondary)

## Screenshot capture plan (Victorian theme required)

Capture on the Android emulator at 1080x2400 or a physical device, light theme unless
otherwise noted. Recommended set (order matters — first two carry the most weight):

1. **Scanner screen** — viewfinder ornaments visible, a QR code in frame. Shows the core
   loop instantly.
2. **Report screen** — the wax-seal verdict with the indicator list and sandbox
   screenshot. This is the differentiating feature.
3. **Payload result screen** — a decoded Wi-Fi payload with the password masked.
4. **History screen** — several entries with mixed verdict chips.
5. **Data & Storage screen** — usage breakdown and deletion controls (privacy story).
6. **Export screen** — redaction profile selection (portability story).
7. **Dark theme scanner or report** — one dark variant if slots remain.

For capture, run `flutter run` from `mobile/` on the emulator and use its screenshot button. Capture a Quick Check report for the standalone build, or use the [explicit sandbox configuration](../../mobile/README.md#getting-started) if the build includes that service. Seed History with synthetic URL, Wi-Fi, and contact scans. Do not use real personal data
in any screenshot — use obviously fictional examples (example.com, "Oakhaven Guest
Network", fictional contact).

## Reviewer notes (for store review submission)

- The viewfinder detects QR codes and decodes frames on-device. Saving scans can retain an available cropped QR image for an ordinary result. Keeping the full camera frame requires a separate setting. Sensitive QR images are hidden and omitted from new history.
- The "scan from image" feature reads QR codes from user-picked photos.
- The app shows separate first-use disclosures for direct Quick Check and configured remote analysis. Every external app handoff has its own confirmation. The app shares an export only when the user chooses to do so.
- No account system, no user-generated content, no purchases.
