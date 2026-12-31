import CoreGraphics
import SanjayaProtocol

/// A pretend Mac for trying the app without one. It takes the messages a Mac would and says what a Mac would answer. Somebody
/// else draws it. Nothing in it is sent or kept.
public struct DemoMac: Equatable, Sendable {
    public struct Window: Equatable, Sendable, Identifiable {
        public let id: Int32
        public let name: String
        public var frame: CGRect
        public var desktop: Int
    }

    public static let guide: Int32 = 1, notes: Int32 = 2, clock: Int32 = 3
    public static let size = CGSize(width: 1024, height: 666)
    public static let desktops = 2
    public static let menuBar: CGFloat = 26, titleBar: CGFloat = 30
    /// How far the guide scrolls.
    public static let guideScrolls: CGFloat = 420
    public static let everyApp = [
        Window(id: guide, name: "Guide", frame: CGRect(x: 40, y: 56, width: 500, height: 540), desktop: 0),
        Window(id: notes, name: "Notes", frame: CGRect(x: 580, y: 110, width: 400, height: 380), desktop: 0),
        Window(id: clock, name: "Clock", frame: CGRect(x: 312, y: 160, width: 400, height: 320), desktop: 1),
    ]

    /// From back to front.
    public private(set) var windows = [everyApp[2], everyApp[1], everyApp[0]]
    public private(set) var desktop = 0
    public private(set) var pointer = CGPoint(x: 512, y: 333)
    public private(set) var note = ""
    public private(set) var isTyping = false
    public private(set) var scrolled: CGFloat = 0
    public private(set) var showsAllApps = false
    private var moves: UInt32 = 0
    private var held: Set<UInt16> = []
    private var dragged: Int32?

    public init() {}

    public var front: Window? { windows.last { $0.desktop == desktop } }
    /// What the phone is told when it connects.
    public var greeting: [Message] { [apps, place] }

    public static func allAppsFrame(_ index: Int) -> CGRect {
        CGRect(x: size.width / 2 - 210 + CGFloat(index) * 150, y: size.height / 2 - 70, width: 120, height: 140)
    }

    public static func closeButton(_ window: Window) -> CGRect {
        CGRect(x: window.frame.minX + 6, y: window.frame.minY + 3, width: 24, height: 24)
    }

    public mutating func take(_ message: Message) -> [Message] {
        let before = apps
        var answers: [Message] = []
        switch message {
        case .pointerMove(let dx, let dy):
            moves &+= 1
            move(to: CGPoint(x: pointer.x + CGFloat(dx), y: pointer.y + CGFloat(dy)))
            answers.append(place)
        case .pointerTo(let x, let y):
            moves &+= 1
            move(to: CGPoint(x: CGFloat(x) * Self.size.width, y: CGFloat(y) * Self.size.height))
            answers.append(place)
        case .button(.left, isDown: true, _): if press() { answers.append(.textFocused) }
        case .button(.left, isDown: false, _): dragged = nil
        case .scroll(_, let dy, _):
            // The window under the pointer scrolls, also when it is not in front.
            if !showsAllApps, window(at: pointer)?.id == Self.guide { scrolled = min(max(scrolled - CGFloat(dy), 0), Self.guideScrolls) }
        case .text(let text): type(text)
        case .key(let usage, let state): key(usage, state)
        case .bringForward(let app): bringForward(app)
        case .showAllApps: showsAllApps.toggle()
        default: break
        }
        if apps != before { answers.append(apps) }
        return answers
    }

    private var place: Message {
        .cursorPlace(CursorPlace(
            x: Float(pointer.x), y: Float(pointer.y), displayWidth: Float(Self.size.width), displayHeight: Float(Self.size.height), moves: moves))
    }

    private var apps: Message {
        .apps(Self.everyApp.filter { app in windows.contains { $0.id == app.id } }.map { OpenApp(id: $0.id, name: $0.name, isFront: $0.id == front?.id) })
    }

    private func window(at spot: CGPoint) -> Window? { windows.last { $0.desktop == desktop && $0.frame.contains(spot) } }

    private mutating func move(to spot: CGPoint) {
        let old = pointer
        pointer = CGPoint(x: min(max(spot.x, 0), Self.size.width - 1), y: min(max(spot.y, 0), Self.size.height - 1))
        guard let at = windows.firstIndex(where: { $0.id == dragged }) else { return }
        windows[at].frame.origin.x += pointer.x - old.x
        // Its title stays within reach.
        windows[at].frame.origin.y = min(max(windows[at].frame.minY + pointer.y - old.y, Self.menuBar), Self.size.height - Self.titleBar)
    }

    /// True when a text field got the click.
    private mutating func press() -> Bool {
        if showsAllApps {
            showsAllApps = false
            if let at = Self.everyApp.indices.first(where: { Self.allAppsFrame($0).contains(pointer) }) { bringForward(Self.everyApp[at].id) }
            return false
        }
        isTyping = false
        guard let hit = window(at: pointer) else { return false }
        if Self.closeButton(hit).contains(pointer) {
            close(hit.id)
            return false
        }
        bringForward(hit.id)
        if pointer.y < hit.frame.minY + Self.titleBar {
            dragged = hit.id
            return false
        }
        isTyping = hit.id == Self.notes
        return isTyping
    }

    private mutating func bringForward(_ app: Int32) {
        guard let window = windows.first(where: { $0.id == app }) ?? Self.everyApp.first(where: { $0.id == app }) else { return }
        windows.removeAll { $0.id == app }
        windows.append(window)
        desktop = window.desktop
        showsAllApps = false
        if app != Self.notes { isTyping = false }
    }

    private mutating func close(_ app: Int32) {
        windows.removeAll { $0.id == app }
        if app == Self.notes { isTyping = false }
    }

    private mutating func type(_ text: String) {
        if isTyping { note = String((note + text).suffix(1000)) }
    }

    private mutating func key(_ usage: UInt16, _ state: KeyState) {
        guard state != .up else {
            held.remove(usage)
            return
        }
        if usage >= 0xE0 {
            held.insert(usage)
            return
        }
        let isShifted = held.contains(0xE1) || held.contains(0xE5)
        if held.contains(0xE0) || held.contains(0xE4) {
            switch usage {
            case 0x4F: (desktop, isTyping) = (min(desktop + 1, Self.desktops - 1), false)
            case 0x50: (desktop, isTyping) = (max(desktop - 1, 0), false)
            case 0x52: showsAllApps.toggle()
            default: break
            }
        } else if held.contains(0xE3) || held.contains(0xE7) {
            // Q or W.
            if [0x14, 0x1A].contains(usage), let front { close(front.id) }
        } else if usage == 0x29 {
            showsAllApps = false
        } else if usage == 0x2A {
            if isTyping, !note.isEmpty { note.removeLast() }
        } else if let letter = Self.letter(usage, isShifted) {
            type(String(letter))
        }
    }

    /// The keys of a US keyboard.
    private static func letter(_ usage: UInt16, _ isShifted: Bool) -> Character? {
        let plain = Array("abcdefghijklmnopqrstuvwxyz1234567890\n\0\0\t -=[]\\\0;'`,./")
        let shifted = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ!@#$%^&*()\n\0\0\t _+{}|\0:\"~<>?")
        guard usage >= 4, Int(usage) - 4 < plain.count else { return nil }
        let letter = (isShifted ? shifted : plain)[Int(usage) - 4]
        return letter == "\0" ? nil : letter
    }
}
