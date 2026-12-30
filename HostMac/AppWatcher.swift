import AppKit
import SanjayaProtocol
import SanjayaTransport

/// Tells the phone which apps are open and brings one forward when asked.
@MainActor
final class AppWatcher {
    private let link: Link
    private var observers: [NSObjectProtocol] = []
    private var sent: [OpenApp] = []
    private var withIcon: Set<Int32> = []

    init(_ link: Link) {
        self.link = link
        let names = [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
        ]
        observers = names.map {
            NSWorkspace.shared.notificationCenter.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            }
        }
        look()
    }

    func stop() { observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver) }

    private func look() {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }
        let apps = running.map { OpenApp(id: $0.processIdentifier, name: $0.localizedName ?? "", isFront: $0.processIdentifier == front) }
        guard apps != sent else { return }
        sent = apps
        link.send(.apps(apps))
        withIcon.formIntersection(apps.map(\.id))
        for app in running where withIcon.insert(app.processIdentifier).inserted {
            if let png = app.icon.flatMap(png) { link.send(.appIcon(app: app.processIdentifier, png: png)) }
        }
    }

    static func bringForward(_ id: Int32) {
        guard let app = NSRunningApplication(processIdentifier: id), app.activationPolicy == .regular else { return }
        guard let url = app.bundleURL else {
            app.activate()
            return
        }
        // Like a click in the Dock: it also opens a window again when none is left. `activate` alone may be refused,
        // because this app is not in front itself.
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func showAll() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.apps.launcher") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func png(_ icon: NSImage) -> Data? {
        let side = 96
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        guard let png = bitmap.representation(using: .png, properties: [:]), png.count <= 60_000 else { return nil }
        return png
    }
}
