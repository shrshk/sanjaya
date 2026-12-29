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

enum InputPermission {
    @MainActor static func ask() {
        // The value of kAXTrustedCheckOptionPrompt, which Swift 6 does not let us read.
        if AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) { return }
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

struct PermissionView: View {
    @State private var canSee = ScreenPermission.isOn
    @State private var canControl = InputInjector.isAllowed
    @State private var askedToSee = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Sanjaya needs two permissions").font(.title2.bold())
            step(
                "See this Mac's screen", "macOS calls this Screen & System Audio Recording. Sound is never recorded.",
                isOn: canSee, button: askedToSee ? "I Turned It On: Reopen" : "Allow…"
            ) {
                if askedToSee { return ScreenPermission.reopen() }
                ScreenPermission.ask()
                askedToSee = true
            }
            step(
                "Type and move the pointer", "macOS calls this Accessibility. Without it the phone can only watch.",
                isOn: canControl, button: "Allow…", action: InputPermission.ask)
            Text("The picture goes only to a phone or iPad you have paired, and only while you use it there. Nothing is saved.")
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).disabled(!canSee || !canControl)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 480)
        .task {
            while !Task.isCancelled {
                canSee = ScreenPermission.isOn
                canControl = InputInjector.isAllowed
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func step(
        _ title: String, _ detail: String, isOn: Bool, button: String, action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle").foregroundStyle(isOn ? .green : .secondary).font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
            }
            Spacer()
            if !isOn { Button(button, action: action) }
        }
    }
}
