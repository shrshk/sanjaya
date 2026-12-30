import AppKit
import ApplicationServices
import SanjayaProtocol
import SanjayaVideo
import os

/// Makes everything on the main display larger by switching it to one of its own smaller sizes, and puts the size and the
/// windows back afterwards. macOS undoes the size by itself if this app quits or crashes.
@MainActor
final class TextSizer {
    /// What the display was before the first change.
    private var original: (display: CGDirectDisplayID, mode: CGDisplayMode)?
    /// Windows that macOS moved to fit them on the smaller display.
    private var moved: [AXUIElement: (home: CGRect, placed: CGRect)] = [:]
    private var wanted = TextSize.normal
    private var work: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private let log = Logger(subsystem: "com.shrshk.sanjaya", category: "textsize")

    func set(_ size: TextSize) {
        ending?.cancel()
        wanted = size
        let previous = work
        // One change at a time. Only the newest wish counts.
        work = Task {
            await previous?.value
            if wanted == size { await change(to: size) }
        }
    }

    /// Back to normal after `delay`, unless a session asks for a size before that.
    func end(after delay: Duration) {
        ending?.cancel()
        ending = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { set(.normal) }
        }
    }

    func settled() async { await work?.value }

    private func change(to size: TextSize) async {
        let display = CGMainDisplayID()
        if original?.display != display {
            // Another display is the main one now, so nothing here applies to it.
            original = nil
            moved = [:]
        }
        guard let now = CGDisplayCopyDisplayMode(display) else { return }
        let normal = original?.mode ?? now
        guard let target = size == .normal ? normal : Self.mode(size, from: normal, on: display) else {
            log.info("this display has no larger text")
            return
        }
        guard target.ioDisplayModeID != now.ioDisplayModeID else { return }

        // A window that is still where macOS put it belongs where it was before that. Any other was put there by the user.
        let homes = await WindowFrames.all().reduce(into: [AXUIElement: CGRect]()) { homes, window in
            let old = moved[window.key]
            homes[window.key] = old?.placed == window.value ? old?.home : window.value
        }
        original = (display, normal)
        guard await apply(target, to: display) else { return }
        log.info("display is now \(target.width)x\(target.height)")
        // macOS moves the windows a little after the display has changed.
        try? await Task.sleep(for: .milliseconds(900))
        let placed = await WindowFrames.all()
        if size == .normal {
            original = nil
            moved = [:]
            await WindowFrames.put(homes.filter { placed[$0.key] != nil && placed[$0.key] != $0.value })
        } else {
            moved = placed.reduce(into: [:]) { moved, window in
                if let home = homes[window.key], home != window.value { moved[window.key] = (home, window.value) }
            }
        }
    }

    /// A display that is just waking refuses at first.
    private func apply(_ mode: CGDisplayMode, to display: CGDirectDisplayID) async -> Bool {
        for _ in 0..<3 {
            var changes: CGDisplayConfigRef?
            if CGBeginDisplayConfiguration(&changes) == .success {
                if CGConfigureDisplayWithDisplayMode(changes, display, mode, nil) == .success {
                    if CGCompleteDisplayConfiguration(changes, .forAppOnly) == .success { return true }
                } else {
                    CGCancelDisplayConfiguration(changes)
                }
            }
            try? await Task.sleep(for: .seconds(1))
        }
        log.error("the display refused its new size")
        return false
    }

    private static func mode(_ size: TextSize, from normal: CGDisplayMode, on display: CGDirectDisplayID) -> CGDisplayMode? {
        // Without this macOS leaves out the sharp ones.
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        let modes = (CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] ?? [])
            .filter { $0.isUsableForDesktopGUI() && $0.refreshRate == normal.refreshRate }
        return displaySize(withTextScaledBy: size == .large ? 1.15 : 1.44, from: DisplaySize(normal), in: modes.map(DisplaySize.init))
            .flatMap { size in modes.first { DisplaySize($0) == size } }
    }
}

private extension DisplaySize {
    init(_ mode: CGDisplayMode) {
        self.init(width: mode.width, height: mode.height, pixelWidth: mode.pixelWidth)
    }
}

/// Where the open windows are. Only those on the desktops in view can be asked. Never reads titles or contents.
enum WindowFrames {
    /// Apps answer these questions themselves, and a busy one can take long.
    private static let queue = DispatchQueue(label: "com.shrshk.sanjaya.windows", qos: .userInitiated)
    /// Accessibility elements may be used from any thread.
    private struct Frames: @unchecked Sendable { var frames: [AXUIElement: CGRect] = [:] }

    @MainActor static func all() async -> [AXUIElement: CGRect] {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map(\.processIdentifier)
        return await withCheckedContinuation { done in
            queue.async {
                var found = Frames()
                for app in apps {
                    let element = AXUIElementCreateApplication(app)
                    AXUIElementSetMessagingTimeout(element, 0.25)
                    for window in value(kAXWindowsAttribute, of: element) as? [AXUIElement] ?? [] {
                        AXUIElementSetMessagingTimeout(window, 0.25)
                        found.frames[window] = frame(of: window)
                    }
                }
                done.resume(returning: found)
            }
        }.frames
    }

    @MainActor static func put(_ frames: [AXUIElement: CGRect]) async {
        let wanted = Frames(frames: frames)
        await withCheckedContinuation { done in
            queue.async {
                for (window, frame) in wanted.frames {
                    // The place again at the end: a window that was too large for its place may have been pushed away.
                    set(window, kAXPositionAttribute, .cgPoint, frame.origin)
                    set(window, kAXSizeAttribute, .cgSize, frame.size)
                    set(window, kAXPositionAttribute, .cgPoint, frame.origin)
                }
                done.resume()
            }
        }
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        var frame = CGRect.zero
        guard let place = value(kAXPositionAttribute, of: window), CFGetTypeID(place) == AXValueGetTypeID(),
              let size = value(kAXSizeAttribute, of: window), CFGetTypeID(size) == AXValueGetTypeID(),
              AXValueGetValue(place as! AXValue, .cgPoint, &frame.origin), AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
        else { return nil }
        return frame
    }

    private static func set<T: BitwiseCopyable>(_ window: AXUIElement, _ name: String, _ type: AXValueType, _ new: T) {
        var new = new
        if let value = AXValueCreate(type, &new) { AXUIElementSetAttributeValue(window, name as CFString, value) }
    }

    private static func value(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
