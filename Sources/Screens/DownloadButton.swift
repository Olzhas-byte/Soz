import SwiftUI
import FactoryDesign

/// Starts the download of a model. On mobile data asks first: it is half a gigabyte.
struct DownloadButton: View {
    let title: String
    let size: String
    let action: () -> Void

    @State private var asks = false

    var body: some View {
        Button {
            if Connection.isMobile { asks = true } else { action() }
        } label: {
            Text(title)
        }
        .buttonStyle(.factoryPrimary)
        .alert("Download over mobile data?", isPresented: $asks) {
            Button("Download", action: action)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(String(localized: "Will download:") + " " + size)
        }
    }
}
