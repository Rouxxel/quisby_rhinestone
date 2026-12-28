# Product Requirements Document

## Safe QR Scanner

**Working title:** Quisby Rhinestone  
**Document status:** Initial product definition  
**Audience:** Product, engineering, security, design

---

## 1. Product overview

Safe QR Scanner is a mobile application for inspecting QR codes without trusting them.

QR codes are increasingly common in public spaces: posters, restaurant tables, parking meters, storefronts, transit stations, packaging, rental devices, advertisements, and official-looking notices. A user usually cannot tell whether a code leads to a legitimate service, a phishing page, a malicious download, a payment request, a tracking redirect, or an attempt to invoke a sensitive device action.

The product lets a user scan a QR code, inspect what it contains, and—when it contains a URL—have that URL opened in a remote, disposable, isolated browser environment rather than on the user's device. The app then presents a clear safety report before the user decides whether to interact with the destination.

The central product principle is:

> **Scanning a QR code must never automatically open, execute, join, call, message, pay, install, or otherwise act upon its contents.**

The application should help users make an informed decision, not make the decision silently for them.

---

## 2. Problem statement

Users encounter QR codes with no visible destination or context. Existing scanner apps and built-in camera scanners often optimize for convenience and open or act on a code too quickly. Even when they show a preview, they generally provide little information about redirects, domain reputation, page behavior, malicious content, or risky payload types.

This creates several problems:

- Users cannot distinguish legitimate QR codes from fraudulent stickers placed over original codes.
- URL shorteners and redirect chains obscure the real destination.
- QR codes can encode more than URLs, including Wi-Fi credentials, phone numbers, SMS messages, contact cards, payment URIs, app deep links, and configuration data.
- Users may not understand which payload types are sensitive or potentially dangerous.
- Opening an unknown website directly on a phone exposes the device to phishing, browser exploits, malicious downloads, tracking, and social engineering.
- Technical details such as TLS certificates, domain age, redirects, malware intelligence, and suspicious page behavior are not presented in an understandable way.

---

## 3. Product vision

A user should be able to point the app at any QR code and receive a truthful, understandable answer to three questions:

1. **What does this QR code contain?**
2. **What would happen if I interacted with it?**
3. **How risky does it appear to be, and why?**

For URLs, the app should provide a sandboxed preview and threat report without exposing the user's device to active web content. For non-URL payloads, the app should explain the action the payload represents before the user chooses whether to use it.

The product should be cautious by default, transparent about uncertainty, and simple enough for non-technical users.

---

## 4. Product principles

### 4.1 Never auto-act

A scan is only input. The app must not automatically:

- Open URLs
- Follow deep links
- Join Wi-Fi networks
- Place calls
- Draft or send messages
- Add contacts
- Initiate payments
- Download files
- Invoke external applications

Every externally visible action requires explicit user confirmation.

### 4.2 Isolate active content

Potentially dangerous web content should be executed away from the user's device in a disposable remote browser environment. The mobile app receives sanitized results such as screenshots, metadata, and text summaries—not live executable web content.

### 4.3 Be honest about uncertainty

The app must not claim that a destination is completely safe. It should use language such as:

- "No major indicators detected"
- "Potentially suspicious"
- "High risk"
- "Unable to analyze"

It must not present a green result as a guarantee.

### 4.4 Explain risk in plain language

Users should understand why something is flagged. Technical evidence can be available in an expandable details section, but the primary explanation must be readable by non-technical users.

### 4.5 Minimize data collection

The product should collect only the information needed to perform analysis. URLs and QR contents may be private or sensitive. Data retention should be short, transparent, and configurable.

### 4.6 Fail closed for risky payload types

If analysis cannot complete, the app should show uncertainty and avoid presenting the destination as safe.

---

## 5. Target users

### 5.1 Primary users

- Everyday smartphone users who encounter QR codes in public places
- Privacy-conscious users who want to inspect links before opening them
- Users in locations where QR codes are commonly used for payments, menus, transport, authentication, or public services

### 5.2 Secondary users

- Journalists, researchers, and security analysts investigating QR-based phishing or malicious campaigns
- IT administrators and educators demonstrating QR safety
- Parents or guardians helping less technical users inspect unknown codes

