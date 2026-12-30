import Foundation

/// Keeps the delay short on a slow network. Only so many frames may be on their way to the phone at once. While that many
/// are, the Mac keeps just its newest picture and encodes it when there is room, so nothing old waits in a queue and no
/// frame that was encoded is ever left out. Safe to use from any thread.
public final class FrameGate: @unchecked Sendable {
    /// Time between two frames at 60 a second.
    private static let interval = 1000.0 / 60
    static let fewest = 3
    static let most = 8
    static let bitrates = 3_000_000...12_000_000
    /// A trip this much slower than the quickest means frames are queueing somewhere.
    private static let late = 50.0

    private let lock = NSLock()
    private var underway: [(number: UInt32, captured: UInt64, sent: UInt64)] = []
    /// The quickest trip of the whole session. Only recent ones would let a slow spell look like a long way.
    private var quickest: Double?
    private var bitrate = FrameGate.bitrates.upperBound
    private var bitrateChanged: UInt64 = 0
    private var delays: [Double] = []

    public init() {}

    public var isOpen: Bool { lock.withLock { underway.count < limit } }

    /// Nothing is on its way, so a frame that can wait would hold up none that cannot.
    public var isIdle: Bool { lock.withLock { underway.isEmpty } }

    /// What the network can carry without a queue: down quickly when trips get slow, up again little by little.
    public var bitsPerSecond: Int { lock.withLock { bitrate } }

    /// Enough for a steady stream over the quickest recent trip, and a little for uneven ones.
    private var limit: Int {
        let trip = quickest ?? 0
        return min(max(Int((trip / Self.interval).rounded(.up)) + 2, Self.fewest), Self.most)
    }

    public func sent(_ number: UInt32, captured: UInt64, now: UInt64) {
        lock.withLock { underway.append((number, captured, now)) }
    }

    /// The phone has this frame, and so every one before it.
    public func arrived(_ number: UInt32, now: UInt64) {
        lock.withLock {
            guard let index = underway.firstIndex(where: { $0.number == number }) else { return }
            let trip = Self.milliseconds(from: underway[index].sent, to: now)
            quickest = min(quickest ?? trip, trip)
            adapt(to: trip, now)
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

    private func adapt(to trip: Double, _ now: UInt64) {
        let wait = Self.milliseconds(from: bitrateChanged, to: now)
        if trip - (quickest ?? trip) > Self.late {
            guard wait > 200 else { return }
            bitrate = max(bitrate * 7 / 10, Self.bitrates.lowerBound)
        } else {
            guard wait > 1000 else { return }
            bitrate = min(bitrate * 12 / 10, Self.bitrates.upperBound)
        }
        bitrateChanged = now
    }

    private static func milliseconds(from: UInt64, to: UInt64) -> Double { to > from ? Double(to - from) / 1e6 : 0 }
}
