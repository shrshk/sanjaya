import CoreGraphics
@testable import SanjayaInput
import SanjayaProtocol
import Testing

private let layout = KeyboardLayout(size: CGSize(width: 750, height: 330))
private func key(_ usage: UInt16) -> KeyboardLayout.Placed { layout.keys.first { $0.key.usage == usage }! }
private func middle(_ usage: UInt16) -> CGPoint { CGPoint(x: key(usage).frame.midX, y: key(usage).frame.midY) }
private let a: UInt16 = 0x04, s: UInt16 = 0x16, p: UInt16 = 0x13, command: UInt16 = 0xE3, delete: UInt16 = 0x2A

/// Presses keys by usage and keeps what would be sent.
private struct Hand {
    var reader = TouchReader()
    var sent: [Message] = []

    mutating func take(_ output: [TouchReader.Output]) {
        for case .send(let message) in output { sent.append(message) }
    }

    mutating func down(_ id: Int, _ usage: UInt16, _ time: Double) {
        take(reader.began(id, at: middle(usage), on: key(usage).key, time: time))
    }

    mutating func move(_ id: Int, _ usage: UInt16, by x: CGFloat, _ time: Double) { move(id, usage, by: x, 0, time) }

    mutating func move(_ id: Int, _ usage: UInt16, by x: CGFloat, _ y: CGFloat, _ time: Double) {
        take(reader.moved(id, to: CGPoint(x: middle(usage).x + x, y: middle(usage).y + y), time: time))
    }

    mutating func up(_ id: Int, _ time: Double) { take(reader.ended(id, time: time)) }
    mutating func wait(until time: Double) { take(reader.advance(to: time)) }
}

private func typed(_ usage: UInt16) -> [Message] { [.key(usage: usage, state: .down), .key(usage: usage, state: .up)] }

@Test func aTapTypesTheKeyEvenWhenTheFingerWobbles() {
    var hand = Hand()
    hand.down(1, a, 0)
    hand.move(1, a, by: 8, 0.05)
    hand.up(1, 0.1)
    #expect(hand.sent == typed(a))
}

@Test func aDragMovesThePointerAndTypesNothing() {
    var hand = Hand()
    hand.down(1, a, 0)
    hand.move(1, a, by: 9, 0.02)
    hand.move(1, a, by: 29, 0.04)
    hand.up(1, 0.1)
    #expect(hand.sent.count == 1)
    guard case .pointerMove(let dx, let dy)? = hand.sent.first else { Issue.record("no pointer move"); return }
    // Only the 20 points after the threshold count, sped up.
    #expect(dx > 20 && dx < 80 && dy == 0)
}

@Test func fasterDragsGoFurther() {
    func travel(seconds: Double) -> Float {
        var hand = Hand()
        hand.down(1, a, 0)
        hand.move(1, a, by: 10, 1)
        hand.move(1, a, by: 20, 1 + seconds)
        guard case .pointerMove(let dx, _)? = hand.sent.last else { return 0 }
        return dx
    }
    #expect(travel(seconds: 0.01) > travel(seconds: 0.2) * 1.5)
}

@Test func twoThumbsTypingFastAreTwoKeys() {
    var hand = Hand()
    hand.down(1, a, 0)
    hand.down(2, p, 0.04)
    hand.up(1, 0.08)
    hand.up(2, 0.12)
    #expect(hand.sent == typed(a) + typed(p))
}

@Test func neighbouringKeysInAHurryAreTwoKeys() {
    var hand = Hand()
    hand.down(1, a, 0)
    hand.down(2, s, 0.1)
    hand.up(1, 0.13)
    hand.up(2, 0.2)
    #expect(hand.sent == typed(a) + typed(s))
}

@Test func twoFingersTogetherRightClickOnce() {
    var hand = Hand()
    hand.down(1, a, 0)
    hand.down(2, s, 0.02)
    hand.up(2, 0.1)
    hand.up(1, 0.12)
    #expect(hand.sent == [.button(.right, isDown: true, clicks: 1), .button(.right, isDown: false, clicks: 1)])
}

@Test func twoFingersScrollAndTheEndIsSentOnce() {
    var hand = Hand()
    hand.down(1, a, 0)
    hand.down(2, s, 0.02)
    hand.move(1, a, by: 0, 10, 0.04)
    hand.move(2, s, by: 0, 20, 0.05)
    hand.up(1, 0.2)
    hand.up(2, 0.21)
    #expect(hand.sent == [
        .scroll(dx: 0, dy: 0, phase: .began), .scroll(dx: 0, dy: 16, phase: .changed), .scroll(dx: 0, dy: 0, phase: .ended),
    ])
}

