# Accessibility pre-audit (static, pre-human-testing)

> Phase 14 artifact. This is the automatable portion of the accessibility audit — it does
> **not** replace the human audit with TalkBack/VoiceOver, real text scaling, and reduced
> motion, which remain open tasks. Date: 2026-12-01.

## 1. Contrast ratios (computed, WCAG 2.x)

Relative luminance and contrast ratios computed per WCAG formulae for every
foreground/background pairing used by the Victorian palette (`lib/design/tokens.dart`
and `theme.dart`). **AA normal text requires 4.5:1; AA large text 3:1.**

| Pair | Ratio | AA normal | AA large |
|---|---|---|---|
| ink on ivory (body text) | 16.72 | PASS | PASS |
| ink on parchment (card text) | 14.81 | PASS | PASS |
| imperialPurple on ivory (headers) | 15.61 | PASS | PASS |
| royalPurple on ivory (links/accents) | 9.55 | PASS | PASS |
| ivory on imperialPurple (app bar) | 15.61 | PASS | PASS |
| ivory on royalPurple (buttons) | 9.55 | PASS | PASS |
| darkGold on ivory (accents) | 5.83 | PASS | PASS |
| darkGold on parchment | 5.16 | PASS | PASS |
| mutedBrass on ivory | 4.51 | PASS (marginal) | PASS |
| walnut on ivory (secondary text) | 8.78 | PASS | PASS |
| walnut on parchment | 7.78 | PASS | PASS |
| burnishedGold on imperialPurple (ornaments) | 6.90 | PASS | PASS |
| risk crimson on ivory / ivory on crimson | 7.57 | PASS | PASS |
| risk ochre on ivory / ivory on ochre | 6.73 | PASS | PASS |
| risk verdigris on ivory / ivory on verdigris | 5.89 | PASS | PASS |
| risk slate on ivory | 7.29 | PASS | PASS |
| lavender on night (dark body) | 14.39 | PASS | PASS |
| lavender on nightSurface | 12.95 | PASS | PASS |
| burnishedGold on night (dark accents) | 7.76 | PASS | PASS |
| dark risk high/suspicious/noMajor/unknown on night | 8.98–11.52 | PASS | PASS |

**Result: all 26 pairings pass AA for normal text.** The weakest pairing is
`mutedBrass on ivory` at 4.51 — barely above the 4.5 threshold. If mutedBrass is ever
used for small text in a new context, prefer `darkGold` (5.83) or darken the brass.
The computation script is preserved at the bottom of this document for reuse when the
palette changes.

## 2. Semantics labeling (static scan + manual verification)

Interactive and informational widgets across `lib/` were checked for screen-reader labels:

- All `IconButton` instances carry `tooltip` text (History, Settings, Scan from an image,
  Delete this scan, …). Flutter surfaces tooltips to screen readers.
- All `Image.memory`/`Image.file` instances carry `semanticLabel` ("Scanned QR code",
  "Screenshot taken in the sandbox", "Saved QR code", "Page screenshot").
- No bare `GestureDetector` interactions without semantics were found; primary actions use
  buttons with text labels.

**Result: no static gaps found.** Decorative ornaments should be verified as excluded
from the semantics tree during the human audit (they add noise if announced).

## 3. Touch targets

Flutter's `IconButton` enforces a 48x48dp minimum and Material buttons exceed it; no
custom small hit-targets were found in the scan. Ornamental tap areas and densely packed
rows in the history list should be spot-checked on a small device during the human audit.

## 4. Known items for the human audit (not statically verifiable)

- Screen-reader traversal order on the report screen (seal → verdict → indicators →
  screenshot) and whether the wax seal animation is announced meaningfully.
- Text scaling to 200%: parchment cards and fixed-height rows must not clip verdict text.
- Reduced motion: confirm scanning-line and seal-stamp animations are suppressed or
  inessential (information must not depend on animation).
- Camera viewfinder: contrast of the viewfinder reticle against varying real-world
  backgrounds is environment-dependent and needs physical testing.

## Appendix: contrast computation script

```python
def lum(hexv):
    hexv = hexv.lstrip('#')
    r, g, b = [int(hexv[i:i+2], 16) / 255 for i in (0, 2, 4)]
    def lin(c): return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)

def ratio(h1, h2):
    l1, l2 = lum(h1), lum(h2)
    lo, hi = min(l1, l2), max(l1, l2)
    return (hi + 0.05) / (lo + 0.05)
```
