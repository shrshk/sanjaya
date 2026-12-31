import CoreGraphics
import SanjayaProtocol

/// Turns touches on the keyboard into keys, pointer moves, clicks and scrolls. The keyboard is also the trackpad:
///
/// - a tap types the key under it, and a drag moves the pointer;
/// - two fingers close together scroll, or right-click when they only tap. When they part or meet they zoom;
/// - three fingers swipe: sideways to the next desktop, up for Mission Control;
/// - holding a key until it buzzes and then dragging drags with the mouse button down. Arrows and delete repeat instead;
/// - a tapped modifier stays down for the next key or click, and a held one works like on a real keyboard;
/// - the mouse buttons go down and up with the finger, so another finger can drag.
///
/// A touch on no key is on the plain trackpad. There a tap clicks, and two fingers belong together however far apart.
///
/// It has no clock and no views, so tests can drive it. Times are in seconds.
public struct TouchReader {
    public enum Output: Equatable, Sendable {
        case send(Message)
        /// A key took: a light tick.
        case tick
        /// Holding has turned into dragging, or a swipe took: a stronger one.
        case grab
        /// The picture gets this many times as large. The Mac has no part in it.
        case zoom(CGFloat)
        /// The keyboard shows its other page.
        case flip
    }

    /// How far a finger may wander and still be tapping.
    static let slop: CGFloat = 8
    /// The same on a key. Thumbs roll more than fingers do, and a lost letter is worse than a pointer that starts late.
    public var keySlop = TouchReader.slop
    public static let thumbSlop: CGFloat = 18
    static let hold = 0.4
    static let repeatEvery = 0.045
    /// Two fingers this close, down this near in time, belong together. Fast typing with two thumbs is further apart.
    static let pairDistance: CGFloat = 130
    static let pairDelay = 0.07
    /// Nobody types on the plain trackpad, so its two fingers may land less exactly together.
    static let trackpadPairDelay = 0.15

    /// Three fingers that land within this time may swipe, and do once they have gone this far together.
    static let swipeDelay = 0.3
    static let swipeDistance: CGFloat = 40

    private enum Part: Equatable {
        case undecided
        /// Held long enough to drag, but not moved yet.
        case armed
        case pointer, scrolling, pinching, swiping, dragging, repeating, mouse(MouseButton), modifier(wasLatched: Bool)
        /// Lifted, waiting to see whether its partner makes it a two-finger tap.
        case lifted
        /// Did what it came for when it landed.
        case done
    }

    private struct Touch {
        let key: Key?
        let start: CGPoint
        let began: Double
        var last: CGPoint
        var moved: Double
        var part = Part.undecided
        var nextRepeat = 0.0
        /// How fast it scrolls, in points a second, evened out a little.
        var speed = CGVector.zero
    }

    private var touches: [Int: Touch] = [:]
    private var modifiersDown: Set<UInt16> = []
    /// Tapped modifiers that stay down for one key.
    public private(set) var latched: Set<UInt16> = []
    private var modifiersUsed = false
    private var lastClick = -10.0
    private var clicks: UInt8 = 0
    /// How far the three fingers have gone together. Nil once the swipe took, so that one swipe is one desktop.
    private var swiped: CGVector? = .zero
    /// The Mac may still be coasting from the last scroll.
    private var mayCoast = false
    /// Slower than this when the fingers lift means they had stopped.
    static let coastSpeed: CGFloat = 120
    private static let scrollGain: CGFloat = 1.6

    public init() {}

    /// Keys to draw as pressed.
    public var pressed: Set<Key> { Set(touches.values.filter { ![.pointer, .scrolling, .pinching, .swiping, .done].contains($0.part) }.compactMap(\.key)) }
    public var heldModifiers: Set<UInt16> { modifiersDown }
    /// Whether `advance` has anything to do.
    public var needsTime: Bool { touches.values.contains { [.undecided, .repeating].contains($0.part) } }

