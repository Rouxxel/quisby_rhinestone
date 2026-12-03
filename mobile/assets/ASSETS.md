# Asset register

Every file under `mobile/assets/` must be listed here with its source and license before it is committed.

## Structure

| Folder | Contents |
|---|---|
| `fonts/` | Bundled typefaces, one folder per family, each with its license |
| `images/ornaments/` | Ornament artwork (frames, crests, fleur-de-lis, crowns) |
| `images/textures/` | Wood, paper, and damask textures |
| `branding/` | Logo, launcher icon source, splash artwork |

## Fonts

| Family | Files | Source | License | Copyright |
|---|---|---|---|---|
| Playfair Display | `fonts/PlayfairDisplay/PlayfairDisplay-Variable.ttf`, `PlayfairDisplay-Italic-Variable.ttf` | [google/fonts `ofl/playfairdisplay`](https://github.com/google/fonts/tree/main/ofl/playfairdisplay) | SIL Open Font License 1.1 (`fonts/PlayfairDisplay/OFL.txt`) | 2017 The Playfair Display Project Authors |
| EB Garamond | `fonts/EBGaramond/EBGaramond-Variable.ttf`, `EBGaramond-Italic-Variable.ttf` | [google/fonts `ofl/ebgaramond`](https://github.com/google/fonts/tree/main/ofl/ebgaramond) | SIL Open Font License 1.1 (`fonts/EBGaramond/OFL.txt`) | 2017 The EB Garamond Project Authors |
| Cinzel Decorative | `fonts/CinzelDecorative/CinzelDecorative-Regular.ttf`, `CinzelDecorative-Bold.ttf` | [google/fonts `ofl/cinzeldecorative`](https://github.com/google/fonts/tree/main/ofl/cinzeldecorative) | SIL Open Font License 1.1 (`fonts/CinzelDecorative/OFL.txt`) | 2012 Natanael Gama |

The Open Font License allows bundling the fonts in the app; the license files must ship alongside them, and the reserved font names must not be used for modified versions.

## Placeholders currently in use

Until final artwork is supplied, all ornaments and textures are drawn in code (`lib/design/ornaments/`), so no image placeholders are bundled:

| Needed asset | Current stand-in |
|---|---|
| Wood texture | `WoodPanel` procedural grain |
| Damask / paper texture | `DamaskBackground` vector pattern, flat parchment |
| Frame and corner ornaments | `OrnateFrame`, `CartoucheHeader`, `FiligreeDivider` vectors |
| Wax-seal artwork | `WaxSealBadge` vector seal |
| Wood, damask, and ornament artwork | Drawn in code (see above) |

## Requested from the project owner

| Asset | Format | Notes |
|---|---|---|
| App logo | SVG or 1024 × 1024 PNG with transparency | Used for the splash screen, onboarding, and store listing |
| Launcher icon | 1024 × 1024 PNG, plus a foreground layer for Android adaptive icons | Generated into all sizes with `flutter_launcher_icons` |
| Splash artwork | 1152 × 1152 PNG (centered, works on ivory and on night purple) | Generated with `flutter_native_splash` |
| Wood textures (optional) | Seamless 512 × 512 PNG/WebP, mahogany and walnut | Would replace the procedural grain |
| Ornament artwork (optional) | SVG | Frame corners, crown, fleur-de-lis, crests |

Each supplied file needs: its source, the author, and a license that allows use in a published app.

## Supplied assets

All branding artwork was supplied by the project owner (Sebastian Russo). The current (v3) emblem and the icon pack were supplied in December 2026; the v3 emblem was generated with Google Gemini and the icon pack produced with appicon.co from it. Confirm that Google's Gemini terms permit commercial use for the generating account before store publication.

| File | Description | Used for |
|---|---|---|
| `others/logo_v3.jpeg` | v3 emblem: crowned shield with QR motif and fleur-de-lis on deep purple `#38182F` | Master artwork for all v3 branding |
| `branding/logo.png` | The v3 emblem upscaled to 1024 px | In-app branding, store listing |
| `branding/emblem.png` | Same as `logo.png` | In-app branding |
| `branding/emblem_inapp.webp` | Emblem downscaled to 384 px for in-app display | Settings screen About section |
| `branding/splash.png` | Full-bleed 1152 × 1152 splash: emblem centred at 60%, purple extended by edge replication so there is no tile seam | Native splash screens (`flutter_native_splash.yaml`) |
| `branding/app_icons/` | appicon.co pack: iOS `AppIcon.appiconset`, iOS 26 `AppIcon.icon`, Android mipmaps, adaptive foreground, store icons | Launcher icons |
| `branding/source/init_logo.jpeg`, `init_logo_no_text.jpeg` | v1 artwork (superseded by v3, kept for reference) | — |
| `others/logo_v2.jpeg` | v2 artwork (superseded, kept for reference) | — |
| `images/ornaments/fleur_de_lis.png` | Standalone gilt fleur-de-lis artwork (user-supplied `fleur_de_lis.jpeg`), white background flood-keyed, JPEG specks removed, cropped to content — replaces the earlier emblem extraction, which was cut off | `AmbientFleurs` background ornament |

Wiring:

- iOS: `ios/Runner/Assets.xcassets/AppIcon.appiconset/` is copied from `branding/app_icons/Assets.xcassets/AppIcon.appiconset/`.
- Android: `mipmap-*/ic_launcher.png` come from the pack; the adaptive icon uses the pack's `adaptive-foreground.png` (scaled into `drawable-*/ic_launcher_foreground.png`) on the matching deep purple background `#38182F`.
- Splash: `dart run flutter_native_splash:create` (config: `flutter_native_splash.yaml`); the splash background colour is `#38182F` in both light and dark mode so the full-bleed artwork blends seamlessly.
- Backend: `backend/src/core_specs/assets/favicon.ico` (16–64 px) is generated from the v3 emblem.

Why the v3 emblem is not keyed out: the artwork intentionally reuses the same deep purple for the backdrop, the QR dark modules, and the wood-panel shadows, so colour keying cannot separate background from content. Instead the purple is treated as part of the brand: splash and adaptive-icon backgrounds match it exactly.

Known limitations of the supplied artwork:

- the QR pattern inside the emblem is blurred in the original;
- the icon pack squeezes the wide emblem into a square, so the ring appears slightly oval in the launcher icons;
- the v3 master is 663 × 664 px, so large-format uses are mild upscales.
