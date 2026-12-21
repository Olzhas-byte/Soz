import SwiftUI
import FactoryDesign

/// Notices the open source libraries and speech models require apps to show.
struct LicensesView: View {
    @Environment(\.theme) private var theme

    private static let text: String = {
        guard let url = Bundle.main.url(forResource: "Licenses", withExtension: "txt") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }()

    var body: some View {
        ScrollView {
            Text(verbatim: Self.text)
                .font(.caption.monospaced())
                .foregroundStyle(theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
        }
        .factoryScreen()
        .navigationTitle("Licenses")
        .navigationBarTitleDisplayMode(.inline)
    }
}
