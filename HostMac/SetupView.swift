import ServiceManagement
import SwiftUI

/// Everything a new Mac needs, in order, in one window.
struct SetupView: View {
    let session: HostSession
    let pair: () -> Void
    @State private var canSee = ScreenPermission.isOn
    @State private var canControl = InputInjector.isAllowed
    @State private var askedToSee = false
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @Environment(\.dismiss) private var dismiss

    private var isAllowed: Bool { canSee && canControl }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Set up Sanjaya").font(.title2.bold())
            step(
                1, "See this Mac's screen", "macOS calls this Screen & System Audio Recording. Sound is never recorded.",
                isDone: canSee, button: askedToSee ? "I Turned It On: Reopen" : "Allow…"
            ) {
                if askedToSee { return ScreenPermission.reopen() }
                ScreenPermission.ask()
                askedToSee = true
            }
            step(
                2, "Type and move the pointer", "macOS calls this Accessibility. Without it the phone can only watch.",
                isDone: canControl, button: "Allow…", action: InputPermission.ask)
            step(
                3, "Pair your iPhone or iPad", "Open Sanjaya there and scan the code this Mac shows.",
                isDone: !session.devices.isEmpty, button: "Show the Code…", action: pair)
                .disabled(!isAllowed)
            Toggle("Open Sanjaya when I log in", isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { _, isOn in
                    // The switch shows what macOS says, also when it refuses.
                    try? isOn ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    opensAtLogin = SMAppService.mainApp.status == .enabled
                }
            Label(
                "The picture goes straight to a device you paired, encrypted, and only while you use it there. "
                    + "There is no account and no server, and nothing is saved.",
                systemImage: "lock.fill")
                .foregroundStyle(.secondary)
            HStack {
                Text("Sanjaya lives in the menu bar.").foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).disabled(!isAllowed || session.devices.isEmpty)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 500)
        .task {
            while !Task.isCancelled {
                canSee = ScreenPermission.isOn
                canControl = InputInjector.isAllowed
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func step(
        _ number: Int, _ title: String, _ detail: String, isDone: Bool, button: String, action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "\(number).circle")
                .foregroundStyle(isDone ? .green : .secondary).font(.title2)
                .accessibilityLabel(isDone ? "Done" : "Step \(number)")
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
            }
            Spacer()
            if !isDone { Button(button, action: action) }
        }
    }
}
