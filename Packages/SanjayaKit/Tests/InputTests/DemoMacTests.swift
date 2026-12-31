import CoreGraphics
import SanjayaProtocol
import Testing
@testable import SanjayaInput

private func click(_ mac: inout DemoMac, _ spot: CGPoint) -> [Message] {
    _ = mac.take(.pointerTo(x: Float(spot.x / DemoMac.size.width), y: Float(spot.y / DemoMac.size.height)))
    let answers = mac.take(.button(.left, isDown: true, clicks: 1))
    return answers + mac.take(.button(.left, isDown: false, clicks: 1))
}

private func press(_ mac: inout DemoMac, _ usages: UInt16...) {
    for usage in usages { _ = mac.take(.key(usage: usage, state: .down)) }
    for usage in usages.reversed() { _ = mac.take(.key(usage: usage, state: .up)) }
}

private let inNotes = CGPoint(x: 780, y: 300)

@Test func demoPointerStaysOnTheScreenAndCountsMoves() {
    var mac = DemoMac()
    _ = mac.take(.pointerMove(dx: 5, dy: 5))
    guard case .cursorPlace(let place)? = mac.take(.pointerMove(dx: -5000, dy: 5000)).first else { return #expect(Bool(false)) }
    #expect(place.x == 0 && place.y == 665 && place.moves == 2)
}

@Test func demoNotesTakeWhatIsTyped() {
    var mac = DemoMac()
    press(&mac, 0x04)
    #expect(mac.note.isEmpty, "nothing has the focus yet")
    #expect(click(&mac, inNotes).contains(.textFocused))
    #expect(mac.front?.id == DemoMac.notes)
    press(&mac, 0xE1, 0x0B)
    press(&mac, 0x0C)
    press(&mac, 0xE1, 0x1E)
    press(&mac, 0x28)
    _ = mac.take(.text("नमस्ते"))
    #expect(mac.note == "Hi!\nनमस्ते")
    press(&mac, 0x2A)
    #expect(mac.note.count == "Hi!\nनमस्ते".count - 1)
}

@Test func demoAppsCloseAndComeBack() {
    var mac = DemoMac()
    _ = click(&mac, inNotes)
    press(&mac, 0xE3, 0x14)
    #expect(!mac.windows.contains { $0.id == DemoMac.notes } && mac.front?.id == DemoMac.guide && !mac.isTyping)
    _ = mac.take(.showAllApps)
    let answers = click(&mac, CGPoint(x: DemoMac.allAppsFrame(1).midX, y: DemoMac.allAppsFrame(1).midY))
    #expect(mac.front?.id == DemoMac.notes && !mac.showsAllApps)
    #expect(answers.contains { if case .apps(let apps) = $0 { apps.first(where: \.isFront)?.name == "Notes" } else { false } })
}

@Test func demoDesktopsAndTheAppBar() {
    var mac = DemoMac()
    press(&mac, 0xE0, 0x50)
    #expect(mac.desktop == 0)
    press(&mac, 0xE0, 0x4F)
    #expect(mac.desktop == 1 && mac.front?.id == DemoMac.clock)
    _ = mac.take(.bringForward(app: DemoMac.guide))
    #expect(mac.desktop == 0 && mac.front?.id == DemoMac.guide)
}

@Test func demoWindowsMoveAndTheGuideScrolls() {
    var mac = DemoMac()
    _ = mac.take(.pointerTo(x: 200 / 1024, y: 70 / 666))
    _ = mac.take(.scroll(dx: 0, dy: -100, phase: .changed))
    #expect(mac.scrolled == 100)
    _ = mac.take(.scroll(dx: 0, dy: -9000, phase: .changed))
    #expect(mac.scrolled == DemoMac.guideScrolls)
    _ = mac.take(.button(.left, isDown: true, clicks: 1))
    _ = mac.take(.pointerMove(dx: 30, dy: -500))
    _ = mac.take(.button(.left, isDown: false, clicks: 1))
    _ = mac.take(.pointerMove(dx: 30, dy: 30))
    #expect(mac.front?.frame.origin == CGPoint(x: 70, y: DemoMac.menuBar))
}
