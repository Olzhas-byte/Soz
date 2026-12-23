import SwiftUI
import FactoryDesign

/// Full-screen recording: timer, live waveform, stop and cancel.
struct RecorderView: View {
    @Environment(\.theme) private var theme
    @ObservedObject var recorder: AudioRecorder
    let onStop: () -> Void
    let onCancel: () -> Void

    @State private var confirmCancel = false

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
            .opacity(recorder.isInterrupted ? 0.3 : 1)

            if recorder.isInterrupted {
                VStack(spacing: 12) {
                    Text(recorder.isOutOfSpace
                        ? "Recording is paused: there is no free space on this iPhone. What you said is saved."
                        : "Recording is paused: the microphone is busy. What you said is saved.")
                        .font(theme.font(.body))
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.center)
                    Button("Go on recording") { recorder.resume() }
                        .buttonStyle(.factorySecondary)
                }
                .padding(.horizontal, 32)
            }

            Spacer()

            Button(action: onStop) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(theme.onAccent)
                    .frame(width: 30, height: 30)
                    .frame(width: 88, height: 88)
                    .background(theme.accent, in: Circle())
            }
            .accessibilityLabel(Text("Stop"))

            Button {
                // A slip of the finger next to "Stop" must not cost what was said.
                if recorder.elapsed < 3 {
                    onCancel()
                } else {
                    confirmCancel = true
                }
            } label: {
                Text("Cancel")
                    .font(theme.font(.body))
                    .foregroundStyle(theme.textSecondary)
                    .frame(minWidth: 120, minHeight: 44)
            }
            .padding(.bottom, 24)
        }
        .factoryScreen()
        .confirmationDialog("Delete what you have recorded?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: onCancel)
            Button("Go on recording", role: .cancel) {}
        }
    }
}
