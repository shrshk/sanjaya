import CoreGraphics
import SanjayaProtocol
import Testing
@testable import SanjayaInput

/// The room for keys on a closed iPhone Duo held upright.
private let phone = CGSize(width: 448, height: 300)
private let letters = KeyboardLayout(size: phone), others = KeyboardLayout(size: phone, isFlipped: true)

@Test func lettersOnAPhoneAreWideEnoughForAThumb() {
    let keys = letters.keys.filter { (0x04...0x1D).contains($0.key.usage ?? 0) }
    #expect(keys.count == 26)
    #expect(keys.allSatisfy { $0.frame.width >= 44 && $0.frame.height >= 44 })
}

@Test func aPhoneHasEveryKeyOfTheMacKeyboard() {
    let mac = Set(KeyboardLayout(size: CGSize(width: 750, height: 330)).keys.compactMap(\.key.usage))
    // The right-hand twins of modifiers, and fn, which does nothing for the keys there are.
    #expect(mac.subtracting((letters.keys + others.keys).compactMap(\.key.usage)) == [0xE5, 0xE6, 0xE7, Usage.fn])
}

@Test(arguments: [letters, others]) func everySpotBelongsToExactlyOneKey(_ layout: KeyboardLayout) {
    for x in stride(from: 0.5, to: phone.width, by: 3) {
        for y in stride(from: 0.5, to: phone.height, by: 3) {
            #expect(layout.keys.count { $0.touch.contains(CGPoint(x: x, y: y)) } == 1)
        }
    }
}

@Test func modifiersStayWhereTheyAreOnTheOtherPage() {
    for usage: UInt16 in [0xE0, 0xE1, 0xE2, 0xE3] {
        let places = [letters, others].map { $0.keys.first { $0.key.usage == usage }?.frame }
        #expect(places[0] != nil && places[0] == places[1])
    }
}

@Test func aThumbThatRollsStillTypes() {
    let key = letters.keys.first { $0.key.usage == 0x04 }!
    let place = CGPoint(x: key.frame.midX, y: key.frame.midY)
    func roll(_ distance: CGFloat) -> [TouchReader.Output] {
        var reader = TouchReader()
        reader.keySlop = TouchReader.thumbSlop
        return reader.began(1, at: place, on: key.key, time: 0) + reader.moved(1, to: CGPoint(x: place.x + distance, y: place.y), time: 0.05)
            + reader.ended(1, time: 0.1)
    }
    #expect(roll(14) == [.send(.key(usage: 0x04, state: .down)), .send(.key(usage: 0x04, state: .up)), .tick])
    #expect(!roll(24).contains(.send(.key(usage: 0x04, state: .down))))
}

@Test func theOtherPageComesOnceAndKeepsAModifier() {
    var reader = TouchReader()
    let command = letters.keys.first { $0.key.usage == 0xE3 }!.key, flip = letters.keys.first { $0.key.action == .flip }!.key
    _ = reader.began(1, at: .zero, on: command, time: 0)
    _ = reader.ended(1, time: 0.1)
    #expect(reader.began(2, at: .zero, on: flip, time: 1) == [.flip, .tick])
    #expect(reader.advance(to: 3) == [])
    #expect(reader.ended(2, time: 3) == [])
    #expect(reader.heldModifiers == [0xE3])
}
