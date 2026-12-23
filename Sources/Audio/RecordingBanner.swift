import ActivityKit
import Foundation

/// Shows the recording on the Lock Screen and keeps it up to date. Without the permission for Live Activities does nothing.
@MainActor
final class RecordingBanner {
    private var activity: Activity<RecordingActivity>?
    /// One after the other, so that an older state never arrives last.
    private var last: Task<Void, Never>?

    func show(_ phase: RecordingActivity.ContentState.Phase, elapsed: TimeInterval) {
        let state = RecordingActivity.ContentState(phase: phase, elapsed: elapsed, start: Date().addingTimeInterval(-elapsed))
        let content = ActivityContent(state: state, staleDate: nil)
        guard let activity else {
            activity = try? Activity.request(attributes: RecordingActivity(), content: content)
            return
        }
        let previous = last
        last = Task {
            await previous?.value
            await activity.update(content)
        }
    }

    func hide() {
        guard let activity else { return }
        self.activity = nil
        let previous = last
        last = Task {
            await previous?.value
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Returns when the last change is on the screen.
    func settle() async {
        await last?.value
    }
}
