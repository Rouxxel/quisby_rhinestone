# ADR-0010: Victorian design system and bundled fonts

**Status:** Accepted  
**Date:** 2026-12-01  
**Decision owners:** Engineering and product

---

## Context

QR scanners are usually visually generic. The product wants a distinctive identity —
a Victorian-era royal aesthetic (deep purple, dark gold, ivory, wood, ornamentation) —
without sacrificing readability, accessibility, or performance.

## Decision

1. **Custom design system** in `mobile/lib/design/`: palette and ornament tokens, light and
   dark themes, and vector-drawn ornament components (`OrnateFrame`, `FiligreeDivider`,
   `WoodPanel`, `DamaskBackground`, `WaxSealBadge`, `CartoucheHeader`, `GiltButton`,
   `EngravedButton`, `ScannerViewfinder`).
2. **All decoration is drawn in code** (`CustomPainter`), not bitmap images: crisp at any
   density, tiny download size, no licensing surface.
3. **Bundled OFL fonts only:** Playfair Display (headings), EB Garamond (body), and
   Cinzel Decorative (wordmark/page titles only, never below 20px). Fonts ship inside the app
   with their license files; nothing is downloaded at runtime.
4. **Accessibility is a hard constraint, not a polish step:** WCAG AA contrast is enforced by
   a unit test over every text/background pair in both themes; risk verdicts are never
   color-only (wax seals carry icon and text); touch targets stay at 48dp; decorative animation
   honors reduced-motion settings; everything lays out at 2x text scale.
5. **Golden-image tests** pin the appearance, tagged `golden` because font rasterization is
   platform-dependent.
6. The primary material library is `material_ui`; screens do not import
   `package:flutter/material.dart` directly.

## Alternatives considered

### Stock Material theme

Rejected: visually interchangeable with every other scanner and inconsistent with the
product's identity.

### Bitmap ornament assets

Rejected for the core ornaments: heavier, resolution-dependent, and a licensing burden.
Hand-crafted raster art may still replace specific drawn ornaments later if supplied with a
compatible license.

### Runtime font loading (for example google_fonts)

Rejected: downloads at runtime are a privacy and reliability regression; bundling is
predictable and works offline.

## Consequences

### Positive

- distinctive, coherent identity across scanner, verdicts, and reports
- contrast and motion rules are machine-checked, not aspirational
- zero runtime font/asset network traffic

### Negative

- custom components must be maintained alongside framework updates
- goldens are platform-sensitive and must be regenerated deliberately
- ornate visuals demand discipline to avoid harming comprehension
