import SwiftUI
import FactoryDesign

/// Full-screen recording: timer, live waveform, stop and cancel.
struct RecorderView: View {
    @Environment(\.theme) private var theme
    @ObservedObject var recorder: AudioRecorder
    let onStop: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 40) {
            Spacer()

            Text(recorder.elapsed.clockString)
                .font(.system(size: 64, weight: .light, design: .rounded))
                .monospacedDigit()

            HStack(alignment: .center, spacing: 3) {
                ForEach(Array(recorder.levels.enumerated()), id: \.offset) { _, level in
                    Capsule()
                        .fill(theme.accent)
                        .frame(width: 3, height: 6 + CGFloat(level) * 90)
                }
            }
            .frame(height: 100)
            .animation(.linear(duration: 0.1), value: recorder.levels)

            Spacer()

            Button(action: onStop) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(theme.onAccent)
                    .frame(width: 30, height: 30)
                    .frame(width: 88, height: 88)
                    .background(theme.accent, in: Circle())
            }
            .accessibilityLabel(Text("Stop"))

            Button("Cancel", action: onCancel)
                .font(theme.font(.body))
                .foregroundStyle(theme.textSecondary)
                .padding(.bottom, 24)
        }
        .factoryScreen()
    }
}
