#if DEBUG
import AppKit
import SanjayaInput
import SanjayaProtocol

/// `--input-check` opens a small window, sends it the messages a phone would, and compares what arrived. Takes about 5 s and
/// needs Accessibility. The window has to stay in front, so nobody should be using the Mac. It only types into itself.
@MainActor
enum InputCheck {
    static func run() {
        Task {
            var lines: [String] = []
            func check(_ name: String, _ isRight: Bool) { lines.append("\(isRight ? "pass" : "FAIL") \(name)") }
            @MainActor func finish() {
                let file = FileManager.default.temporaryDirectory.appending(path: "input-check.txt")
                try? Data((lines + ["done"]).joined(separator: "\n").utf8).write(to: file, options: .atomic)
                NSApplication.shared.terminate(nil)
            }
            guard InputInjector.isAllowed else {
                lines.append("FAIL Accessibility is off")
                return finish()
            }
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 500, height: 260), styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "Sanjaya input check"
            window.isReleasedWhenClosed = false
            window.level = .floating
            let text = NSTextView(frame: window.contentView!.bounds)
            text.isAutomaticTextReplacementEnabled = false
            text.isAutomaticSpellingCorrectionEnabled = false
            text.isAutomaticTextCompletionEnabled = false
            window.contentView!.addSubview(text)
            window.center()
            NSApplication.shared.activate()
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(text)

            var seen: [NSEvent] = []
            let monitor = NSEvent.addLocalMonitorForEvents(matching: [
                .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .scrollWheel, .mouseMoved,
            ]) { event in
                seen.append(event)
                // The right click would open a menu that waits for an answer.
                return event.type == .rightMouseDown ? nil : event
            }
            let injector = InputInjector()
            func send(_ messages: Message...) async {
                messages.forEach(injector.take)
                try? await Task.sleep(for: .milliseconds(150))
            }
            func tap(_ usage: UInt16) async { await send(.key(usage: usage, state: .down), .key(usage: usage, state: .up)) }
            try? await Task.sleep(for: .milliseconds(600))
            guard window.isKeyWindow, NSApplication.shared.isActive else {
                lines.append("FAIL the window could not come to the front (is the Mac locked?)")
                return finish()
            }
            let shift: UInt16 = 0xE1, command: UInt16 = 0xE3

            await tap(0x04)
            await send(.key(usage: shift, state: .down))
            await tap(0x05)
            await tap(0x1E)
            await send(.key(usage: shift, state: .up))
            await send(.key(usage: 0x06, state: .down), .key(usage: 0x06, state: .repeated), .key(usage: 0x06, state: .up))
            check("letters, shift and repeat", text.string == "aB!cc")
            await tap(0x2A)
            await tap(0x50)
            await tap(0x07)
            check("delete and arrow", text.string == "aB!dc")
            text.string = ""
            let words = "naïve 你好 👩‍💻 " + String(repeating: "long ", count: 12)
            await send(.text(words))
            check("text with accents and emoji", text.string == words)
            await send(.key(usage: command, state: .down))
            await tap(0x04)
            await send(.key(usage: command, state: .up))
            check("command A", text.selectedRange().length == (words as NSString).length)

            // The middle of the window, as a share of the screen from its top left.
            let screen = NSScreen.screens[0].frame
            let middle = CGPoint(x: window.frame.midX / screen.width, y: 1 - window.frame.midY / screen.height)
            await send(.pointerTo(x: Float(middle.x), y: Float(middle.y)))
            let start = NSEvent.mouseLocation
            check("pointer to a place", abs(start.x - window.frame.midX) < 3 && abs(start.y - window.frame.midY) < 3)
            await send(.pointerMove(dx: 30, dy: 0), .pointerMove(dx: 10, dy: 20))
            let end = NSEvent.mouseLocation
            check("pointer moves add up", abs(end.x - start.x - 40) < 2 && abs(end.y - start.y + 20) < 2)
            seen = []
            for count: UInt8 in [1, 2] {
                await send(.button(.left, isDown: true, clicks: count), .button(.left, isDown: false, clicks: count))
            }
            check("double click", seen.filter { $0.type == .leftMouseDown }.map(\.clickCount) == [1, 2])
            await send(.button(.right, isDown: true, clicks: 1), .button(.right, isDown: false, clicks: 1))
            check("right click", seen.contains { $0.type == .rightMouseDown })
            await send(
                .scroll(dx: 0, dy: 0, phase: .began), .scroll(dx: 0, dy: -7.5, phase: .changed), .scroll(dx: 0, dy: -7.5, phase: .changed),
                .scroll(dx: 0, dy: 0, phase: .ended))
            let scrolls = seen.filter { $0.type == .scrollWheel }
            check("scroll", scrolls.reduce(0) { $0 + $1.scrollingDeltaY } == -15 && scrolls.last?.phase == .ended)

            await send(.key(usage: command, state: .down), .button(.left, isDown: true, clicks: 1))
            injector.releaseAll()
            try? await Task.sleep(for: .milliseconds(150))
            check(
                "nothing stays pressed when a session ends",
                NSEvent.pressedMouseButtons == 0
                    && !CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand))
            if let monitor { NSEvent.removeMonitor(monitor) }
            finish()
        }
    }
}
#endif
