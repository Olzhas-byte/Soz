import SwiftUI
import FactoryCore
import FactoryDesign

/// Everything that makes this app itself: style and links.
enum AppContent {
    static let theme: Theme = {
        var theme = Theme.minimal
        theme.accent = Color(hex: 0xFF453A)
        theme.onAccent = .white
        theme.background = Color(hex: 0x0B0B0C)
        theme.surface = Color(hex: 0x1A1A1C)
        theme.textPrimary = Color(hex: 0xF2F2F2)
        theme.textSecondary = Color(hex: 0x9A9AA0)
        theme.cornerRadius = 16
        return theme
    }()

    static let config = AppConfig(
        displayName: "Soz",
        privacyPolicyURL: URL(string: "https://olzhas-byte.github.io/Soz/privacy.html"),
        termsURL: nil,
        supportEmail: nil
    )
}