---

## 6. User stories

### Core scanning

- As a user, I want to scan a QR code with my camera so that I can inspect it before taking action.
- As a user, I want the app to show me the exact type and content of the QR payload so that I know what it represents.
- As a user, I want the app to avoid opening anything automatically so that scanning is safe by default.
- As a user, I want a clear warning when a QR code attempts a sensitive action such as joining Wi-Fi, initiating a payment, opening a deep link, or pre-filling a message.

### URL analysis

- As a user, I want a URL to be analyzed remotely before I open it so that active content does not run on my phone.
- As a user, I want to see the final destination after redirects so that I know where the link actually leads.
- As a user, I want a screenshot of the page so that I can recognize impersonation or suspicious branding without visiting the page myself.
- As a user, I want a simple risk level with a short explanation.
- As a user, I want technical details available if I choose to inspect them.
- As a user, I want to know when the app cannot analyze a link rather than being given a misleading result.

### User control

- As a user, I want to copy the decoded content or open a URL externally only after explicitly choosing to do so.
- As a user, I want warnings before opening high-risk destinations externally.
- As a user, I want control over whether scan history is stored on my device.
- As a user, I want to see how much local storage the app is using so that persistence does not become invisible or surprising.
- As a user, I want to delete individual entries, categories of stored data, or all scan/report content without contacting a server.

---

## 7. Functional requirements

Priority meanings:

- **P0:** Required for the first useful release
- **P1:** Important for a polished MVP
- **P2:** Valuable later enhancement

### 7.1 QR scanning

| Priority | Requirement |
|---|---|
| P0 | Scan QR codes using the rear device camera. |
| P0 | Handle camera permission denial with a clear explanation and retry path. |
| P0 | Detect duplicate scans and avoid repeatedly triggering the same result while the code remains visible. |
| P0 | Support low-light operation with a user-controlled torch/flash toggle where supported. |
| P1 | Allow scanning a QR code from an image in the device photo library where platform support permits. |
| P1 | Provide haptic/visual confirmation when a code is detected. |
| P2 | Support additional barcode formats as a secondary feature. |

### 7.2 Payload decoding and classification

The application must classify decoded content locally before taking any network action.

At minimum, the classifier should distinguish:

| Payload type | Examples |
|---|---|
| HTTP/HTTPS URL | `https://example.com` |
| Non-HTTP URI or deep link | `intent:`, `fb:`, `spotify:`, custom app schemes |
| Plain text | Unstructured text |
| Wi-Fi configuration | `WIFI:T:WPA;S:...` |
| Phone number | `tel:+...` |
| SMS/message | `sms:`, `smsto:` |
| Email | `mailto:` |
| Contact card | `MECARD:`, `BEGIN:VCARD` |
| Geographic location | `geo:` |
| Calendar event | `BEGIN:VEVENT` |
| Payment or cryptocurrency URI | `bitcoin:`, `ethereum:`, payment-service deep links |
| Unknown or malformed data | Binary/nonstandard payloads |

Requirements:

| Priority | Requirement |
|---|---|
| P0 | Decode and display the payload type before offering any action. |
| P0 | Treat unknown payloads as untrusted text/data rather than attempting interpretation. |
| P0 | Warn before exposing or copying sensitive Wi-Fi passwords, tokens, or credentials. |
| P0 | Never invoke URI schemes directly as a side effect of classification. |
| P1 | Provide type-specific explanations, such as what a Wi-Fi QR payload would configure. |
| P1 | Validate URL authority before enabling actions. Display the destination separately and redact the raw preview where needed. |

Camera and gallery input use the same limits of 4,096 UTF-16 code units and 8,192 UTF-8 bytes. Oversized QR text produces a scanner message without opening a result, writing History, or saving a snapshot.

### 7.3 Local URL pre-checks

Before remote analysis, the mobile app should perform lightweight local checks:

| Priority | Requirement |
|---|---|
| P0 | Reject non-HTTP(S) URLs from remote web analysis and classify them separately. |
| P0 | Identify obvious risk characteristics such as IP-literal hosts, unusual ports, credentials embedded in the URL, excessive obfuscation, or malformed hostnames. |
| P1 | Detect punycode/internationalized domains and display both normalized and Unicode representations where relevant. |
| P1 | Detect common URL-shortener patterns and explain that the real destination is hidden. |
| P1 | Show hostname resemblance evidence without inferring a brand or a legitimate destination. |

