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

/// Three fingers that land one after another and go the same way.
private func swipe(on key: Key? = nil, x: CGFloat, y: CGFloat, latched: UInt16? = nil) -> [Message] {
    var reader = TouchReader(), output: [TouchReader.Output] = []
    if let latched {
        output += reader.began(9, at: .zero, on: layout.keys.first { $0.key.usage == latched }!.key, time: -1)
        output += reader.ended(9, time: -0.9)
    }
    let starts = [CGPoint(x: 200, y: 200), CGPoint(x: 290, y: 180), CGPoint(x: 380, y: 200)]
    for (id, start) in starts.enumerated() { output += reader.began(id, at: start, on: key, time: Double(id) * 0.02) }
    for step in 1...10 {
        for (id, start) in starts.enumerated() {
            let part = CGFloat(step) / 10
            output += reader.moved(id, to: CGPoint(x: start.x + x * part, y: start.y + y * part), time: 0.05 + Double(step) * 0.01)
        }
    }
    for id in starts.indices { output += reader.ended(id, time: 0.2) }
    return output.compactMap { if case .send(let message) = $0 { message } else { nil } }
}

private func withControl(_ usage: UInt16) -> [Message] {
    [.key(usage: 0xE0, state: .down)] + typed(usage) + [.key(usage: 0xE0, state: .up)]
}

@Test func threeFingersSwitchOneDesktopPerSwipe() {
    #expect(swipe(x: -200, y: 20) == withControl(0x4F))
    #expect(swipe(x: 200, y: 20) == withControl(0x50))
    #expect(swipe(x: 10, y: -150) == withControl(0x52))
    #expect(swipe(x: 10, y: 150) == [])
    #expect(swipe(x: -15, y: 0) == [])
}

@Test func threeFingersSwipeOverTheKeysAndTypeNothing() {
    #expect(swipe(on: key(a).key, x: -200, y: 0) == withControl(0x4F))
}

@Test func aSwipeLetsGoOfATappedModifierFirst() {
    #expect(swipe(x: -200, y: 0, latched: command)
        == [.key(usage: command, state: .down), .key(usage: command, state: .up)] + withControl(0x4F))
}

@Test func aLateThirdFingerTurnsAScrollIntoASwipe() {
    var reader = TouchReader(), output: [TouchReader.Output] = []
    output += reader.began(1, at: CGPoint(x: 300, y: 100), on: nil, time: 0)
    output += reader.began(2, at: CGPoint(x: 400, y: 100), on: nil, time: 0.01)
    output += reader.moved(1, to: CGPoint(x: 300, y: 115), time: 0.03)
    output += reader.began(3, at: CGPoint(x: 500, y: 100), on: nil, time: 0.05)
    for id in 1...3 { output += reader.moved(id, to: CGPoint(x: 200 + CGFloat(id) * 100 - 130, y: 100), time: 0.1) }
    for id in 1...3 { output += reader.ended(id, time: 0.12) }
    let sent = output.compactMap { if case .send(let message) = $0 { message } else { nil } }
    #expect(sent == [.scroll(dx: 0, dy: 0, phase: .began), .scroll(dx: 0, dy: 0, phase: .cancelled)] + withControl(0x4F))
}

/// Two fingers on the trackpad that each go their own way, a step at a time.
private func pair(_ first: CGVector, _ second: CGVector) -> [TouchReader.Output] {
    var reader = TouchReader()
    let starts = [CGPoint(x: 200, y: 100), CGPoint(x: 300, y: 100)]
    var output = reader.began(0, at: starts[0], on: nil, time: 0) + reader.began(1, at: starts[1], on: nil, time: 0.01)
    for step in 1...10 {
        for (id, way) in [first, second].enumerated() {
            let part = CGFloat(step) / 10
            let point = CGPoint(x: starts[id].x + way.dx * part, y: starts[id].y + way.dy * part)
            output += reader.moved(id, to: point, time: 0.02 + Double(step) * 0.01)
        }
    }
    return output + reader.ended(0, time: 0.5) + reader.ended(1, time: 0.51)
}

private func zoomed(_ output: [TouchReader.Output]) -> CGFloat? {
    output.reduce(1) { all, one in
        if case .zoom(let factor) = one, let all { all * factor } else { nil }
    }
}

@Test func fingersThatPartZoomAndNothingIsSent() throws {
    let out = try #require(zoomed(pair(CGVector(dx: -50, dy: 0), CGVector(dx: 50, dy: 0))))
    #expect(out > 1.6 && out <= 2)
    let back = try #require(zoomed(pair(CGVector(dx: 30, dy: 0), CGVector(dx: -30, dy: 0))))
    #expect(back < 0.6)
}

@Test func aRestingThumbAndAMovingFingerZoom() throws {
    let out = try #require(zoomed(pair(.zero, CGVector(dx: 100, dy: 0))))
    #expect(out > 1.4)
}

@Test func fingersThatGoTheSameWayScrollInEveryDirection() {
    for way in [CGVector(dx: 60, dy: 0), CGVector(dx: -60, dy: 0), CGVector(dx: 0, dy: 60), CGVector(dx: 40, dy: 40)] {
        let output = pair(way, CGVector(dx: way.dx * 0.8, dy: way.dy * 0.8))
        #expect(output.first == .send(.scroll(dx: 0, dy: 0, phase: .began)))
        #expect(!output.contains { if case .zoom = $0 { true } else { false } })
    }
}
