import AppKit
import SanjayaTransport

/// How far the phone may be from this Mac.
enum Reach: String {
    case home, anywhere
    private static let key = "reach"

    /// Nil until the user has chosen.
    static var chosen: Reach? {
        get { UserDefaults.standard.string(forKey: key).flatMap(Reach.init) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: key) }
    }

    /// What the phone is told. With home only it never learns the Tailscale address.
    static var addresses: [String] { LocalAddresses.all(withTailscale: chosen != .home) }
}

/// Only looks at whether Tailscale is there and connected. Signing in happens in Tailscale's own app.
enum Tailscale {
    enum State { case missing, off, on }

    @MainActor static var state: State {
        // The address also shows a Tailscale without an app, from the command line.
        if LocalAddresses.all().contains(where: LocalAddresses.isTailscale) { return .on }
        return app == nil ? .missing : .off
    }

    @MainActor private static var app: URL? {
        ["io.tailscale.ipn.macsys", "io.tailscale.ipn.macos"].lazy
            .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }

    @MainActor static func open() {
        if let app {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(URL(string: "https://tailscale.com/download/mac")!)
        }
    }

    static let phoneApp = "https://apps.apple.com/app/tailscale/id1470499037"
}
