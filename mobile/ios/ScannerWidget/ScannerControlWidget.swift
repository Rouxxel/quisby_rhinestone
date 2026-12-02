import AppIntents
import SwiftUI
import WidgetKit

/// Control Center control (iOS 18+), the iOS equivalent of the Android Quick
/// Settings tile. Users add it themselves from Control Center editing mode.
@available(iOS 18.0, *)
struct ScannerControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(
            kind: "io.github.rouxxel.quisbyrhinestone.ScannerControlWidget"
        ) {
            ControlWidgetButton(action: OpenScannerIntent()) {
                Label("Scan QR", systemImage: "qrcode.viewfinder")
            }
        }
        .displayName("Scan QR")
        .description("Open Quisby-Rhinestone on the scanner.")
    }
}

/// Opens the app's custom URL scheme. NOTE: the exact `OpenURLIntent` requirement
/// shape is the one API detail to confirm at compile time; if the compiler
/// complains, the alternative is `static var target: URL` with no instance member.
@available(iOS 18.0, *)
struct OpenScannerIntent: OpenURLIntent {
    var target: URL {
        URL(string: "quisbyrhinestone://scan")!
    }

    init() {}
}
