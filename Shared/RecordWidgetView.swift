import SwiftUI

/// The Home Screen look of the widget. Shared so that the app can show it in demo mode.
struct RecordWidgetView: View {
    static let accent = Color(red: 1, green: 0.27, blue: 0.23)
    static let background = Color(red: 0.043, green: 0.043, blue: 0.047)

    var body: some View {
        VStack(alignment: .leading) {
            Image(systemName: "mic.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(Self.accent, in: Circle())
            Spacer()
            Text("Record")
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(.white)
            Text(verbatim: "Soz")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
