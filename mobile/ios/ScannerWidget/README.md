# ScannerWidget — iOS widget extension

Swift sources for the Quisby-Rhinestone home-screen widget and Control Center
control. Everything here is complete and reviewable; what remains is Xcode
configuration, which must happen on a Mac because Flutter does not generate
extension targets.

## What is already done (no Mac needed)

- `quisbyrhinestone://` URL scheme registered in `Runner/Info.plist`. The app
  starts on the scanner, so opening `quisbyrhinestone://scan` lands on the
  scanner in both cold-start and warm-start cases with no routing code.
- All extension sources: `ScannerWidgetBundle.swift` (entry point),
  `ScannerHomeWidget.swift` (home-screen widget, small/medium/large),
  `ScannerControlWidget.swift` (Control Center control, iOS 18+),
  `Info.plist`, and the emblem asset catalog.

## What remains on a Mac (Xcode 16+ recommended)

1. Open `ios/Runner.xcworkspace` in Xcode.
2. **File → New → Target → Widget Extension**, name it `ScannerWidget`,
   bundle id `io.github.rouxxel.quisbyrhinestone.ScannerWidget`.
   - Do **not** check "Include Live Activity" or "Include Configuration App Intent".
   - When Xcode offers to activate the scheme, accept.
3. Delete the template files Xcode generated inside the new `ScannerWidget`
   group, then **add the files from this folder** (right-click the group →
   Add Files → select all `.swift` files, `Info.plist`, and `Assets.xcassets`).
   Make sure they belong to the **ScannerWidget** target, not Runner.
4. In the target's Build Settings, confirm `Info.plist` points at
   `ScannerWidget/Info.plist` (Xcode may have generated its own; use ours).
5. No App Groups or entitlements are needed: the widget shares no data with
   the app, it only deep-links.
6. Compile. One API detail is flagged in `ScannerControlWidget.swift`:
   the exact `OpenURLIntent` requirement shape. If the compiler rejects the
   instance `target` property, use `static var target` instead — this is the
   only expected compile fix.
7. Run on a device (widgets do not meaningfully work in the simulator's home
   screen). Then: long-press home screen → add widget → Quisby-Rhinestone;
   Control Center → edit → add control (iOS 18+).

## Verification checklist (ticks the remaining plan items)

- [ ] Widget appears in the picker with correct Victorian styling at all three sizes
- [ ] Widget tap opens the app on the scanner, cold and warm
- [ ] Control Center control works on iOS 18+, absent gracefully below
- [ ] `flutter analyze` / CI unaffected (this extension is outside Flutter's build)
