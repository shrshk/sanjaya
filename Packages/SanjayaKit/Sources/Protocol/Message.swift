import Foundation

/// Every message in docs/PROTOCOL.md.
public enum Message: Equatable, Sendable {
    case hello(version: UInt16, role: Role, name: String)
    case bye(ByeReason)
    case ping(id: UInt32, sent: UInt64)
    case pong(id: UInt32, sent: UInt64, received: UInt64, replied: UInt64)
    case videoConfig(VideoConfig)
    case videoFrame(VideoFrame)
    case keyframeRequest(KeyframeReason)
    /// The space the client has for the picture, in pixels. From then on the client draws the pointer itself.
    case pictureSpace(width: UInt16, height: UInt16)
    case frameArrived(number: UInt32)
    case key(usage: UInt16, state: KeyState)
    case pointerMove(dx: Float, dy: Float)
    /// A place on the picture: 0, 0 is the top left and 1, 1 the bottom right.
    case pointerTo(x: Float, y: Float)
    case button(MouseButton, isDown: Bool, clicks: UInt8)
    case scroll(dx: Float, dy: Float, phase: ScrollPhase)
    case text(String)
    case pair(code: Data)
    case paired
    case cursorShape(CursorShape)
    case cursorPlace(CursorPlace)
    /// The user can type now: a text field on the Mac has just got the focus, or was just clicked.
    case textFocused
    /// The apps that are open, in the order they were started.
    case apps([OpenApp])
    case appIcon(app: Int32, png: Data)
    case bringForward(app: Int32)
    /// How large the host's display shows everything during the session.
    case textSize(TextSize)
    /// Opens the Mac's own view of every app, with its search.
    case showAllApps
    /// Where the host can be reached the next time.
    case addresses([String])
    /// Something the user asked for in words, for the assistant on the host.
    case request(String)
    case requestResult(RequestResult)
    /// Somebody began to talk in this language, so the host can get ready.
    case talking(SpokenLanguage)
    /// A request in a language other than English, which the host turns into English first.
    case spoken(SpokenLanguage, String)
    /// The English the host made of it.
    case understood(String)
    /// Whether the client may offer voice, and in which languages. Without it the client offers none.
    case assistant(VoiceOffer)
}

public enum Role: UInt8, Sendable { case host, client }
public enum ByeReason: UInt8, Sendable { case ended, version, hostSleeping, replaced, protocolError }
public enum KeyframeReason: UInt8, Sendable { case start, decodeError, reconnect, foreground }
public enum KeyState: UInt8, Sendable { case up, down, repeated }
public enum MouseButton: UInt8, Sendable { case left, right, middle }
public enum TextSize: UInt8, Sendable, CaseIterable { case normal, large, larger }
/// What became of a request: the assistant has it, is not open, did not take it, or the host is not sure what was meant.
public enum RequestResult: UInt8, Sendable, CaseIterable { case taken, notRunning, refused, unsure }
public enum SpokenLanguage: UInt8, Sendable, CaseIterable { case hindi, telugu }
public enum ScrollPhase: UInt8, Sendable { case began, changed, ended, cancelled }

public struct VideoConfig: Equatable, Sendable {
    public var stream: UInt32
    public var codec: UInt8
    public var width: UInt16
    public var height: UInt16
    public var framesPerSecond: UInt8
    public var parameterSets: [Data]

    public init(stream: UInt32, codec: UInt8, width: UInt16, height: UInt16, framesPerSecond: UInt8, parameterSets: [Data]) {
        self.stream = stream
        self.codec = codec
        self.width = width
        self.height = height
        self.framesPerSecond = framesPerSecond
        self.parameterSets = parameterSets
    }
}

public struct VideoFrame: Equatable, Sendable {
    public var stream: UInt32
    public var number: UInt32
    public var captured: UInt64
    public var isKeyframe: Bool
    public var units: Data

    public init(stream: UInt32, number: UInt32, captured: UInt64, isKeyframe: Bool, units: Data) {
        self.stream = stream
        self.number = number
        self.captured = captured
        self.isKeyframe = isKeyframe
        self.units = units
    }
}

/// What the pointer looks like. Sizes are in points of the Mac's display.
public struct CursorShape: Equatable, Sendable {
    public static let largestImage = 60_000
    public var hotX: Float
    public var hotY: Float
    public var width: Float
    public var height: Float
    public var png: Data

