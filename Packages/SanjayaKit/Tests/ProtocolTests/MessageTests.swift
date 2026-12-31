import Foundation
import SanjayaProtocol
import Testing

private let everyMessage: [Message] = [
    .hello(version: 0, role: .client, name: "Phone 📱"),
    .bye(.replaced),
    .ping(id: 7, sent: .max),
    .pong(id: 7, sent: 1, received: 2, replied: 3),
    .videoConfig(VideoConfig(
        stream: 2, codec: 2, width: 2940, height: 1912, framesPerSecond: 60, parameterSets: [Data([1]), Data(), Data([2, 3])])),
    .videoFrame(VideoFrame(stream: 2, number: 9, captured: 123_456_789_012, isKeyframe: true, units: Data([0, 0, 0, 1, 5]))),
    .keyframeRequest(.foreground),
    .key(usage: 0xE3, state: .repeated),
    .pointerMove(dx: -1.5, dy: 300),
    .pointerTo(x: 0.25, y: 1),
    .button(.right, isDown: true, clicks: 2),
    .scroll(dx: 0, dy: -12.25, phase: .ended),
    .text("naïve 你好 👩‍💻"),
    .pair(code: Data([9, 8, 7])),
    .paired,
    .pictureSpace(width: 1206, height: 1100),
    .frameArrived(number: 77),
    .cursorShape(CursorShape(hotX: 4, hotY: 4.5, width: 17, height: 23, png: Data([0x89, 0x50]))),
    .cursorPlace(CursorPlace(x: 10.5, y: 20, displayWidth: 1470, displayHeight: 956, moves: 3)),
    .textFocused,
    .apps([OpenApp(id: 501, name: "Notes", isFront: true), OpenApp(id: 70_000, name: "", isFront: false)]),
    .appIcon(app: 501, png: Data([0x89, 0x50])),
    .bringForward(app: 501),
    .textSize(.larger),
    .showAllApps,
    .addresses(["192.0.2.7", "100.64.0.1"]),
    .request("open Notes, నోట్స్ తెరువు"),
    .requestResult(.notRunning),
    .requestResult(.unsure),
    .talking(.hindi),
    .spoken(.telugu, "నోట్స్ తెరువు"),
    .understood("Open Notes"),
    .assistant(VoiceOffer(isOn: true, languages: [.telugu])),
    .assistant(VoiceOffer()),
]

private func decode(_ bytes: Data) throws -> Message? {
    let header = try Header(bytes.prefix(Header.size))
    #expect(header.length == bytes.count - Header.size)
    return try Message(type: header.type, payload: bytes.dropFirst(Header.size))
}

@Test(arguments: everyMessage)
func survivesTheWire(message: Message) throws {
    #expect(try decode(message.encoded()) == message)
}

/// Every message cut short is refused or is a shorter valid one. It never crashes and never reads past the end.
@Test(arguments: everyMessage)
func cutShortNeverPassesAsTheSame(message: Message) throws {
    let bytes = message.encoded()
    let payload = bytes.dropFirst(Header.size)
    for length in 0..<payload.count {
        let cut = try? Message(type: bytes[4], payload: payload.prefix(length))
        #expect(cut != message)
    }
}

@Test func theBytesMatchTheDocument() {
    #expect(Message.key(usage: 0x04, state: .down).encoded() == Data([0, 0, 0, 3, 0x20, 0, 4, 1]))
    #expect(Message.ping(id: 1, sent: 2).encoded() == Data([0, 0, 0, 12, 0x03, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 2]))
}

@Test func lengthsOverTheLimitAreRefused() throws {
    #expect(throws: WireError.tooLong) { try Header(Data([0xFF, 0xFF, 0xFF, 0xFF, 0x11])) }
    #expect(throws: WireError.tooLong) { try Header(Data([0, 1, 0, 1, 0x24])) }
    #expect(try Header(Data([0, 1, 0, 1, 0x11])).length == 65537)
    #expect(throws: WireError.malformed) { try Header(Data([0, 0])) }
}

@Test func unknownTypesAreSkippedAndBadValuesAreNot() throws {
    #expect(try Message(type: 0x7F, payload: Data([1, 2])) == nil)
    #expect(throws: WireError.malformed) { try Message(type: 0x20, payload: Data([0, 4, 9])) }
    #expect(throws: WireError.malformed) { try Message(type: 0x24, payload: Data([0xFF])) }
    // A pointer move that is not a number would send the pointer nowhere.
    #expect(throws: WireError.malformed) { try Message(type: 0x21, payload: Data([0x7F, 0xC0, 0, 0, 0, 0, 0, 0])) }
}

@Test func longTextIsCutBetweenCharacters() throws {
    let long = String(repeating: "é", count: 3000)
    #expect(try decode(Message.text(long).encoded()) == .text(String(repeating: "é", count: 2048)))
}

@Test func theLongestListOfAppsFitsOneMessage() throws {
    let apps = (0..<300).map { OpenApp(id: $0, name: String(repeating: "x", count: 400), isFront: false) }
    guard case .apps(let received)? = try decode(Message.apps(apps).encoded()) else { Issue.record("no list"); return }
    #expect(received.count == 200)
}
