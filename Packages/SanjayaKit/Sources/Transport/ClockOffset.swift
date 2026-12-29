import Foundation

/// How far the other device's clock is ahead of this one, from pings. The quickest recent round trip is the best guess.
public struct ClockOffset: Sendable {
    private var samples: [(offset: Double, roundTrip: Double)] = []

    public init() {}

    /// All in nanoseconds: `sent` and `arrived` on this clock, `received` and `replied` on the other.
    public mutating func add(sent: UInt64, received: UInt64, replied: UInt64, arrived: UInt64) {
        let (t1, t2, t3, t4) = (Double(sent), Double(received), Double(replied), Double(arrived))
        samples.append((((t2 - t1) + (t3 - t4)) / 2, (t4 - t1) - (t3 - t2)))
        if samples.count > 10 { samples.removeFirst() }
    }

    private var best: (offset: Double, roundTrip: Double)? { samples.min { $0.roundTrip < $1.roundTrip } }
    public var roundTripMilliseconds: Double? { best.map { $0.roundTrip / 1e6 } }

    /// How long ago, in milliseconds, the other device's clock showed `time`.
    public func age(of time: UInt64, now: UInt64) -> Double? { best.map { (Double(now) + $0.offset - Double(time)) / 1e6 } }
}
