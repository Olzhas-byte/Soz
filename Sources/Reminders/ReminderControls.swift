import SwiftUI
import UIKit
import FactoryDesign

/// A switch for one kind of reminder. iOS asks for the permission when it is turned on.
struct ReminderToggle: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var reminders: TaskReminders
    let kind: TaskReminders.Kind
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    @State private var isDenied = false

    var body: some View {
        Toggle(isOn: Binding(
            get: { reminders.enabled.contains(kind) },
            set: { isOn in Task { isDenied = await !reminders.set(kind, on: isOn) } }
        )) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(theme.font(.body))
                Text(text)
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .tint(theme.accent)
        .modifier(PermissionAlert(isPresented: $isDenied))
    }
}

/// Offers to turn a kind of reminder on where it is missing.
struct ReminderOffer: View {
    @EnvironmentObject private var reminders: TaskReminders
    let kind: TaskReminders.Kind
    let title: LocalizedStringKey
    let icon: String
    @State private var isDenied = false

    var body: some View {
        Button {
            Task { isDenied = await !reminders.set(kind, on: true) }
        } label: {
            Label(title, systemImage: icon)
        }
        .buttonStyle(.factorySecondary)
        .modifier(PermissionAlert(isPresented: $isDenied))
    }
}

struct PermissionAlert: ViewModifier {
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.alert("Permission needed", isPresented: $isPresented) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow it for Soz in the iPhone settings, then turn this on again.")
        }
    }
}
