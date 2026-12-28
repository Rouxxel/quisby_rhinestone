# Product Requirements Document (PRD)

The [Quisby Rhinestone product requirements](../product/PRD.md) are maintained under `documentation/product/`. Use that document as the source of truth for the product flows, scope, and success criteria.

## Delta: Lookalike domains in Quick Check

### 1. Problem & Goal

Quick Check now provides on-device hostname evidence for Latin and Cyrillic resemblance. These requirements describe the shipped hostname feature. See the [product flow](../product/PRD.md#74-on-device-quick-check) for other Quick Check behavior.

### 2. Core User Flows & Features

- Check the scanned hostname before connecting. Show a lookalike warning in the consent flow even if the general disclosure was previously accepted. Cancelling sends no request. Keep available findings visible if the request fails.
- In results, attribute findings to the scanned hostname or the relevant observed redirect. Show validated Unicode and ASCII forms as separate, selectable plain text with explicit labels.
- Warn on a Latin–Cyrillic mix with confusable characters. Show a whole-label Cyrillic-to-Latin resemblance as lower-confidence information. Show other internationalized names without a lookalike warning.
- Replace the generic Punycode risk points in Quick Check. Only the stronger finding contributes to the score, once per report.
- Follow the existing [Victorian design system](../architecture/decisions/ADR-0010-victorian-design-system.md). Use text labels so the evidence level is apparent without color.

### 3. Explicit Non-Goals

- Brand matching, reputation feeds, character spoofing outside hostnames, and changes to remote sandbox scoring.
- Changes to request destinations or existing network and redirect guardrails.

### 4. Global Success Criteria

- Equivalent Unicode and ASCII names produce the same findings. Tests cover mixed-script and whole-label resemblance, ordinary internationalized and ASCII names, malformed input, and Unicode outside the hostname.
- Pressing cancel on a warning sends zero requests. Available findings survive fetch failure. Redirect-only findings identify the appropriate hop.
- Repeated warnings contribute to risk once. Ordinary internationalized and lower-confidence findings contribute no lookalike risk. Older saved reports remain readable, and scanning opens nothing automatically.

References: [Unicode security mechanisms](https://www.unicode.org/reports/tr39/) and [Unicode IDNA processing](https://www.unicode.org/reports/tr46/).
