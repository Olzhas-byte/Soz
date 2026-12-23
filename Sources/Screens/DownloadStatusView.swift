import SwiftUI
import FactoryDesign

/// Progress of a model download: how much is done, how long it will take and what happens if the connection is lost.
struct DownloadStatusView: View {
    @Environment(\.theme) private var theme

    let fraction: Double
    let bytes: Int64
    /// Nil when this download can neither be stopped nor go on without the app.
    let onCancel: (() -> Void)?

    private struct Sample {
        let date: Date
        let fraction: Double
    }

    /// The last half a minute, to tell the speed.
    @State private var samples: [Sample] = []

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            VStack(alignment: .leading, spacing: 8) {
                ProgressView(value: fraction)
                Text(String(localized: "Downloading…") + " \(Int(fraction * 100))% · " + megabytes)
                    .monospacedDigit()
                    .foregroundStyle(theme.textPrimary)
                Text(details(at: timeline.date))
                    .foregroundStyle(theme.textSecondary)
                if let onCancel {
                    Button("Stop the download", action: onCancel)
                        .foregroundStyle(theme.textSecondary)
                        .underline()
                        .frame(minHeight: 44)
                }
            }
            .font(theme.font(.footnote))
        }
        .onAppear {
            samples = [Sample(date: Date(), fraction: fraction)]
        }
        .onChange(of: fraction) { _, new in
            let now = Date()
            samples = samples.filter { now.timeIntervalSince($0.date) < 30 } + [Sample(date: now, fraction: new)]
        }
    }

    private var megabytes: String {
        let total = Int(bytes / 1_000_000)
        return "\(Int(fraction * Double(total))) / \(total) " + String(localized: "MB")
    }

    private func details(at date: Date) -> String {
        guard let last = samples.last else { return " " }
        if date.timeIntervalSince(last.date) > 15 {
            return onCancel == nil
                ? String(localized: "The connection is slow or lost.")
                : String(localized: "The connection is slow or lost. The download will go on by itself.")
        }
        let leave = onCancel == nil
            ? String(localized: "Keep Soz open.")
            : String(localized: "You can leave Soz, the download will go on.")
        guard let first = samples.first, last.date.timeIntervalSince(first.date) > 3, last.fraction > first.fraction else {
            return leave
        }
        let speed = (last.fraction - first.fraction) / last.date.timeIntervalSince(first.date)
        let minutes = Int(((1 - fraction) / speed / 60).rounded(.up))
        let left = minutes <= 1 ? String(localized: "Less than a minute left.") : String(localized: "About \(minutes) min left.")
        return left + " " + leave
    }
}