    public init(hotX: Float, hotY: Float, width: Float, height: Float, png: Data) {
        self.hotX = hotX
        self.hotY = hotY
        self.width = width
        self.height = height
        self.png = png
    }
}

/// Where the pointer is, in points from the display's top left, and how large the display is.
public struct CursorPlace: Equatable, Sendable {
    public var x: Float
    public var y: Float
    public var displayWidth: Float
    public var displayHeight: Float
    /// How many `pointerMove` and `pointerTo` of this session are already in it.
    public var moves: UInt32

    public init(x: Float, y: Float, displayWidth: Float, displayHeight: Float, moves: UInt32) {
        self.x = x
        self.y = y
        self.displayWidth = displayWidth
        self.displayHeight = displayHeight
        self.moves = moves
    }
}

public struct OpenApp: Equatable, Sendable, Identifiable {
    /// Its process identifier.
    public var id: Int32
    public var name: String
    public var isFront: Bool

    public init(id: Int32, name: String, isFront: Bool) {
        self.id = id
        self.name = name
        self.isFront = isFront
    }
}

public enum WireError: Error, Equatable {
    case tooLong
    case malformed
}

/// The 5 bytes before every payload.
public struct Header: Equatable, Sendable {
    public static let size = 5
    public let length: Int
    public let type: UInt8

    /// Refuses a length over the type's limit, before any payload is read.
    public init(_ bytes: Data) throws {
        var reader = Reader(bytes)
        length = Int(try reader.integer(UInt32.self))
        type = try reader.integer()
        let limit = type == Kind.videoFrame.rawValue ? 8 << 20 : 64 << 10
        if length > limit { throw WireError.tooLong }
    }
}

private enum Kind: UInt8 {
    case hello = 0x01, bye, ping, pong
    case videoConfig = 0x10, videoFrame, keyframeRequest, pictureSpace, frameArrived
    case key = 0x20, pointerMove, button, scroll, text, pointerTo, bringForward, textSize, showAllApps, request, talking, spoken
    case cursorShape = 0x30, cursorPlace, textFocused, apps, appIcon, addresses, requestResult, assistant, understood
    case pair = 0x40, paired
}

extension Message {
    public static let longestText = 4096

