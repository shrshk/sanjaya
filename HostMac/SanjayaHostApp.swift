import SwiftUI

@main
enum Main {
    static func main() {
        if CrashGuard.isWatcher { CrashGuard.watch() }
        #if DEBUG
        if let mode = CodecSpike.requestedMode { CodecSpike.run(mode) }
        #endif
        SanjayaHostApp.main()
    }
}

struct SanjayaHostApp: App {
    @NSApplicationDelegateAdaptor private var delegate: HostDelegate

    var body: some Scene {
        MenuBarExtra("Sanjaya", systemImage: delegate.host.session.current == nil ? "rectangle.on.rectangle" : "eye.fill") {
            HostMenu(host: delegate.host)
        }
    }
}

@MainActor
final class HostDelegate: NSObject, NSApplicationDelegate {
    let host = HostApp()

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if CommandLine.arguments.contains("--loopback-check") {
            LoopbackCheck.run(host)
            return
        }
        if CommandLine.arguments.contains("--setup-pictures") { return SetupPictures.run(host.session) }
        if CommandLine.arguments.contains("--text-size-check") { return TextSizeCheck.run() }
        if CommandLine.arguments.contains("--input-check") { return InputCheck.run() }
        if CommandLine.arguments.contains("--request-check") { return RequestCheck.run() }
        #endif
        CrashGuard.start()
        host.session.start()
        #if DEBUG
        if CommandLine.arguments.contains("--print-pairing") { PairingCheck.run(host.session) }
        #endif
        if !ScreenPermission.isOn || !InputInjector.isAllowed || host.session.devices.isEmpty { host.showSetup() }
    }

    func applicationWillTerminate(_ notification: Notification) { CrashGuard.leave() }
}

/// What the menu and the windows share.
@MainActor
final class HostApp {
    let stream: ScreenStream
    let session: HostSession
    private var setupWindow: NSWindow?
    private var pairingWindow: NSWindow?
    #if DEBUG
    private(set) var loopback: LoopbackWindow?
    #endif

    init() {
        stream = ScreenStream()
        session = HostSession(stream: stream)
    }

    func showSetup() {
        setupWindow?.close()
        setupWindow = show(SetupWizard(session: session, step: SetupWizard.firstStep(session)), title: "Set Up Sanjaya")
    }

    func showPairing() {
        pairingWindow?.close()
        pairingWindow = show(PairingView(session: session), title: "Pair a Phone")
    }

    private func show(_ view: some View, title: String) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
        return window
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
    let host: HostApp

    var body: some View {
        Text(status)
        Divider()
        if host.session.current != nil { Button("Disconnect") { host.session.disconnect() } }
        if host.stream.state == .needsPermission || !ScreenPermission.isOn || !InputInjector.isAllowed {
            Button("Finish Setting Up…") { host.showSetup() }
        } else {
            Button("Setup…") { host.showSetup() }
        }
        Button("Pair a Phone…") { host.showPairing() }
        VoiceMenu(session: host.session)
        if !host.session.devices.isEmpty {
            Menu("Paired Devices") {
                ForEach(host.session.devices) { device in
                    Menu(device.name) {
                        Text(device.key.short)
                        Button("Remove", role: .destructive) { host.session.forget(device) }
                    }
                }
            }
        }
        Divider()
        #if DEBUG
        Button("Show Test Window") { host.showLoopback() }
        #endif
        Button("Quit Sanjaya Host") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    private var status: String {
        if let problem = host.session.problem { return problem }
        guard let device = host.session.current else { return "No phone connected" }
        return switch host.stream.state {
        case .stopped: "\(device.name) is connected"
        case .starting: "Starting…"
        case .streaming(let width, let height): "\(device.name) sees this screen (\(width) × \(height))"
        case .displayAsleep: "Waiting for the display to wake"
        case .retrying: "Trying to capture again…"
        case .needsPermission: "Screen Recording is off"
        }
    }
}