The URL result separates scheme, validated hostname, and an explicit port from the preview. It makes hidden characters visible and shows validated Unicode and ASCII hostname forms where available. Ambiguous or malformed authorities stay inert. Embedded user information disables link opening and both analysis actions.

### 7.4 On-device Quick Check

Choosing Quick Check fetches the permitted web document directly from the device. The first-use disclosure explains that the website sees the IP address of the device's connection. A Latin–Cyrillic mixed-script lookalike warning requires confirmation even after that disclosure has been accepted. Declining leaves the destination untouched. The result attributes available hostname evidence to the scanned URL or an observed redirect. A mixed-script lookalike contributes risk once per report. Whole-label Cyrillic resemblance is informational, and internationalized spelling alone contributes no risk in Quick Check. See the [hostname requirements](../specs/PRD.md#delta-lookalike-domains-in-quick-check).

The static client does not run JavaScript, render the page, or load subresources. **No major warning signs** requires usable HTML from a successful, complete response. Skipped or failed optional reputation lookup leaves that verdict at low confidence. Confidence is capped at medium. Incomplete evidence gives **Unknown** when no stronger findings justify **Suspicious** or **High risk**. Refused, unreachable, and timed-out checks show their failure and any available hostname evidence. Users can retry a failed check.

The fetcher checks the original target and every followed redirect against network policy. Its defaults are up to ten hops, a 768 KiB response body cap, and a 45-second total fetch deadline. Connection setup, response headers, and each wait for a body chunk are each capped at ten seconds within that deadline. TLS and optional reputation work each have separate eight-second budgets. The controller applies five seconds for setup and 65 seconds for inspection, so the UI can exit stalled checks. A saved scan shows a failure in History if its latest completed Quick Check failed and it has no stored verdict. **No verdict yet** includes those entries.

#### Remote URL analysis

Sandbox analysis is available only when the app is built with an explicit `API_BASE_URL`. Without it, eligible scan and History results and completed Quick Check reports show **Sandbox unavailable**. With a configured endpoint, choosing sandbox analysis displays a separate first-use disclosure before submitting only the URL. The progress state begins after the service accepts a job.

The backend should return:

- Analysis status
- Original URL
- Final resolved URL
- Redirect chain
- HTTP status information
- TLS/certificate summary
- Domain information where available
- Screenshot reference or image data
- Page title and limited visible-text summary
- Detected behavior indicators
- Threat-intelligence matches
- Risk score and risk level
- Human-readable explanation
- Analysis timestamp and expiration time

Requirements:

| Priority | Requirement |
|---|---|
| P0 | Submit only the URL needed for analysis, not unrelated device or user data. |
| P0 | Show queued/running/completed/failed analysis states. |
| P0 | Enforce client-side and server-side timeouts. |
| P0 | Handle unreachable pages honestly without treating them as safe. |
| P1 | Cache recent analyses for identical canonical URLs with a short TTL. |
| P1 | Allow the user to retry a failed analysis. |
| P2 | Allow a user to share or export a report in a privacy-preserving format. |

### 7.5 Sandboxed page inspection

The remote analysis environment should inspect the destination in a disposable browser and capture passive evidence.

Desired observations include:

- Redirects and final landing domain
- Page title and visible text summary
- Screenshot
- TLS validity, issuer, and expiration
- HTTP security headers
- attempted downloads
- requests for browser permissions
- form fields requesting credentials, payment data, or personal information
- use of obfuscated or suspicious scripts
- redirects across unrelated domains
- newly registered or otherwise suspicious domains when such data is available
- known malicious URL/domain matches from threat-intelligence sources

Requirements:

| Priority | Requirement |
|---|---|
| P0 | Do not execute target-page JavaScript on the mobile device. |
| P0 | Treat downloaded files as hostile artifacts; do not send them to the mobile app. |
| P0 | Use a fresh browser profile and storage state for every analysis. |
| P0 | Terminate analysis after strict time, memory, CPU, and network limits. |
| P1 | Capture enough behavioral evidence to explain the risk result. |
| P2 | Support optional deeper analysis for security researchers. |

