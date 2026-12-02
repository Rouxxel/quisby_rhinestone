import SwiftUI
import WidgetKit

/// Home-screen widget: Victorian-styled scan button that deep-links into the app.
///
/// iOS widgets are timeline-rendered SwiftUI snapshots, so — exactly as on
/// Android — a live camera stream inside the widget is architecturally
/// impossible. The whole widget deep-links to `quisbyrhinestone://scan`, and
/// since the app starts on the scanner, the tap-to-scanning path is minimal.
struct ScannerHomeWidget: Widget {
    let kind = "io.github.rouxxel.quisbyrhinestone.ScannerHomeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScannerTimelineProvider()) { entry in
            ScannerWidgetView()
                .widgetURL(URL(string: "quisbyrhinestone://scan"))
                .containerBackground(Color(red: 0x38 / 255, green: 0x18 / 255, blue: 0x2F / 255), for: .widget)
        }
        .configurationDisplayName("Scan a code")
        .description("Open Quisby-Rhinestone on the scanner.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// Static content: nothing on the widget ever changes, so a single entry is enough.
struct ScannerTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScannerEntry { ScannerEntry() }
    func getSnapshot(in context: Context, completion: @escaping (ScannerEntry) -> Void) {
        completion(ScannerEntry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ScannerEntry>) -> Void) {
        completion(Timeline(entries: [ScannerEntry()], policy: .never))
    }
}

struct ScannerEntry: TimelineEntry {
    let date = Date()
}

struct ScannerWidgetView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image("Emblem")
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 72)
                .accessibilityLabel("Quisby-Rhinestone emblem")

            Text("Quisby-Rhinestone")
                .font(.system(.headline, design: .serif))
                .foregroundStyle(Color(red: 0xFB / 255, green: 0xF7 / 255, blue: 0xEE / 255))

            HStack(spacing: 6) {
                Image(systemName: "qrcode.viewfinder")
                Text("Scan a code")
                    .font(.system(.subheadline, design: .serif))
                    .fontWeight(.semibold)
            }
            .foregroundStyle(Color(red: 0x2B / 255, green: 0x11 / 255, blue: 0x0B / 255))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(red: 0xC9 / 255, green: 0xA1 / 255, blue: 0x4A / 255))
            )
        }
        .padding()
    }
}
