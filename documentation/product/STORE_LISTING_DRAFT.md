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

If you choose, a link can be sent to a remote analysis service that opens it inside a
disposable browser environment — never on your phone. You get a report: where the link
really leads, whether it appears in threat-intelligence blocklists, what the page tries
to do, and a screenshot taken inside the sandbox. The report comes with a plain-language
verdict **and an honest statement of its limits**: a quiet page today says nothing about
what it might host tomorrow, and no analysis can guarantee that a destination is safe.

**Private by design**

- No accounts, no advertising, no analytics or tracking.
- Scanning and classification happen on your device.
- Only links you explicitly submit ever leave your phone — everything else is decoded
  locally.
- Analysis reports on the service expire automatically within minutes and cannot be
  recovered afterward.
- Your history stays on your device under your control: inspect storage usage, delete
  individual entries or everything, or export your data as CSV files whenever you like.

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

Capture method: `flutter run` on the emulator, use the emulator's screenshot button or
`adb shell screencap`. Seed the history with a handful of realistic scans first (a URL,
a Wi-Fi code, a contact card) so screens don't look empty. Do not use real personal data
in any screenshot — use obviously fictional examples (example.com, "Oakhaven Guest
Network", fictional contact).

## Reviewer notes (for store review submission)

- The app uses the camera solely to scan QR/barcodes in the live viewfinder; camera
  frames are decoded in memory and never recorded or transmitted.
- The "scan from image" feature reads QR codes from user-picked photos.
- Remote analysis is user-initiated per link; the app explains this in the UI before the
  first submission (one-time disclosure).
- No account system, no user-generated content, no purchases.