### 7.6 Risk report

The report should be understandable at a glance.

Recommended risk levels:

- **High risk:** strong indicators of maliciousness, known threat-intelligence match, credential phishing behavior, malicious download behavior, or highly suspicious redirection.
- **Suspicious:** multiple weak or moderate indicators, hidden destination, suspicious domain characteristics, sensitive data collection patterns, or inconsistent branding.
- **No major indicators:** analysis completed and no significant indicators were found. This is not a guarantee of safety.
- **Unknown:** analysis failed, timed out, was blocked, or lacked enough evidence.

Requirements:

| Priority | Requirement |
|---|---|
| P0 | Show a single primary risk level. |
| P0 | Include concise reasons for the result. |
| P0 | Avoid absolute claims such as "safe" or "virus-free." |
| P0 | Provide an explicit external-open action separated from the scan flow. |
| P0 | Show action-specific and risk warnings alongside the exact destination in the external handoff confirmation. |
| P1 | Provide technical details in collapsible sections. |
| P1 | Explain the limits of automated analysis. |

### 7.7 Known threats and vulnerability indicators

The product should maintain or consume intelligence about known threats relevant to QR destinations.

This may include:

- Known phishing URLs and domains
- Malware-hosting URLs
- Scam or fraud campaigns
- Compromised domains
- Malicious QR campaign patterns
- Suspicious or abused URL shorteners
- Dangerous file types or download behavior
- Outdated or vulnerable technologies passively identified on a page, when confidence is high

Important distinction:

> A URL generally does not itself have a CVE. CVEs apply to specific software and versions. The product may report passive technology exposure or known-vulnerable software indicators, but must not overclaim that a site is exploitable merely because a technology fingerprint appears present.

Priority:

| Priority | Requirement |
|---|---|
| P0 | Use URL/domain reputation or threat-intelligence matches where available. |
| P1 | Maintain a local explanation catalog for common warning types. |
| P2 | Add passive vulnerability/technology exposure indicators with confidence labels. |

### 7.8 Non-URL payload handling

| Priority | Requirement |
|---|---|
| P0 | Display non-URL payloads in a type-specific result screen. |
| P0 | Require explicit confirmation before any external action. |
| P0 | Explain which app receives the destination and what it may do. Unknown schemes, dialer service codes, Wi-Fi, and payment payloads stay inert. |
| P1 | Redact secrets such as Wi-Fi passwords by default, with a deliberate reveal action. |
| P1 | Warn when a contact, event, or configuration payload contains unexpected embedded URLs. |

### 7.9 Local persistence, history, and privacy controls

Local persistence is a product feature, but it must remain local-only and user-controlled. It must never become server-side scan history or cloud synchronization.

| Priority | Requirement |
|---|---|
| P0 | Do not create user accounts or server-side scan history. |
| P0 | Keep all scan history, locally persisted report copies, and screenshot caches strictly on-device. |
| P0 | Provide a dedicated **Data & Storage** screen showing total local storage consumed by the app. |
| P0 | Break local storage usage down by category, at minimum scan history/report metadata, cached screenshots/artifacts, application cache, and database overhead where measurable. |
| P0 | Allow the user to delete individual scan-history entries. |
| P0 | Allow the user to clear cached screenshots/artifacts, clear scan history, and delete all scan/report content. |
| P1 | Provide a separate, clearly confirmed reset action for application preferences. |
| P1 | Store scan history in on-device SQLite using `sqflite`. |
| P1 | Persist useful report metadata locally so a user can revisit prior outcomes after the backend copy expires. |
| P1 | Store screenshot files outside SQLite in application-private storage, with SQLite retaining their metadata and file paths. |
| P1 | Provide retention settings such as 7 days, 30 days, 90 days, or keep until manually deleted. |
| P1 | Provide a configurable local storage cap; when reached, delete oldest cached screenshots first, then older nonessential cached report data. |
| P1 | Allow the user to disable history or switch into a session-only mode. |
| P2 | Provide optional export of non-sensitive history data after explicit user confirmation. |