    /// Header and payload, ready to send.
    public func encoded() -> Data {
        var w = Writer()
        let kind: Kind
        switch self {
        case .hello(let version, let role, let name):
            kind = .hello
            w.integer(version)
            w.integer(role.rawValue)
            let bytes = Data(name.shortened(toBytes: 255).utf8)
            w.integer(UInt8(bytes.count))
            w.data.append(bytes)
        case .bye(let reason):
            kind = .bye
            w.integer(reason.rawValue)
        case .ping(let id, let sent):
            kind = .ping
            w.integer(id)
            w.integer(sent)
        case .pong(let id, let sent, let received, let replied):
            kind = .pong
            w.integer(id)
            for time in [sent, received, replied] { w.integer(time) }
        case .videoConfig(let config):
            kind = .videoConfig
            w.integer(config.stream)
            w.integer(config.codec)
            w.integer(config.width)
            w.integer(config.height)
            w.integer(config.framesPerSecond)
            w.integer(UInt8(clamping: config.parameterSets.count))
            for set in config.parameterSets.prefix(255) {
                w.integer(UInt16(clamping: set.count))
                w.data.append(set.prefix(Int(UInt16.max)))
            }
        case .videoFrame(let frame):
            kind = .videoFrame
            w.integer(frame.stream)
            w.integer(frame.number)
            w.integer(frame.captured)
            w.integer(UInt8(frame.isKeyframe ? 1 : 0))
            w.data.append(frame.units)
        case .keyframeRequest(let reason):
            kind = .keyframeRequest
            w.integer(reason.rawValue)
        case .key(let usage, let state):
            kind = .key
            w.integer(usage)
            w.integer(state.rawValue)
        case .pointerMove(let dx, let dy):
            kind = .pointerMove
            w.float(dx)
            w.float(dy)
        case .pointerTo(let x, let y):
            kind = .pointerTo
            w.float(x)
            w.float(y)
        case .button(let button, let isDown, let clicks):
            kind = .button
            w.integer(button.rawValue)
            w.integer(UInt8(isDown ? 1 : 0))
            w.integer(clicks)
        case .scroll(let dx, let dy, let phase):
            kind = .scroll
            w.float(dx)
            w.float(dy)
            w.integer(phase.rawValue)
        case .text(let text):
            kind = .text
            w.data.append(Data(text.shortened(toBytes: Self.longestText).utf8))
        case .request(let text):
            kind = .request
            w.data.append(Data(text.shortened(toBytes: Self.longestText).utf8))
        case .talking(let language):
            kind = .talking
            w.integer(language.rawValue)
        case .spoken(let language, let text):
            kind = .spoken
            w.integer(language.rawValue)
            w.data.append(Data(text.shortened(toBytes: Self.longestText).utf8))
        case .understood(let text):
            kind = .understood
            w.data.append(Data(text.shortened(toBytes: Self.longestText).utf8))
        case .requestResult(let result):
            kind = .requestResult
            w.integer(result.rawValue)
        case .assistant(let offer):
            kind = .assistant
            w.integer(offer.bits)
        case .pair(let code):
            kind = .pair
            w.data.append(code.prefix(64))
        case .paired:
            kind = .paired
        case .pictureSpace(let width, let height):
            kind = .pictureSpace
            w.integer(width)
            w.integer(height)
        case .frameArrived(let number):
            kind = .frameArrived
            w.integer(number)
        case .cursorShape(let shape):
            kind = .cursorShape
            for value in [shape.hotX, shape.hotY, shape.width, shape.height] { w.float(value) }
            w.data.append(shape.png)
        case .cursorPlace(let place):
            kind = .cursorPlace
            for value in [place.x, place.y, place.displayWidth, place.displayHeight] { w.float(value) }
            w.integer(place.moves)
        case .textFocused: kind = .textFocused
        case .apps(let apps):
            kind = .apps
            // Even with the longest names these fit one message.
            let apps = apps.prefix(200)
            w.integer(UInt8(apps.count))
            for app in apps {
                w.integer(app.id)
                w.integer(UInt8(app.isFront ? 1 : 0))
                let name = Data(app.name.shortened(toBytes: 255).utf8)
                w.integer(UInt8(name.count))
                w.data.append(name)
            }
        case .appIcon(let app, let png):
            kind = .appIcon
            w.integer(app)
            w.data.append(png)
        case .bringForward(let app):
            kind = .bringForward
            w.integer(app)
        case .textSize(let size):
            kind = .textSize
            w.integer(size.rawValue)
        case .showAllApps: kind = .showAllApps
        case .addresses(let addresses):
            kind = .addresses
            let addresses = addresses.prefix(8)
            w.integer(UInt8(addresses.count))
            for address in addresses {
                let bytes = Data(address.shortened(toBytes: 255).utf8)
                w.integer(UInt8(bytes.count))
                w.data.append(bytes)
            }
        }
        var whole = Writer()
        whole.integer(UInt32(w.data.count))
        whole.integer(kind.rawValue)
        return whole.data + w.data
    }

