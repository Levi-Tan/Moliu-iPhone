import SwiftUI
import WidgetKit

struct CaptureEntry: TimelineEntry { let date: Date }
struct CaptureProvider: TimelineProvider {
    func placeholder(in context: Context) -> CaptureEntry { CaptureEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (CaptureEntry) -> Void) { completion(CaptureEntry(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CaptureEntry>) -> Void) { completion(Timeline(entries: [CaptureEntry(date: Date())], policy: .never)) }
}
struct CaptureWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: CaptureEntry
    @Environment(\.colorScheme) private var colorScheme
    private var accent: Color {
        colorScheme == .dark ? Color(red: 0.48, green: 0.73, blue: 0.60) : Color(red: 0.21, green: 0.48, blue: 0.36)
    }
    var body: some View {
        Group {
            if family == .accessoryCircular {
                Image(systemName: "square.and.pencil").font(.title2).widgetAccentable()
            } else if family == .accessoryRectangular {
                HStack { Image(systemName: "square.and.pencil").font(.title2); VStack(alignment: .leading) { Text("墨流").font(.headline); Text("新建记录").font(.caption) } }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Image(systemName: "square.and.pencil").foregroundStyle(accent); Text("墨流").font(.subheadline.weight(.semibold)); Spacer() }
                    Spacer(minLength: 0)
                    Text("新建记录").font(.system(size: 22, weight: .semibold))
                    HStack { Text("文字 · 照片").font(.caption).foregroundStyle(.secondary); Spacer(); Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(accent) }
                }
            }
        }.containerBackground(for: .widget) { Color(uiColor: .systemBackground) }.widgetURL(URL(string: "moliu://new"))
    }
}
@main struct CaptureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MoliuCapture", provider: CaptureProvider()) { entry in CaptureWidgetView(entry: entry) }
            .configurationDisplayName("墨流 · 快速记录").description("轻点打开新建记录，支持文字和照片。")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}
