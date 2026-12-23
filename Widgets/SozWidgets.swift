import AppIntents
import SwiftUI
import WidgetKit

@main
struct SozWidgets: WidgetBundle {
    var body: some Widget {
        RecordWidget()
        RecordingActivityWidget()
        if #available(iOSApplicationExtension 18.0, *) {
            RecordControl()
        }
    }
}

// MARK: - Home Screen and Lock Screen

struct RecordEntry: TimelineEntry {
    let date: Date
}

/// The widget never changes, so one entry is enough.
struct RecordProvider: TimelineProvider {
    func placeholder(in context: Context) -> RecordEntry {
        RecordEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (RecordEntry) -> Void) {
        completion(RecordEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RecordEntry>) -> Void) {
        completion(Timeline(entries: [RecordEntry(date: .now)], policy: .never))
    }
}

struct RecordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RecordWidget", provider: RecordProvider()) { _ in
            RecordEntryView()
                .widgetURL(RecordingRequest.url)
        }
        .configurationDisplayName("Record")
        .description("Starts a new recording with one tap.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct RecordEntryView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill")
                    .font(.title2)
                    .widgetAccentable()
            }
            .accessibilityLabel(Text("Record"))
            .containerBackground(.clear, for: .widget)
        case .accessoryRectangular:
            HStack(spacing: 10) {
                Image(systemName: "mic.fill")
                    .font(.title2)
                    .widgetAccentable()
                VStack(alignment: .leading) {
                    Text("Record")
                        .font(.headline)
                    Text(verbatim: "Soz")
                        .font(.caption)
                }
                Spacer(minLength: 0)
            }
            .containerBackground(.clear, for: .widget)
        case .accessoryInline:
            Label("Record", systemImage: "mic.fill")
                .containerBackground(.clear, for: .widget)
        default:
            RecordWidgetView()
                .containerBackground(RecordWidgetView.background, for: .widget)
        }
    }
}

// MARK: - Control Center, Lock Screen corner, Action button

@available(iOS 18.0, *)
struct RecordControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "RecordControl") {
            ControlWidgetButton(action: StartRecordingIntent()) {
                Label("Record", systemImage: "mic.fill")
            }
        }
        .displayName("Record in Soz")
        .description("Starts a new recording with one tap.")
    }
}