    public mutating func began(_ id: Int, at point: CGPoint, on key: Key?, time: Double) -> [Output] {
        var touch = Touch(key: key, start: point, began: time, last: point, moved: time)
        // Putting a finger down stops a page that still moves, like on a real trackpad.
        let stop: [Output] = mayCoast ? [.send(.scroll(dx: 0, dy: 0, phase: .cancelled))] : []
        mayCoast = false
        var output: [Output] = []
        if let key, key.isModifier, let usage = key.usage {
            let wasLatched = latched.remove(usage) != nil
            touch.part = .modifier(wasLatched: wasLatched)
            modifiersUsed = false
            if modifiersDown.insert(usage).inserted { output.append(.send(.key(usage: usage, state: .down))) }
            output.append(.tick)
        } else if key?.action == .click || key?.action == .rightClick {
            let button = key?.action == .click ? MouseButton.left : .right
            touch.part = .mouse(button)
            output = [.send(.button(button, isDown: true, clicks: countClick(button, time))), .tick]
        } else if key?.action == .flip {
            touch.part = .done
            output = [.flip, .tick]
        } else if touches.values.contains(where: { $0.part == .swiping }) {
            touch.part = .swiping
        } else if let others = swipers(with: touch), others.contains(where: { touches[$0]?.part != .undecided }) || key == nil {
            // Fingers rarely land at once, so the first ones may already point or scroll.
            touch.part = .swiping
            output = startSwipe(others)
        } else if let other = touches.first(where: { $0.value.part == .pointer && isBeside($0.value, $0.value.last, key, point) })?.key {
            // A second finger beside one that is moving the pointer.
            touches[other]?.part = .scrolling
            touch.part = .scrolling
            output = [.send(.scroll(dx: 0, dy: 0, phase: .began))]
        }
        touches[id] = touch
        return stop + output
    }

    public mutating func moved(_ id: Int, to point: CGPoint, time: Double) -> [Output] {
        guard var touch = touches[id] else { return [] }
        var output: [Output] = []
        let isFar = hypot(point.x - touch.start.x, point.y - touch.start.y) > slop(of: touch)
        switch touch.part {
        case .undecided where isFar:
            if let others = swipers(with: touch, id) {
                touch.part = .swiping
                touch.last = point
                output = startSwipe(others)
                break
            }
            if let partner = partner(of: id), let other = touches[partner] {
                switch together(touch, at: point, other) {
                case .undecided: break
                case .pinching:
                    touch.part = .pinching
                    touches[partner]?.part = .pinching
                default:
                    touch.part = .scrolling
                    touches[partner]?.part = .scrolling
                    output = [.send(.scroll(dx: 0, dy: 0, phase: .began))]
                }
            } else {
                touch.part = .pointer
            }
            touch.last = point
        case .undecided: touch.last = point
        case .armed where isFar:
            touch.part = .dragging
            touch.last = point
            output = [.send(.button(.left, isDown: true, clicks: 1))]
        case .modifier where isFar && !modifiersUsed:
            // It was the start of a pointer move, not a modifier.
            if let usage = touch.key?.usage { output = release(usage) }
            touch.part = .pointer
            touch.last = point
        case .pointer, .dragging, .mouse:
            // A finger on a mouse button may also move the pointer, once it clearly means to.
            if case .mouse = touch.part, !isFar { break }
            output = [move(from: touch.last, to: point, seconds: time - touch.moved)]
            touch.last = point
        case .pinching:
            if let other = touches.first(where: { $0.key != id && $0.value.part == .pinching })?.value.last {
                let before = hypot(touch.last.x - other.x, touch.last.y - other.y)
                // Fingers that nearly touch would make it jump.
                if before > 10 { output = [.zoom(max(hypot(point.x - other.x, point.y - other.y), 10) / before)] }
            }
            touch.last = point
        case .swiping:
            output = swipe(by: CGVector(dx: (point.x - touch.last.x) / 3, dy: (point.y - touch.last.y) / 3))
            touch.last = point
        case .scrolling:
            // Both fingers report, so each counts for half.
            let distance = CGVector(dx: (point.x - touch.last.x) * Self.scrollGain, dy: (point.y - touch.last.y) * Self.scrollGain)
            output = [.send(.scroll(dx: Float(distance.dx / 2), dy: Float(distance.dy / 2), phase: .changed))]
            let seconds = max(time - touch.moved, 0.004)
            touch.speed.dx += (distance.dx / seconds - touch.speed.dx) * 0.4
            touch.speed.dy += (distance.dy / seconds - touch.speed.dy) * 0.4
            touch.last = point
        default: break
        }
        touch.moved = time
        touches[id] = touch
        return output
    }

