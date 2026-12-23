import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The recording on the Lock Screen and in the Dynamic Island: the time, "Stop", and "Go on" after a call.
struct RecordingActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivity.self) { context in
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    RecordingIcon(state: context.state)
                        .font(.title2)
                    RecordingStatus(state: context.state)
                    Spacer(minLength: 8)
                    RecordingClock(state: context.state)
                        .font(.system(.title2, design: .rounded))
                        .frame(width: 96, alignment: .trailing)
                }
                RecordingButtons(state: context.state)
            }
            .padding(16)
            .foregroundStyle(.white)
            .activityBackgroundTint(RecordWidgetView.background)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RecordingIcon(state: context.state)
                        .font(.title2)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RecordingClock(state: context.state)
                        .font(.system(.title3, design: .rounded))
                        .frame(width: 80, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    RecordingStatus(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    RecordingButtons(state: context.state)
                        .padding(.top, 6)
                }
            } compactLeading: {
                RecordingIcon(state: context.state)
            } compactTrailing: {
                RecordingClock(state: context.state)
                    .frame(width: 52, alignment: .trailing)
            } minimal: {
                RecordingIcon(state: context.state)
            }
            .keylineTint(RecordWidgetView.accent)
        }
    }
}

private struct RecordingIcon: View {
    let state: RecordingActivity.ContentState

    var body: some View {
        Image(systemName: state.phase == .recording ? "mic.fill" : "pause.fill")
            .foregroundStyle(state.phase == .recording ? RecordWidgetView.accent : .white)
            .accessibilityHidden(true)
    }
}

private struct RecordingStatus: View {
    let state: RecordingActivity.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.phase == .recording ? "Recording" : "Recording is paused")
                .font(.headline)
            if let reason {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var reason: LocalizedStringKey? {
        switch state.phase {
        case .recording: nil
        case .paused: "The microphone is busy. What you said is saved."
        case .stillBusy: "The microphone is still busy. Open Soz to go on."
        case .noSpace: "There is no free space on this iPhone."
        }
    }
}

private struct RecordingClock: View {
    let state: RecordingActivity.ContentState

    var body: some View {
        Group {
            if state.phase == .recording {
                // Counts by itself, the app does not have to update it.
                Text(state.start, style: .timer)
            } else {
                Text(Duration.seconds(state.elapsed).formatted(.time(pattern: state.elapsed < 3600 ? .minuteSecond : .hourMinuteSecond)))
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

private struct RecordingButtons: View {
    let state: RecordingActivity.ContentState

    var body: some View {
        HStack(spacing: 10) {
            if state.phase != .recording {
                if #available(iOS 18.0, *) {
                    Button(intent: GoOnRecordingAudioIntent()) { label("Go on", "mic.fill", .white.opacity(0.18)) }
                } else {
                    Button(intent: GoOnRecordingIntent()) { label("Go on", "mic.fill", .white.opacity(0.18)) }
                }
            }
            Button(intent: StopRecordingIntent()) { label("Stop", "stop.fill", RecordWidgetView.accent) }
        }
        .buttonStyle(.plain)
    }

    private func label(_ title: LocalizedStringKey, _ icon: String, _ color: Color) -> some View {
        Label(title, systemImage: icon)
            .font(.system(.body, design: .rounded, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(color, in: Capsule())
    }
}
