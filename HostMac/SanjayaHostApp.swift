import SwiftUI

@main
enum Main {
    static func main() {
        #if DEBUG
        if let mode = CodecSpike.requestedMode { CodecSpike.run(mode) }
        #endif
        SanjayaHostApp.main()
    }
}

struct SanjayaHostApp: App {
    @NSApplicationDelegateAdaptor private var delegate: HostDelegate

    var body: some Scene {
        MenuBarExtra("Sanjaya", systemImage: "rectangle.on.rectangle") {
            HostMenu(host: delegate.host)
        }
    }
}

@MainActor
final class HostDelegate: NSObject, NSApplicationDelegate {
    let host = Host()

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if CommandLine.arguments.contains("--loopback-check") {
            LoopbackCheck.run(host)
            return
        }
        #endif
        if !ScreenPermission.isOn { host.showPermission() }
    }
}

/// What the menu and the windows share.
@MainActor
final class Host {
    let stream = ScreenStream()
    private var permissionWindow: NSWindow?
    #if DEBUG
    private(set) var loopback: LoopbackWindow?
    #endif

    func showPermission() {
        let window = permissionWindow ?? {
            let window = NSWindow(contentViewController: NSHostingController(rootView: PermissionView()))
            window.title = "Sanjaya Host"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            return window
        }()
        permissionWindow = window
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    #if DEBUG
    func showLoopback() {
        if loopback == nil {
            loopback = LoopbackWindow(stream: stream) { [weak self] in self?.loopback = nil }
        }
        loopback?.show()
    }
    #endif
}

struct HostMenu: View {
    let host: Host

    var body: some View {
        Text(status)
        Divider()
        if host.stream.state == .needsPermission || !ScreenPermission.isOn {
            Button("Allow Screen Recording…") { host.showPermission() }
        }
        #if DEBUG
        Button("Show Test Window") { host.showLoopback() }
        #endif
        Button("Quit Sanjaya Host") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var status: String {
        switch host.stream.state {
        case .stopped: "Not capturing"
        case .starting: "Starting…"
        case .streaming(let width, let height): "Capturing \(width) × \(height)"
        case .displayAsleep: "Waiting for the display to wake"
        case .retrying: "Trying to capture again…"
        case .needsPermission: "Screen Recording is off"
        }
    }
}
