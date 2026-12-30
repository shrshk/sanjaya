import Foundation

/// Keeps the delay short on a slow network. Only so many frames may be on their way to the phone at once. While that many
/// are, the Mac keeps just its newest picture and encodes it when there is room, so nothing old waits in a queue and no
/// frame that was encoded is ever left out. Safe to use from any thread.
public final class FrameGate: @unchecked Sendable {
    /// Time between two frames at 60 a second.
    private static let interval = 1000.0 / 60
    static let fewest = 3
    static let most = 12

    private let lock = NSLock()
    private var underway: [(number: UInt32, captured: UInt64, sent: UInt64)] = []
    private var trips: [Double] = []
    private var delays: [Double] = []
    private var hasAnswered = false

    public init() {}

    /// Always true until the first answer, for a phone that does not send any.
    public var isOpen: Bool { lock.withLock { !hasAnswered || underway.count < limit } }

    /// Enough for a steady stream over the quickest recent trip, and a little for uneven ones.
    private var limit: Int {
        let trip = trips.min() ?? 0
        return min(max(Int((trip / Self.interval).rounded(.up)) + 2, Self.fewest), Self.most)
    }

    public func sent(_ number: UInt32, captured: UInt64, now: UInt64) {
        lock.withLock {
            underway.append((number, captured, now))
            if !hasAnswered, underway.count > Self.most { underway.removeFirst() }
        }
    }

    /// The phone has this frame, and so every one before it.
    public func arrived(_ number: UInt32, now: UInt64) {
        lock.withLock {
            guard let index = underway.firstIndex(where: { $0.number == number }) else { return }
            hasAnswered = true
            trips.append(Self.milliseconds(from: underway[index].sent, to: now))
            if trips.count > 60 { trips.removeFirst() }
            delays.append(Self.milliseconds(from: underway[index].captured, to: now))
            if delays.count > 600 { delays.removeFirst() }
            underway.removeFirst(index + 1)
        }
    }

    /// Milliseconds from the capture of each frame until the phone's answer was back here, since the last call.
    public func takeDelays() -> [Double] {
        lock.withLock {
            defer { delays = [] }
            return delays
        }
    }

    private static func milliseconds(from: UInt64, to: UInt64) -> Double { to > from ? Double(to - from) / 1e6 : 0 }
}
