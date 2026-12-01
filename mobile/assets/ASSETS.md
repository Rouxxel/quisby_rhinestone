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

All branding artwork was supplied by the project owner (Sebastian Russo), November 2026. The emblem and logo were generated with Google Gemini; the icon pack was produced with appicon.co from the emblem. Confirm that Google's Gemini terms permit commercial use for the generating account before store publication.

| File | Description | Used for |
|---|---|---|
| `branding/source/init_logo.jpeg` | Original logo: emblem with "QUISBY-RHINESTONE" wordmark on off-white | Source of `logo.png` |
| `branding/source/init_logo_no_text.jpeg` | Original emblem without wordmark | Source of `emblem.png`, `splash.png`, backend favicon |
| `branding/logo.png` | Logo with the background keyed out, trimmed | In-app branding, store listing |
| `branding/emblem_inapp.webp` | Emblem downscaled to 384 px wide for in-app display | Settings screen About section |
| `branding/emblem.png` | Emblem with the background keyed out, trimmed | In-app branding |
| `branding/splash.png` | Emblem centered on a transparent 1152 × 1152 canvas (central 60%) | Native splash screens (`flutter_native_splash.yaml`) |
| `branding/app_icons/` | appicon.co pack: iOS `AppIcon.appiconset`, iOS 26 `AppIcon.icon`, Android mipmaps, adaptive foreground, store icons | Launcher icons |

Wiring:

- iOS: `ios/Runner/Assets.xcassets/AppIcon.appiconset/` is copied from `branding/app_icons/Assets.xcassets/AppIcon.appiconset/`.
- Android: `mipmap-*/ic_launcher.png` come from the pack; the adaptive icon uses the pack's `adaptive-foreground.png` (scaled into `drawable-*/ic_launcher_foreground.png`) on the matching cream background `#F6F5F0`.
- Splash: `dart run flutter_native_splash:create` (config: `flutter_native_splash.yaml`).
- Backend: `backend/src/core_specs/assets/favicon.ico` (16–64 px) is generated from the emblem.

Background removal for `logo.png`, `emblem.png`, and `splash.png` keys out the off-white backdrop and un-premultiplies the edges to avoid a cream halo.

Known limitations of the supplied artwork:

- the QR pattern inside the emblem is blurred in the original;
- the icon pack squeezes the wide emblem into a square, so the ring appears slightly oval in the launcher icons.