    public mutating func ended(_ id: Int, time: Double) -> [Output] {
        guard let touch = touches[id] else { return [] }
        switch touch.part {
        case .undecided where hypot(touch.last.x - touch.start.x, touch.last.y - touch.start.y) > slop(of: touch):
            // It was about to scroll or zoom.
            touches[id] = nil
            return []
        case .pinching:
            touches[id] = nil
            for other in touches.keys where touches[other]?.part == .pinching { touches[other] = nil }
            return []
        case .undecided:
            if let partner = partner(of: id), arrivedTogether(id, partner) {
                if touches[partner]?.part == .lifted {
                    touches[id] = nil
                    touches[partner] = nil
                    let count = countClick(.right, time)
                    return [
                        .send(.button(.right, isDown: true, clicks: count)), .send(.button(.right, isDown: false, clicks: count)), .tick,
                    ] + useUpLatched()
                }
                touches[id]?.part = .lifted
                return []
            }
            touches[id] = nil
            return touch.key == nil ? click(time) : type(touch.key)
        case .armed:
            touches[id] = nil
            return type(touch.key)
        case .pointer, .lifted, .swiping, .done:
            touches[id] = nil
            return []
        case .scrolling:
            touches[id] = nil
            // The finger left behind only scrolls with its partner.
            for other in touches.keys where touches[other]?.part == .scrolling { touches[other] = nil }
            // A finger that rests before it lifts does not throw the page.
            guard time - touch.moved < 0.05, hypot(touch.speed.dx, touch.speed.dy) > Self.coastSpeed else {
                return [.send(.scroll(dx: 0, dy: 0, phase: .ended))]
            }
            mayCoast = true
            return [.send(.scroll(dx: Float(touch.speed.dx), dy: Float(touch.speed.dy), phase: .ended))]
        case .dragging:
            touches[id] = nil
            return [.send(.button(.left, isDown: false, clicks: 1))]
        case .repeating:
            touches[id] = nil
            return (touch.key?.usage).map { [.send(.key(usage: $0, state: .up))] + useUpLatched() } ?? []
        case .mouse(let button):
            touches[id] = nil
            return [.send(.button(button, isDown: false, clicks: clicks))] + useUpLatched()
        case .modifier(let wasLatched):
            touches[id] = nil
            guard let usage = touch.key?.usage else { return [] }
            if !modifiersUsed, !wasLatched, time - touch.began < Self.hold {
                latched.insert(usage)
                return []
            }
            return release(usage)
        }
    }

    /// Call often while `needsTime`: holding and repeating happen without any touch moving.
    public mutating func advance(to time: Double) -> [Output] {
        var output: [Output] = []
        for id in touches.keys.sorted() {
            guard var touch = touches[id] else { continue }
            if touch.part == .undecided, time - touch.began >= Self.hold {
                if let lifted = partner(of: id), touches[lifted]?.part == .lifted {
                    // One finger left long ago. It was a key press after all.
                    output += type(touches.removeValue(forKey: lifted)?.key)
                }
                if let key = touch.key, key.repeats, let usage = key.usage {
                    touch.part = .repeating
                    touch.nextRepeat = time + Self.repeatEvery
                    modifiersUsed = true
                    output += [.send(.key(usage: usage, state: .down)), .tick]
                } else {
                    touch.part = .armed
                    output.append(.grab)
                }
            } else if touch.part == .repeating, time >= touch.nextRepeat, let usage = touch.key?.usage {
                touch.nextRepeat = time + Self.repeatEvery
                output.append(.send(.key(usage: usage, state: .repeated)))
            }
            touches[id] = touch
        }
        return output
    }

    /// Lets go of everything, for when the system takes the touches away.
    public mutating func reset() -> [Output] {
        var output: [Output] = []
        for touch in touches.values {
            switch touch.part {
            case .dragging: output.append(.send(.button(.left, isDown: false, clicks: 1)))
            case .mouse(let button): output.append(.send(.button(button, isDown: false, clicks: 1)))
            case .repeating: if let usage = touch.key?.usage { output.append(.send(.key(usage: usage, state: .up))) }
            case .scrolling: output.append(.send(.scroll(dx: 0, dy: 0, phase: .cancelled)))
            default: break
            }
        }
        touches = [:]
        for usage in modifiersDown.sorted() { output += release(usage) }
        latched = []
        return output
    }

    // MARK: Pieces

    /// A finger that has company means to scroll or zoom, and that should start at once.
    private func slop(of touch: Touch) -> CGFloat {
        let hasCompany = touches.values.count { abs($0.began - touch.began) <= Self.pairDelay } > 1
        return touch.key == nil || hasCompany ? Self.slop : keySlop
    }

    private mutating func type(_ key: Key?) -> [Output] {
        guard let usage = key?.usage else { return [] }
        modifiersUsed = true
        return [.send(.key(usage: usage, state: .down)), .send(.key(usage: usage, state: .up)), .tick] + useUpLatched()
    }

    private mutating func click(_ time: Double) -> [Output] {
        let count = countClick(.left, time)
        return [
            .send(.button(.left, isDown: true, clicks: count)), .send(.button(.left, isDown: false, clicks: count)), .tick,
        ] + useUpLatched()
    }

