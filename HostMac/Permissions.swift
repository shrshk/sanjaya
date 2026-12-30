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
