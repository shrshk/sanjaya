import AppKit
import CoreGraphics
import IOKit.hidsystem
import SanjayaInput
import SanjayaProtocol
import os

/// Turns messages from the phone into real key presses, pointer moves, clicks and scrolls. Nothing here may be logged.
/// Only used on the connection's queue.
final class InputInjector: @unchecked Sendable {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    private let source = CGEventSource(stateID: .combinedSessionState)
    private var keysDown: Set<UInt16> = []
    private var buttonsDown: Set<MouseButton> = []
    private var pointer = CGPoint.zero
    private var pointerMoved = 0.0
    private var clicks: Int64 = 1
    private var scrollRest = CGSize.zero
    private var isScrolling = false
    private let coasting = Coasting()

    /// Where the pointer is and how many moves of this session that includes. From any thread.
    struct Place { var point = CGPoint.zero, moves = UInt32(0), time = 0.0 }
    private let shared = OSAllocatedUnfairLock(initialState: Place())
    var place: Place { shared.withLock { $0 } }

    func take(_ message: Message) {
        switch message {
        case .key(let usage, let state): key(usage, state)
        case .pointerMove(let dx, let dy): move(by: CGSize(width: Double(dx), height: Double(dy)))
        case .pointerTo(let x, let y):
            let screen = CGDisplayBounds(CGMainDisplayID())
            move(to: CGPoint(x: screen.minX + Double(x) * screen.width, y: screen.minY + Double(y) * screen.height))
        case .button(let button, let isDown, let count): press(button, isDown, count)
        case .scroll(let dx, let dy, let phase): scroll(Double(dx), Double(dy), phase)
        case .text(let text): type(text)
        default: break
        }
    }

    /// Called whenever a session ends, so nothing stays pressed on the Mac.
    func releaseAll() {
        shared.withLock { $0 = Place() }
        coasting.stop()
        for button in buttonsDown { press(button, false, 1) }
        // Plain keys first: letting go of command before the letter could type it.
        for usage in keysDown.sorted(by: { !isModifier($0) && isModifier($1) }) { key(usage, .up) }
    }

    // MARK: Keys

    private static let flags: [UInt16: CGEventFlags] = [
        0xE0: .maskControl, 0xE4: .maskControl, 0xE1: .maskShift, 0xE5: .maskShift, 0xE2: .maskAlternate, 0xE6: .maskAlternate,
        0xE3: .maskCommand, 0xE7: .maskCommand, Usage.fn: .maskSecondaryFn,
    ]

    private func isModifier(_ usage: UInt16) -> Bool { Self.flags[usage] != nil }