@Test func aThrownPageCoastsUntilAFingerComesDown() {
    var hand = Hand()
    hand.down(1, a, 0)
    hand.down(2, s, 0.01)
    for step in 1...10 {
        hand.move(1, a, by: 0, CGFloat(step * 10), 0.02 + Double(step) * 0.01)
        hand.move(2, s, by: 0, CGFloat(step * 10), 0.02 + Double(step) * 0.01)
    }
    hand.up(1, 0.13)
    hand.up(2, 0.14)
    // 10 points in 10 ms, times the gain of scrolling.
    guard case .scroll(let dx, let dy, .ended) = hand.sent.last else {
        Issue.record("no end")
        return
    }
    #expect(dx == 0 && abs(dy - 1600) < 40)
    hand.sent = []
    hand.down(3, a, 0.5)
    hand.up(3, 0.55)
    hand.down(4, a, 0.7)
    #expect(hand.sent == [.scroll(dx: 0, dy: 0, phase: .cancelled), .key(usage: a, state: .down), .key(usage: a, state: .up)])
}

@Test func holdThenDragHoldsTheMouseButton() {
    var hand = Hand()
    hand.down(1, a, 0)
    hand.wait(until: 0.39)
    #expect(hand.reader.advance(to: 0.4) == [.grab])
    hand.move(1, a, by: 12, 0.5)
    hand.move(1, a, by: 22, 0.6)
    hand.up(1, 0.7)
    #expect(hand.sent.first == .button(.left, isDown: true, clicks: 1))
    #expect(hand.sent.last == .button(.left, isDown: false, clicks: 1))
    #expect(hand.sent.count == 3)
}

@Test func deleteRepeatsUntilItIsLifted() {
    var hand = Hand()
    hand.down(1, delete, 0)
    hand.wait(until: 0.4)
    hand.wait(until: 0.43)
    hand.wait(until: 0.45)
    hand.wait(until: 0.5)
    hand.up(1, 0.51)
    #expect(hand.sent == [
        .key(usage: delete, state: .down), .key(usage: delete, state: .repeated), .key(usage: delete, state: .repeated),
        .key(usage: delete, state: .up),
    ])
}

@Test func aTappedModifierLastsForOneKey() {
    var hand = Hand()
    hand.down(1, command, 0)
    hand.up(1, 0.1)
    #expect(hand.reader.latched == [command])
    hand.down(2, a, 1)
    hand.up(2, 1.1)
    hand.down(3, s, 2)
    hand.up(3, 2.1)
    #expect(hand.sent == [.key(usage: command, state: .down)] + typed(a) + [.key(usage: command, state: .up)] + typed(s))
}

@Test func tappingAModifierTwiceLetsItGo() {
    var hand = Hand()
    for time in [0.0, 1.0] {
        hand.down(1, command, time)
        hand.up(1, time + 0.1)
    }
    #expect(hand.sent == typed(command))
    #expect(hand.reader.latched.isEmpty)
}

@Test func aHeldModifierCoversSeveralKeys() {
    var hand = Hand()
    hand.down(1, command, 0)
    for (index, usage) in [a, s].enumerated() {
        hand.down(2, usage, 0.1 + Double(index))
        hand.up(2, 0.15 + Double(index))
    }
    hand.up(1, 2)
    #expect(hand.sent == [.key(usage: command, state: .down)] + typed(a) + typed(s) + [.key(usage: command, state: .up)])
}

@Test func theMouseButtonDragsWithAnotherFinger() {
    var hand = Hand()
    let click = layout.keys.first { $0.key.action == .click }!
    hand.take(hand.reader.began(1, at: CGPoint(x: click.frame.midX, y: click.frame.midY), on: click.key, time: 0))
    hand.down(2, p, 0.1)
    hand.move(2, p, by: 10, 0.2)
    hand.move(2, p, by: 30, 0.3)
    hand.up(2, 0.4)
    hand.up(1, 0.5)
    #expect(hand.sent.first == .button(.left, isDown: true, clicks: 1))
    #expect(hand.sent.last == .button(.left, isDown: false, clicks: 1))
    #expect(hand.sent.count == 3)
}

