import SwiftUI

enum ScreenPermission {
    static var isOn: Bool { CGPreflightScreenCaptureAccess() }

    @MainActor static func ask() {
        // The first time, macOS shows its own question. After that only System Settings can change the answer.
        if CGRequestScreenCaptureAccess() { return }
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    /// macOS gives a running app the permission only after it starts again.
    @MainActor static func reopen() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if error == nil { Task { @MainActor in NSApplication.shared.terminate(nil) } }
        }
    }
}

struct PermissionView: View {
    @State private var isOn = ScreenPermission.isOn
    @State private var asked = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Let Sanjaya see this Mac's screen", systemImage: "rectangle.dashed.badge.record")
                .font(.title2.bold())
            Text("Your phone shows this Mac's screen, so Sanjaya Host has to be allowed to record it. macOS calls this Screen & System Audio Recording.")
            Text("The picture goes only to your own phone or iPad, and only while you use it there. Nothing is saved, and sound is never recorded.")
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                if isOn {
                    Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                } else {
                    if asked { Button("I turned it on: reopen") { ScreenPermission.reopen() } }
                    Button("Allow Screen Recording…") {
                        ScreenPermission.ask()
                        asked = true
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 460)
        .task {
            while !Task.isCancelled {
                isOn = ScreenPermission.isOn
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