Local saving defaults to 30 days of history and a 50 MB artifact cap. Users can change retention, disable saving for new scans, or delete existing data. Sensitive entries keep redacted metadata, and older records remain readable with masked previews. See the [local data model](../architecture/DATA_MODEL.md#7-mobile-local-persistence-model).

---

## 8. Non-functional requirements

### 8.1 Security

- HTTPS must be used for backend communication.
- The backend must validate URL schemes and destinations before analysis.
- The architecture must protect against server-side request forgery, including access to loopback, private networks, link-local addresses, and cloud metadata endpoints.
- Redirect targets must be revalidated; validation must not occur only on the initial URL.
- Browser workers must run with least privilege, no persistent credentials, and strict resource limits.
- Report screenshots and artifacts must be treated as untrusted content.
- Downloaded files must not be forwarded to mobile clients.
- Secrets must never be logged.
- Dependencies must be pinned and reviewed.

### 8.2 Privacy

- Only submit the URL required for analysis.
- Do not scan or upload contacts, photos, precise location, device identifiers, or unrelated user data.
- Publish a clear data-retention policy that separately explains local on-device retention and temporary backend retention.
- Automatically expire backend analysis artifacts.
- Make local persistence visible and deletable through the Data & Storage screen.
- Avoid storing full URLs longer than necessary when they may contain sensitive tokens.
- Do not use scan contents for advertising.
- Provide a privacy-friendly mode that uses local classification only.

### 8.3 Performance

- QR detection should feel near-instantaneous under normal lighting.
- Payload classification should be immediate and offline.
- Remote analysis should normally complete within 10–30 seconds.
- The UI should remain responsive while analysis is queued or running.
- The app should gracefully handle slow networks and intermittent connectivity.

### 8.4 Reliability

- Backend analysis jobs must be isolated so one malicious or hung page does not block other users.
- Worker failure should mark a job as failed or unknown rather than safe.
- Temporary threat-intelligence failure should degrade the result to "unknown" or explain reduced confidence.
- The service should use timeouts and retry-safe job semantics.

### 8.5 Accessibility and usability

- Use high-contrast risk indicators that do not depend on color alone.
- Support screen readers for scan results and explanations.
- Use plain-language summaries.
- Keep primary actions large and unambiguous.
- Avoid technical jargon in the primary flow.

### 8.6 Platform support

Initial target platforms:

- Android
- iOS

Camera behavior must be implemented and tested on real devices, not only emulators.

---

## 9. Primary user flows

### 9.1 Scan and inspect a URL

1. Scan a QR code using the camera or pick an image. The app classifies the result on the device.
2. Inspect the destination and any local warnings. Recognized credentials start masked, and ordinary copy uses the redacted link. Copying the full link or a Wi-Fi password from a live result requires separate confirmation of the system clipboard risk.
3. Choose **Quick check** for a direct static inspection, **Analyze in sandbox** when configured, or **Open in browser** for a confirmed external handoff. Dismissing a confirmation or replacing the scan leaves the pending action unperformed.
4. Review the resulting evidence or failure. If history is enabled, return to the saved entry to inspect its historical result.

### 9.2 Scan a Wi-Fi payload

1. Scan a Wi-Fi code to see its network name and security type. The password starts masked.
2. Choose **Reveal** to display the password, or choose **Copy password** and confirm the clipboard warning. The user can enter the details in system settings.

### 9.3 Scan a phone, SMS, payment, or deep-link payload

1. User scans the code.
2. App identifies the represented action.
3. App explains what would happen if the action is invoked.
4. User may copy the content or explicitly invoke the platform action where appropriate.
5. The handoff confirmation shows any relevant warnings. Payment payloads can be copied where supported and stay inert.

### 9.4 Offline scan

1. User scans a code without connectivity.
2. Local classification and local risk observations still work.
3. Network-dependent checks report failure if requested. A standalone build also shows **Sandbox unavailable** without trying to submit the URL.

---

## 10. Abuse and misuse considerations

The backend intentionally accesses user-supplied URLs and therefore can be abused. Requirements include:

- Strict per-IP and per-installation rate limits where feasible
- Request-size and URL-length limits
- Queue concurrency limits
- Blocking obviously invalid or prohibited destinations
- Egress filtering for internal/private network ranges
- Timeouts and browser process limits
- Protection against redirect-based validation bypasses
- Abuse monitoring and alerting
- A mechanism to disable analysis for categories of prohibited content

The service must not become an open proxy, crawler, port scanner, or file-download proxy.

---

## 11. Success metrics

Potential measures include:

- Percentage of scans successfully classified locally
- Median and 90th-percentile analysis completion time
- Percentage of analyses completing successfully
- Rate of false "no major indicators" reports later corrected by threat intelligence
- User comprehension of risk explanations through usability testing
- Percentage of users who understand that a green/no-indicator result is not a guarantee
- Abuse rate and blocked SSRF attempts
- Crash-free sessions
- Camera permission grant rate after explanation

Security efficacy should not be measured only by the number of threats blocked; false-confidence reduction is also important.

---

## 12. Out of scope

The first version should not attempt to:

- Guarantee that a page is safe
- Act as a general-purpose antivirus
- Execute or analyze downloaded malware on the device
- Provide a full VM control interface
- Crawl websites deeply
- Perform active vulnerability exploitation or aggressive scanning
- Bypass authentication or access private systems
- Become a proxy/VPN for normal browsing
- Automatically block or report content to third parties without user consent
- Create user accounts, server-side scan history, cloud synchronization, or a durable database of user-submitted URLs

Active exploitation or intrusive vulnerability scanning is explicitly out of scope.

---

## 13. Release phases

### Phase 1 — Safe local scanner

- Camera scanning
- Payload classification
- Clear result screens
- No automatic actions
- Local URL heuristics
- Basic privacy controls
- Local-only SQLite scan-history foundation
- Data & Storage screen foundation
- Android and iOS permission handling

This phase is useful even without the backend.

### Phase 2 — Remote analysis MVP

- REST analysis endpoint
- Asynchronous jobs
- Disposable headless-browser worker
- Redirect, TLS, screenshot, and basic behavior capture
- Risk report UI
- Local report-copy and screenshot/artifact persistence controls
- Strict resource limits and initial SSRF controls

### Phase 3 — Reputation and hardening

- Threat-intelligence integrations
- Improved risk scoring
- Egress proxy and stronger network controls
- Better abuse protection
- Backend report caching and expiration
- Local retention/storage-cap refinement and session-only mode

### Phase 4 — Advanced assurance

- gVisor, Kata Containers, Firecracker, or equivalent stronger isolation
- Passive technology/vulnerability indicators
- Optional researcher-oriented report details only if they do not compromise product simplicity

---

## 14. Key risks

### Security isolation risk

A browser or container escape in the analysis environment could compromise infrastructure. Mitigation requires layered isolation, least privilege, resource limits, egress filtering, and regular patching.

### False-confidence risk

Users may interpret "no major indicators" as safe. Product copy and visual design must continually communicate uncertainty.

### Privacy risk

Scanned URLs can contain personal tokens or private links. Retention, logging, and access controls must be conservative.

### Abuse risk

The backend can be misused as a crawler or internal-network probing tool. Abuse controls are mandatory, not optional.

### Platform constraints

iOS and Android camera behavior, permissions, external-open flows, and background execution differ. Real-device testing is necessary.

---

## 15. Open product questions

1. Are 30-day retention and a 50 MB screenshot/artifact cap the right launch defaults after usability testing?
2. Should first launch include a brief local-persistence notice, or is persistent settings visibility sufficient?
3. Should high-risk links be openable externally at all, or only copyable after warning?
4. What categories of content should the service refuse to analyze?
5. Should the app include a local-only privacy mode as a prominent feature?
6. Should reports include a confidence score separate from the risk score?
7. What branding/name should replace the current working title before release?

---

## Data export

**Settings → Export** creates a ZIP of CSV files and a manifest. The default **Redacted** profile includes metadata and URL origins. **Complete** includes retained content and requires confirmation. QR snapshots and page screenshots are independent, off-by-default options. The confirmation identifies the profile, date range, and selected image types before export. Sharing uses the system share sheet. See the [archive fields and privacy behavior](../privacy/PRIVACY.md#data-export-and-sharing).
