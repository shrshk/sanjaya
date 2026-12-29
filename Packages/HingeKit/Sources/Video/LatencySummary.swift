/// The median and the slow end of a set of timings, by nearest rank.
public struct LatencySummary: Equatable, Sendable {
    public let count: Int
    public let p50: Double
    public let p95: Double
    public let max: Double

    /// Nil when there are no samples.
    public init?(_ samples: [Double]) {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        func rank(_ percent: Int) -> Double { sorted[(sorted.count * percent + 99) / 100 - 1] }
        count = sorted.count
        p50 = rank(50)
        p95 = rank(95)
        max = sorted[sorted.count - 1]
    }
}