    private var modifiers: CGEventFlags {
        var flags = keysDown.reduce(into: CGEventFlags()) { $0.formUnion(Self.flags[$1] ?? []) }
        if CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift) { flags.insert(.maskAlphaShift) }
        return flags
    }

    private func key(_ usage: UInt16, _ state: KeyState) {
        if usage == Usage.capsLock {
            if state == .down { toggleCapsLock() }
            return
        }
        guard let code = MacKeyCodes.code(for: usage) else { return }
        if state == .up {
            guard keysDown.remove(usage) != nil else { return }
        } else {
            keysDown.insert(usage)
        }
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: state != .up) else { return }
        var flags = modifiers
        if isModifier(usage) {
            event.type = .flagsChanged
        } else if (0x4F...0x52).contains(usage) {
            // What a real keyboard says for arrows. Some shortcuts look for it.
            flags.formUnion([.maskNumericPad, .maskSecondaryFn])
        } else if (0x3A...0x45).contains(usage) || (0x4A...0x4E).contains(usage) {
            flags.insert(.maskSecondaryFn)
        }
        event.flags = flags
        if state == .repeated { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        event.post(tap: .cghidEventTap)
    }

    /// A caps lock key event does not switch it, so this asks the keyboard driver.
    private func toggleCapsLock() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connection) == KERN_SUCCESS else { return }
        defer { IOServiceClose(connection) }
        var isOn = false
        guard IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState), &isOn) == KERN_SUCCESS else { return }
        IOHIDSetModifierLockState(connection, Int32(kIOHIDCapsLockState), !isOn)
    }

    private func type(_ text: String) {
        for event in Self.events(typing: text, source) { event.post(tap: .cghidEventTap) }
    }

    static func events(typing text: String, _ source: CGEventSource?) -> [CGEvent] {
        var events: [CGEvent] = []
        // One event carries only a short string. Never cut inside a character.
        var chunk: [UInt16] = []
        func send() {
            guard !chunk.isEmpty else { return }
            for isDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown) else { continue }
                event.flags = []
                event.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                events.append(event)
            }
            chunk = []
        }
        for character in text {
            let units = Array(String(character).utf16)
            if chunk.count + units.count > 20 { send() }
            chunk += units
        }
        send()
        return events
    }

    // MARK: Pointer

    private func move(by distance: CGSize) {
        // Posted moves land a little later, so asking the system each time would lose some of them. After a pause the
        // system is right again: someone may have used the Mac's own trackpad.
        if CACurrentMediaTime() - pointerMoved > 0.2, let now = CGEvent(source: nil)?.location { pointer = now }
        move(to: CGPoint(x: pointer.x + distance.width, y: pointer.y + distance.height))
    }

    private func move(to point: CGPoint) {
        let screen = CGDisplayBounds(CGMainDisplayID())
        let next = CGPoint(
            x: min(max(point.x, screen.minX), screen.maxX - 1), y: min(max(point.y, screen.minY), screen.maxY - 1))
        let type: CGEventType =
            buttonsDown.contains(.left) ? .leftMouseDragged
            : buttonsDown.contains(.right) ? .rightMouseDragged : buttonsDown.isEmpty ? .mouseMoved : .otherMouseDragged
        let button: CGMouseButton = buttonsDown.contains(.left) || buttonsDown.isEmpty ? .left : buttonsDown.contains(.right) ? .right : .center
        shared.withLock { $0 = Place(point: next, moves: $0.moves &+ 1, time: CACurrentMediaTime()) }
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: next, mouseButton: button) else { return }
        event.setDoubleValueField(.mouseEventDeltaX, value: point.x - pointer.x)
        event.setDoubleValueField(.mouseEventDeltaY, value: point.y - pointer.y)
        event.flags = modifiers
        event.post(tap: .cghidEventTap)
        pointer = next
        pointerMoved = CACurrentMediaTime()
    }

    private func press(_ button: MouseButton, _ isDown: Bool, _ count: UInt8) {
        if isDown {
            buttonsDown.insert(button)
            clicks = Int64(max(count, 1))
        } else {
            guard buttonsDown.remove(button) != nil else { return }
        }
        let type: CGEventType = switch button {
        case .left: isDown ? .leftMouseDown : .leftMouseUp
        case .right: isDown ? .rightMouseDown : .rightMouseUp
        case .middle: isDown ? .otherMouseDown : .otherMouseUp
        }
        let which: CGMouseButton = switch button {
        case .left: .left
        case .right: .right
        case .middle: .center
        }
        if CACurrentMediaTime() - pointerMoved > 0.2, let now = CGEvent(source: nil)?.location { pointer = now }
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: pointer, mouseButton: which)
        else { return }
        event.setIntegerValueField(.mouseEventClickState, value: clicks)
        event.flags = modifiers
        event.post(tap: .cghidEventTap)
    }

    private func scroll(_ dx: Double, _ dy: Double, _ phase: ScrollPhase) {
        // The event takes whole points. What is left over goes into the next one.
        if phase != .changed { coasting.stop() }
        if phase == .ended || phase == .cancelled {
            if isScrolling { postScroll(0, 0, phase) }
            // The speed the fingers had. The page rolls on from there.
            if isScrolling, phase == .ended { coasting.start(dx, dy) }
            isScrolling = false
            return
        }
        isScrolling = true
        scrollRest = phase == .began ? .zero : CGSize(width: scrollRest.width + dx, height: scrollRest.height + dy)
        let x = scrollRest.width.rounded(.towardZero), y = scrollRest.height.rounded(.towardZero)
        scrollRest = CGSize(width: scrollRest.width - x, height: scrollRest.height - y)
        if phase == .changed, x == 0, y == 0 { return }
        postScroll(x, y, phase)
    }

    private func postScroll(_ x: CGFloat, _ y: CGFloat, _ phase: ScrollPhase) {
        guard let event = CGEvent(
            scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(clamping: Int(y.inRange)),
            wheel2: Int32(clamping: Int(x.inRange)), wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        let value: CGScrollPhase = switch phase {
        case .began: .began
        case .changed: .changed
        case .ended: .ended
        case .cancelled: .cancelled
        }
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(value.rawValue))
        event.flags = modifiers
        event.post(tap: .cghidEventTap)
    }
}

private extension CGFloat {
    /// Numbers from the network can be huge, and turning those into an integer would crash.
    var inRange: CGFloat { Swift.min(Swift.max(self, -10_000), 10_000) }
}
