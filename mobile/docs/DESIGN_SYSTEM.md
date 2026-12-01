# Quisby-Rhinestone Design System

A Victorian royal aesthetic: imperial purple, dark gold, and ivory, set against carved mahogany and walnut, with gilded frames, damask, filigree, cartouches, and wax seals. Ornament supports meaning and never replaces clarity; every decision below keeps text readable and the app accessible.

Code lives in [`lib/design/`](../lib/design/):

| File | Contents |
|---|---|
| `tokens.dart` | Palette, `RiskPalette`, `OrnamentPalette`, `contrastRatio` |
| `typography.dart` | Font families and the type scale |
| `theme.dart` | Light and dark `ThemeData`, `Theme.of(context).riskPalette` / `.ornaments` |
| `ornaments/` | Ornament widgets (export barrel: `ornaments.dart`) |

## Visual direction

| Motif | Where it appears | Implementation |
|---|---|---|
| Gilded frames | Cards, dialogs, explanations | `OrnateFrame` (double gilt rule, corner scrolls and lozenges) |
| Filigree | Section breaks | `FiligreeDivider` (tapering rules, scrolls, fleuron) |
| Carved dark wood | App bars, bottom bars, scanner chrome | `WoodPanel` (mahogany/walnut grain, carved inset, gilt bead); app bars use `woodDark` |
| Damask | Scaffold backgrounds | `DamaskBackground` (quatrefoil and lozenge repeat at low opacity) |
| Cartouche | Page titles | `CartoucheHeader` (notched shield, engraved capitals) |
| Wax seal | Analysis verdicts | `WaxSealBadge` (scalloped seal in the risk color) |
| Brass and gilt hardware | Buttons | `GiltButton` (gilt plate), `EngravedButton` (gilt outline) |
| Gilded viewfinder | Camera scanner | `ScannerViewfinder` (dimmed surround, corner flourishes) |
| Parchment and ivory | Surfaces | `ColorScheme.surface` / `surfaceContainer*` |
| Gothic Revival and heraldry | Future artwork (crowns, fleur-de-lis, quatrefoils) | Quatrefoils already in the damask; further heraldic art comes from supplied assets |

All ornaments are vector (`CustomPainter`) and theme-aware, so they stay crisp at every size and switch automatically between light and dark themes.

## Palette

| Token | Hex | Role |
|---|---|---|
| `imperialPurple` | `#2E0F40` | Deepest purple: inverse surfaces, dark accents |
| `royalPurple` | `#5B2A7A` | Light-theme primary |
| `lavender` | `#E9DDF2` | Primary container tint |
| `darkGold` | `#7A5C14` | Light-theme secondary, frame gilt, gold text on light surfaces |
| `burnishedGold` | `#C9A14A` | Dark-theme primary, gilt highlights, gilt button plate |
| `mutedBrass` | `#8A6E32` | Light-theme outlines (UI boundaries only, never body text) |
| `ivory` | `#FBF7EE` | Light surface, text on dark/wood/purple |
| `parchment` | `#F3E9D2` | Cards and ornament paper |
| `pureWhite` | `#FFFFFF` | Highest-contrast surface |
| `mahogany` | `#4A1F14` | App bars, wood, tertiary |
| `walnut` | `#5C4033` | Wood grain highlight |
| `ink` | `#1C1424` | Body text on light surfaces, text on gold |
| `night` / `nightSurface` | `#1B0A26` / `#2A1238` | Dark theme surface and containers |

### Risk colors

Distinct hues so verdicts are never confused, plus an icon and a text label on every seal (color is never the only signal):

| Level | Light | Dark | Seal text |
|---|---|---|---|
| High | Crimson `#9B1B30` | `#F49AA8` | HIGH RISK |
| Suspicious | Ochre `#7A4E00` | `#F2C46B` | SUSPICIOUS |
| No major indicators | Verdigris `#2E6B4F` | `#8FD4B0` | NO MAJOR SIGNS |
| Unknown | Slate `#55505E` | `#C9C2D3` | UNKNOWN |

There is no "safe" level or color.

## Contrast (WCAG 2.2 AA)

`test/design/tokens_test.dart` asserts every pairing:

- 4.5:1 for all text on its surface: on-colors over primary/secondary/tertiary/error/containers, text on wood, risk colors as text and as seal backgrounds, gilt-button text.
- 3:1 for UI boundaries: outlines, frame lines, brass rules.

Widget tests additionally run Flutter's `textContrastGuideline`, `androidTapTargetGuideline`, and `labeledTapTargetGuideline` on the buttons. Any new color pairing must be added to the contrast test.

## Typography

| Use | Family | Notes |
|---|---|---|
| Display, headline, `titleLarge` | Playfair Display (variable, weight 600) | High-contrast Victorian serif |
| Body, labels, `titleMedium`/`titleSmall` | EB Garamond (variable) | Old-style book face; sizes are one step larger than Material defaults because of its small x-height (body 16–18, labels ≥ 13) |
| Wordmark, cartouche titles | Cinzel Decorative (bold) | Engraved capitals, **never below 20 logical pixels and never for running text** (enforced by an assertion) |

Fonts are bundled under `assets/fonts/` with their Open Font License files and are never fetched at runtime, for privacy and offline use. Variable weights are applied through `FontVariation.weight`.

### Text scaling

Components wrap instead of truncating: cartouche titles and frame contents wrap, buttons grow vertically, and seal lettering wraps inside the seal before scaling down. `test/design/ornaments_test.dart` renders all components at 2× text scale in both themes and fails on any overflow.

## Motion

Two decorative animations exist, and both are disabled when the platform requests reduced motion (`MediaQuery.disableAnimationsOf`):

- the wax-seal "stamp" when a verdict appears;
- a slow gilt shimmer around the scanner viewfinder.

New animations must follow the same rule.

## Accessibility rules

- Decorative painting is excluded from semantics (dividers, viewfinder); meaningful widgets carry labels (`WaxSealBadge` announces "Verdict: …", `CartoucheHeader` is a header).
- Buttons are built on Material buttons: 48 dp minimum height, focus, keyboard, disabled states, and semantics come for free.
- Risk is always communicated by color **and** icon **and** text.
- The damask pattern is kept at very low opacity so text over it keeps its measured contrast.

## Golden tests

`test/design/ornaments_golden_test.dart` captures the ornament gallery and the viewfinder in both themes (`test/design/goldens/`). Font rasterization differs per operating system, so goldens carry the `golden` tag:

```bash
flutter test --exclude-tags golden            # regular test run (CI)
flutter test --tags golden                    # compare goldens on the generating platform
flutter test --tags golden --update-goldens   # regenerate after an intentional visual change
```

Review regenerated images before committing them.

## Assets

Artwork and texture requirements, placeholders, and licenses are tracked in [`assets/ASSETS.md`](../assets/ASSETS.md).

## Token hierarchy

```mermaid
flowchart TD
    PRIM[Primitive values - exact hex colors spacing numbers font sizes] --> TOK[Semantic tokens - VictorianPalette VictorianSpacing VictorianTypography]
    TOK --> THEME[VictorianTheme - ThemeData assembly]
    THEME --> COMP[Components - wax seal parchment cards ornament dividers]
    COMP --> SCREENS[Screens - scanner report export settings]
    THEME -->|accessed via| EXT[Theme.of context - never hardcode primitives in screens]
```
