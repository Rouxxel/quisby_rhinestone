import SwiftUI
import WidgetKit

/// Entry point of the widget extension. The home-screen widget is available on
/// every supported iOS version; the Control Center control requires iOS 18.
@main
struct ScannerWidgetBundle: WidgetBundle {
    var body: some Widget {
        ScannerHomeWidget()
        if #available(iOS 18.0, *) {
            ScannerControlWidget()
        }
    }
}