@Test func quickClicksCountUp() {
    var reader = TouchReader()
    let click = layout.keys.first { $0.key.action == .click }!
    let counts = [0.0, 0.2, 1.0].map { time -> UInt8 in
        let output = reader.began(1, at: click.frame.origin, on: click.key, time: time)
        _ = reader.ended(1, time: time + 0.05)
        guard case .send(.button(_, _, let clicks))? = output.first else { return 0 }
        return clicks
    }
    #expect(counts == [1, 2, 1])
}

/// Whatever is down when the system takes over comes up again.
@Test func resetLetsGoOfEverything() {
    var hand = Hand()
    hand.down(1, command, 0)
    hand.down(2, delete, 0.1)
    hand.wait(until: 0.6)
    hand.take(hand.reader.reset())
    #expect(hand.sent.contains(.key(usage: command, state: .up)))
    #expect(hand.sent.contains(.key(usage: delete, state: .up)))
    #expect(hand.reader.pressed.isEmpty && hand.reader.heldModifiers.isEmpty)
}

@Test func everyPlaceOnTheKeyboardIsOneKey() {
    for x in stride(from: 1.0, to: 750, by: 7) {
        for y in stride(from: 1.0, to: 330, by: 7) {
            #expect(layout.keys.count { $0.frame.contains(CGPoint(x: x, y: y)) } == 1)
        }
    }
    #expect(Set(layout.keys.map(\.key)).count == layout.keys.count)
}

// MARK: The plain trackpad

/// Plays touches on no key: (finger, x, time) down, then the same up.
private func trackpad(down: [(Int, CGFloat, Double)], up: [(Int, Double)], holdUntil: Double? = nil) -> [Message] {
    var reader = TouchReader()
    var output: [TouchReader.Output] = []
    for (id, x, time) in down { output += reader.began(id, at: CGPoint(x: x, y: 50), on: nil, time: time) }
    if let holdUntil { output += reader.advance(to: holdUntil) }
    for (id, time) in up { output += reader.ended(id, time: time) }
    return output.compactMap { if case .send(let message) = $0 { message } else { nil } }
}

private func clicked(_ button: MouseButton, _ count: UInt8 = 1) -> [Message] {
    [.button(button, isDown: true, clicks: count), .button(button, isDown: false, clicks: count)]
}

@Test func aTapOnTheTrackpadClicksAndASecondOneDoubleClicks() {
    var reader = TouchReader()
    var sent: [TouchReader.Output] = []
    for (id, time) in [(1, 0.0), (2, 0.2)] {
        sent += reader.began(id, at: .zero, on: nil, time: time)
        sent += reader.ended(id, time: time + 0.05)
    }
    #expect(sent.filter { $0 != .tick } == (clicked(.left) + clicked(.left, 2)).map { .send($0) })
}

@Test func twoFingersFarApartOnTheTrackpadRightClick() {
    #expect(trackpad(down: [(1, 50, 0), (2, 350, 0.1)], up: [(1, 0.15), (2, 0.18)]) == clicked(.right))
}

@Test func aFingerRestingOnTheTrackpadDoesNotClick() {
    #expect(trackpad(down: [(1, 50, 0)], up: [(1, 1)], holdUntil: 0.5) == [])
}

@Test func twoFingersFarApartOnTheTrackpadScroll() {
    var reader = TouchReader()
    _ = reader.began(1, at: CGPoint(x: 50, y: 50), on: nil, time: 0)
    _ = reader.began(2, at: CGPoint(x: 350, y: 50), on: nil, time: 0.02)
    #expect(reader.moved(1, to: CGPoint(x: 50, y: 70), time: 0.05) == [.send(.scroll(dx: 0, dy: 0, phase: .began))])
}

/// Command is tapped while the keys show. Moving the pointer then hides them, and the click still has it.
@Test func aTappedModifierWaitsForTheClickOnTheTrackpad() {
    var hand = Hand()
    hand.down(1, command, 0)
    hand.up(1, 0.1)
    hand.down(2, a, 1)
    hand.move(2, a, by: 20, 1.05)
    hand.up(2, 1.1)
    hand.take(hand.reader.began(3, at: .zero, on: nil, time: 2))
    hand.take(hand.reader.ended(3, time: 2.05))
    #expect(hand.sent == [.key(usage: command, state: .down)] + clicked(.left) + [.key(usage: command, state: .up)])
}