    private mutating func useUpLatched() -> [Output] {
        modifiersUsed = true
        return latched.sorted().flatMap { release($0) }
    }

    private mutating func release(_ usage: UInt16) -> [Output] {
        latched.remove(usage)
        return modifiersDown.remove(usage) == nil ? [] : [.send(.key(usage: usage, state: .up))]
    }

    private mutating func countClick(_ button: MouseButton, _ time: Double) -> UInt8 {
        clicks = button == .left && time - lastClick < 0.4 ? min(clicks + 1, 3) : 1
        lastClick = button == .left ? time : -10
        return clicks
    }

    /// What two fingers are doing, once the first of them has gone far enough: pinching when the space between them changes
    /// more than their middle moves. Undecided when the other one may just not have reported yet.
    private func together(_ touch: Touch, at point: CGPoint, _ other: Touch) -> Part {
        let one = CGVector(dx: point.x - touch.start.x, dy: point.y - touch.start.y)
        let two = CGVector(dx: other.last.x - other.start.x, dy: other.last.y - other.start.y)
        let parted = abs(hypot(point.x - other.last.x, point.y - other.last.y) - hypot(touch.start.x - other.start.x, touch.start.y - other.start.y))
        guard parted > 0.75 * hypot(one.dx + two.dx, one.dy + two.dy) else { return .scrolling }
        return hypot(two.dx, two.dy) < 3 && hypot(one.dx, one.dy) < 24 ? .undecided : .pinching
    }

    /// The two other fingers that make three with this one, if they came down with it and are not doing something else.
    private func swipers(with touch: Touch, _ id: Int? = nil) -> [Int]? {
        let others = touches.filter {
            $0.key != id && [.undecided, .pointer, .scrolling, .pinching].contains($0.value.part)
                && abs($0.value.began - touch.began) <= Self.swipeDelay
        }
        return others.count == 2 ? Array(others.keys) : nil
    }

    private mutating func startSwipe(_ others: [Int]) -> [Output] {
        let wasScrolling = others.contains { touches[$0]?.part == .scrolling }
        for other in others { touches[other]?.part = .swiping }
        swiped = .zero
        return wasScrolling ? [.send(.scroll(dx: 0, dy: 0, phase: .cancelled))] : []
    }

    /// Presses the Mac's own shortcuts. The desktops follow the fingers: swiping left brings the one on the right.
    private mutating func swipe(by distance: CGVector) -> [Output] {
        guard var total = swiped else { return [] }
        total.dx += distance.dx
        total.dy += distance.dy
        swiped = total
        guard hypot(total.dx, total.dy) >= Self.swipeDistance else { return [] }
        swiped = nil
        let left: UInt16 = 0x50, right: UInt16 = 0x4F, up: UInt16 = 0x52, control: UInt16 = 0xE0
        let isSideways = abs(total.dx) > abs(total.dy)
        guard isSideways || total.dy < 0 else { return [] }
        let arrow = isSideways ? (total.dx < 0 ? right : left) : up
        // Any other modifier would make it a different shortcut.
        return modifiersDown.sorted().flatMap { release($0) } + [
            .send(.key(usage: control, state: .down)), .send(.key(usage: arrow, state: .down)),
            .send(.key(usage: arrow, state: .up)), .send(.key(usage: control, state: .up)), .grab,
        ]
    }

    private func isBeside(_ touch: Touch, _ place: CGPoint, _ key: Key?, _ point: CGPoint) -> Bool {
        (touch.key == nil && key == nil) || hypot(place.x - point.x, place.y - point.y) < Self.pairDistance
    }

    /// Another finger beside this one that has not become something else.
    private func partner(of id: Int) -> Int? {
        guard let touch = touches[id] else { return nil }
        return touches.first { $0.key != id && [.undecided, .lifted].contains($0.value.part) && isBeside($0.value, $0.value.start, touch.key, touch.start) }?.key
    }

    private func arrivedTogether(_ a: Int, _ b: Int) -> Bool {
        guard let a = touches[a], let b = touches[b] else { return false }
        return abs(a.began - b.began) <= (a.key == nil && b.key == nil ? Self.trackpadPairDelay : Self.pairDelay)
    }

    /// Slow fingers are precise and quick ones cover ground.
    private func move(from a: CGPoint, to b: CGPoint, seconds: Double) -> Output {
        let speed = hypot(b.x - a.x, b.y - a.y) / max(seconds, 0.004)
        let gain = 1.1 + min(speed / 900, 1) * 2.4
        return .send(.pointerMove(dx: Float((b.x - a.x) * gain), dy: Float((b.y - a.y) * gain)))
    }
}