    /// Nil for a type this version does not know, which is skipped.
    public init?(type: UInt8, payload: Data) throws {
        guard let kind = Kind(rawValue: type) else { return nil }
        var r = Reader(payload)
        switch kind {
        case .hello:
            let version = try r.integer(UInt16.self)
            let role: Role = try r.value()
            self = .hello(version: version, role: role, name: try r.string(Int(r.integer(UInt8.self))))
        case .bye: self = .bye(try r.value())
        case .ping: self = .ping(id: try r.integer(), sent: try r.integer())
        case .pong:
            self = .pong(id: try r.integer(), sent: try r.integer(), received: try r.integer(), replied: try r.integer())
        case .videoConfig:
            var config = VideoConfig(
                stream: try r.integer(), codec: try r.integer(), width: try r.integer(), height: try r.integer(),
                framesPerSecond: try r.integer(), parameterSets: [])
            for _ in 0..<(try r.integer(UInt8.self)) {
                config.parameterSets.append(try r.bytes(Int(r.integer(UInt16.self))))
            }
            self = .videoConfig(config)
        case .videoFrame:
            self = .videoFrame(VideoFrame(
                stream: try r.integer(), number: try r.integer(), captured: try r.integer(),
                isKeyframe: try r.integer(UInt8.self) & 1 == 1, units: r.rest()))
        case .keyframeRequest: self = .keyframeRequest(try r.value())
        case .key: self = .key(usage: try r.integer(), state: try r.value())
        case .pointerMove: self = .pointerMove(dx: try r.float(), dy: try r.float())
        case .pointerTo: self = .pointerTo(x: try r.float(), y: try r.float())
        case .button:
            self = .button(try r.value(), isDown: try r.integer(UInt8.self) == 1, clicks: try r.integer())
        case .scroll: self = .scroll(dx: try r.float(), dy: try r.float(), phase: try r.value())
        case .text:
            guard payload.count <= Self.longestText else { throw WireError.tooLong }
            self = .text(try r.string(payload.count))
        case .request:
            guard payload.count <= Self.longestText else { throw WireError.tooLong }
            self = .request(try r.string(payload.count))
        case .requestResult: self = .requestResult(try r.value())
        case .talking: self = .talking(try r.value())
        case .spoken:
            guard payload.count <= Self.longestText + 1 else { throw WireError.tooLong }
            self = .spoken(try r.value(), try r.string(payload.count - 1))
        case .understood:
            guard payload.count <= Self.longestText else { throw WireError.tooLong }
            self = .understood(try r.string(payload.count))
        case .assistant: self = .assistant(VoiceOffer(bits: try r.integer()))
        case .pair: self = .pair(code: r.rest())
        case .paired: self = .paired
        case .pictureSpace: self = .pictureSpace(width: try r.integer(), height: try r.integer())
        case .frameArrived: self = .frameArrived(number: try r.integer())
        case .cursorShape:
            self = .cursorShape(CursorShape(
                hotX: try r.float(), hotY: try r.float(), width: try r.float(), height: try r.float(), png: r.rest()))
        case .cursorPlace:
            self = .cursorPlace(CursorPlace(
                x: try r.float(), y: try r.float(), displayWidth: try r.float(), displayHeight: try r.float(),
                moves: try r.integer()))
        case .textFocused: self = .textFocused
        case .apps:
            var apps: [OpenApp] = []
            for _ in 0..<(try r.integer(UInt8.self)) {
                let id = try r.integer(Int32.self), isFront = try r.integer(UInt8.self) == 1
                apps.append(OpenApp(id: id, name: try r.string(Int(r.integer(UInt8.self))), isFront: isFront))
            }
            self = .apps(apps)
        case .appIcon: self = .appIcon(app: try r.integer(), png: r.rest())
        case .bringForward: self = .bringForward(app: try r.integer())
        case .textSize: self = .textSize(try r.value())
        case .showAllApps: self = .showAllApps
        case .addresses:
            var addresses: [String] = []
            for _ in 0..<(try r.integer(UInt8.self)) { addresses.append(try r.string(Int(r.integer(UInt8.self)))) }
            self = .addresses(addresses)
        }
    }
}

private extension String {
    /// Cut between characters, never inside one.
    func shortened(toBytes limit: Int) -> String {
        var text = self
        while text.utf8.count > limit { text.removeLast() }
        return text
    }
}

private struct Writer {
    var data = Data()

    mutating func integer<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) }
    }

    mutating func float(_ value: Float) { integer(value.bitPattern) }
}

/// Reads from the front and refuses to go past the end.
private struct Reader {
    private var data: Data.SubSequence

    init(_ data: Data) { self.data = data[...] }

    mutating func bytes(_ count: Int) throws -> Data {
        guard data.count >= count else { throw WireError.malformed }
        defer { data = data.dropFirst(count) }
        return Data(data.prefix(count))
    }

    mutating func rest() -> Data {
        defer { data = data.dropFirst(data.count) }
        return Data(data)
    }

    mutating func integer<T: FixedWidthInteger>(_ type: T.Type = T.self) throws -> T {
        try bytes(MemoryLayout<T>.size).reduce(0) { $0 << 8 | T(truncatingIfNeeded: $1) }
    }

    mutating func float() throws -> Float {
        let value = Float(bitPattern: try integer())
        guard value.isFinite else { throw WireError.malformed }
        return value
    }

    mutating func value<T: RawRepresentable>() throws -> T where T.RawValue == UInt8 {
        guard let value = T(rawValue: try integer()) else { throw WireError.malformed }
        return value
    }

    mutating func string(_ count: Int) throws -> String {
        guard let text = String(data: try bytes(count), encoding: .utf8) else { throw WireError.malformed }
        return text
    }
}
